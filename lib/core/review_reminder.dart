/// Evening reminder that brings a learner back when vocabulary is due.
///
/// There is one pending notification at most, always for the next 7 pm. It is
/// rescheduled every time the app goes to the background, so its count is
/// recomputed from the latest reviews instead of going stale the way a fixed
/// daily repeat would ("12 words due" after the learner cleared them all).
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/database/daos/srs_dao.dart';
import '../l10n/generated/app_localizations.dart';
import 'usage_events.dart';

const _prefsKey = 'reviewReminderEnabled';
const _notificationId = 1;
const _reminderHour = 19;

/// Route opened when the reminder is tapped.
const kReviewReminderRoute = '/vocabulary';

/// Next 7 pm that is at least two hours away, so a learner who studies in the
/// early evening is not pinged about the session they just finished.
DateTime nextReminderTime(DateTime now) {
  final today = DateTime(now.year, now.month, now.day, _reminderHour);
  if (today.difference(now) >= const Duration(hours: 2)) return today;
  return DateTime(now.year, now.month, now.day + 1, _reminderHour);
}

/// Why the reminder could not be turned on or kept on.
enum ReviewReminderReason {
  permissionDenied,
  unavailable,
  scheduleFailed,
  saveFailed,
}

class ReviewReminderOutcome {
  const ReviewReminderOutcome({required this.enabled, this.reason});

  final bool enabled;
  final ReviewReminderReason? reason;
}

/// The platform calls behind [ReviewReminder], replaceable in tests.
abstract class ReviewReminderPlatform {
  Future<bool> initialize(void Function(String route) onOpen);
  Future<bool> requestPermission();
  Future<bool> hasPermission();
  Future<bool> cancel();
  Future<bool> schedule({
    required DateTime when,
    required String title,
    required String body,
    required String payload,
  });
}

class _PluginReviewReminderPlatform implements ReviewReminderPlatform {
  final _plugin = FlutterLocalNotificationsPlugin();

  @override
  Future<bool> initialize(void Function(String route) onOpen) async {
    final initialized = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) =>
          onOpen(response.payload ?? kReviewReminderRoute),
    );
    return initialized ?? true;
  }

  @override
  Future<bool> requestPermission() async {
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    final macos = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (macos != null) {
      return await macos.requestPermissions(alert: true, sound: true) ?? false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    return false;
  }

  @override
  Future<bool> hasPermission() async {
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final options = await ios.checkPermissions();
      return (options?.isEnabled ?? false) ||
          (options?.isProvisionalEnabled ?? false);
    }
    final macos = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (macos != null) {
      final options = await macos.checkPermissions();
      return (options?.isEnabled ?? false) ||
          (options?.isProvisionalEnabled ?? false);
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.areNotificationsEnabled() ?? false;
    }
    return true;
  }

  @override
  Future<bool> cancel() async {
    await _plugin.cancel(id: _notificationId);
    return true;
  }

  @override
  Future<bool> schedule({
    required DateTime when,
    required String title,
    required String body,
    required String payload,
  }) async {
    final l10n = lookupAppLocalizations(
      Locale(
        (await SharedPreferences.getInstance()).getString('appLanguage') ??
            'en',
      ),
    );
    await _plugin.zonedSchedule(
      id: _notificationId,
      // An absolute instant: UTC avoids needing the device's zone name.
      scheduledDate: tz.TZDateTime.from(when, tz.UTC),
      title: title,
      body: body,
      payload: payload,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'review_reminder',
          l10n.reviewReminderSetting,
          importance: Importance.defaultImportance,
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
      ),
    );
    return true;
  }
}

class ReviewReminder {
  ReviewReminder._();

  static ReviewReminderPlatform _plugin = _PluginReviewReminderPlatform();
  static bool _initialized = false;
  static bool _serialBusy = false;
  static final List<Future<void> Function()> _serialPending = [];
  static ReviewReminderReason? _lastReason;
  static void Function(String route)? _onOpen;

  /// Test seam: replace the platform calls. Reset with [resetForTesting].
  @visibleForTesting
  static set debugPlatform(ReviewReminderPlatform? platform) {
    _plugin = platform ?? _PluginReviewReminderPlatform();
  }

  @visibleForTesting
  static void resetForTesting() {
    _plugin = _PluginReviewReminderPlatform();
    _initialized = false;
    _serialBusy = false;
    _serialPending.clear();
    _lastReason = null;
    _onOpen = null;
  }

  /// Clears any in-memory failure reason, e.g. after Delete all reader data.
  static void clearCachedFailure() {
    _lastReason = null;
  }

  /// Runs [action] after every earlier reminder operation has finished, so two
  /// reschedules or a toggle and a resume cannot cancel and schedule at the
  /// same time.
  static Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    Future<void> run() async {
      try {
        completer.complete(await action());
      } catch (e, stack) {
        completer.completeError(e, stack);
      } finally {
        if (_serialPending.isNotEmpty) {
          // Start the next queued action synchronously while still marked
          // busy, so a listener woken by this completion cannot start its own
          // action beside it.
          _serialPending.removeAt(0)();
        } else {
          _serialBusy = false;
        }
      }
    }

    if (_serialBusy) {
      _serialPending.add(run);
    } else {
      _serialBusy = true;
      run();
    }
    return completer.future;
  }

  /// Call once at startup. [onOpen] receives the route to show on tap.
  ///
  /// The platform callback is a stable wrapper that reads [_onOpen], so an
  /// early initialisation from [cancelPending] can never leave a no-op tap
  /// handler installed after the real callback arrives.
  static Future<bool> init(void Function(String route) onOpen) {
    return _serial(() async {
      if (kIsWeb) return false;
      _onOpen = onOpen;
      if (_initialized) return true;
      try {
        _initialized = await _plugin.initialize((route) {
          _onOpen?.call(route);
        });
        if (!_initialized) {
          if (kDebugMode) debugPrint('ReviewReminder init returned false');
        }
        return _initialized;
      } catch (e) {
        if (kDebugMode) debugPrint('ReviewReminder init failed: $e');
        _initialized = false;
        return false;
      }
    });
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsKey) ?? false;
  }

  static Future<bool> _setEnabledPreference(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(_prefsKey, enabled);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _cancelPending() async {
    try {
      return await _plugin.cancel();
    } catch (e) {
      // No notification plugin on this build/platform, or a plugin that was
      // never initialised, means there is no pending reminder this launch can
      // reach to cancel.
      if (e is MissingPluginException ||
          e.toString().contains('LateInitializationError')) {
        return true;
      }
      if (kDebugMode) debugPrint('ReviewReminder cancel failed: $e');
      return false;
    }
  }

  /// Removes any pending reminder. Used when the reader deletes their data.
  ///
  /// Runs through the same queue as setEnabled and reschedule, and calls the
  /// platform even if initialisation has not finished, so a queued schedule
  /// cannot land after deletion and a reminder from a previous launch is
  /// still cancelled.
  static Future<bool> cancelPending() {
    if (kIsWeb) return Future<bool>.value(true);
    return _serial(() async {
      if (!_initialized) {
        // A reminder from a previous launch can still be pending even when
        // this launch has not initialised the plugin yet. Initialise it first
        // so the platform call below can reach it.
        try {
          _initialized = await _plugin.initialize((route) {
            _onOpen?.call(route);
          });
        } catch (e) {
          if (kDebugMode) debugPrint('ReviewReminder init for cancel failed: $e');
        }
      }
      if (!_initialized) return _cancelPending();
      return _cancelPending();
    });
  }

  /// Current truth for the Settings switch: saved switch, platform
  /// availability and permission, all checked again on resume.
  static Future<ReviewReminderOutcome> status() {
    return _serial(_statusNow);
  }

  static Future<ReviewReminderOutcome> _statusNow() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefsKey) ?? false;
    if (!enabled) {
      var reason = _lastReason;
      if (reason == ReviewReminderReason.permissionDenied && _initialized) {
        try {
          if (await _plugin.hasPermission()) {
            _lastReason = null;
            reason = null;
          }
        } catch (_) {}
      }
      return ReviewReminderOutcome(enabled: false, reason: reason);
    }
    if (kIsWeb || !_initialized) {
      _lastReason = ReviewReminderReason.unavailable;
      return const ReviewReminderOutcome(
        enabled: false,
        reason: ReviewReminderReason.unavailable,
      );
    }
    try {
      if (!await _plugin.hasPermission()) {
        await _setEnabledPreference(false);
        await _cancelPending();
        _lastReason = ReviewReminderReason.permissionDenied;
        return const ReviewReminderOutcome(
          enabled: false,
          reason: ReviewReminderReason.permissionDenied,
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('ReviewReminder permission check failed: $e');
      _lastReason = ReviewReminderReason.unavailable;
      return const ReviewReminderOutcome(
        enabled: false,
        reason: ReviewReminderReason.unavailable,
      );
    }
    _lastReason = null;
    return const ReviewReminderOutcome(enabled: true);
  }

  /// Asks for permission when turning on and schedules before saving. Returns
  /// the resulting state and, when it stays off, the reason to show.
  static Future<ReviewReminderOutcome> setEnabled(bool enabled) {
    return _serial(() async {
      if (!enabled) {
        final saved = await _setEnabledPreference(false);
        final cancelled = await _cancelPending();
        if (!saved) {
          _lastReason = ReviewReminderReason.saveFailed;
          return const ReviewReminderOutcome(
            enabled: false,
            reason: ReviewReminderReason.saveFailed,
          );
        }
        if (!cancelled) {
          _lastReason = ReviewReminderReason.scheduleFailed;
          return const ReviewReminderOutcome(
            enabled: false,
            reason: ReviewReminderReason.scheduleFailed,
          );
        }
        _lastReason = null;
        return const ReviewReminderOutcome(enabled: false);
      }

      if (kIsWeb || !_initialized) {
        _lastReason = ReviewReminderReason.unavailable;
        return const ReviewReminderOutcome(
          enabled: false,
          reason: ReviewReminderReason.unavailable,
        );
      }

      try {
        final granted = await _plugin.requestPermission();
        if (!granted || !await _plugin.hasPermission()) {
          await _setEnabledPreference(false);
          await _cancelPending();
          _lastReason = ReviewReminderReason.permissionDenied;
          return const ReviewReminderOutcome(
            enabled: false,
            reason: ReviewReminderReason.permissionDenied,
          );
        }
      } catch (e) {
        if (kDebugMode) debugPrint('ReviewReminder permission failed: $e');
        _lastReason = ReviewReminderReason.permissionDenied;
        return const ReviewReminderOutcome(
          enabled: false,
          reason: ReviewReminderReason.permissionDenied,
        );
      }

      final scheduled = await _scheduleNow();
      if (!scheduled) {
        await _setEnabledPreference(false);
        await _cancelPending();
        _lastReason = ReviewReminderReason.scheduleFailed;
        return const ReviewReminderOutcome(
          enabled: false,
          reason: ReviewReminderReason.scheduleFailed,
        );
      }
      if (!await _setEnabledPreference(true)) {
        await _cancelPending();
        _lastReason = ReviewReminderReason.saveFailed;
        return const ReviewReminderOutcome(
          enabled: false,
          reason: ReviewReminderReason.saveFailed,
        );
      }
      _lastReason = null;
      UsageEvents.record(UsageEvent.reminderEnabled);
      return const ReviewReminderOutcome(enabled: true);
    });
  }

  /// Replaces the pending reminder with one for the next 7 pm, or clears it
  /// when reminders are off. Checks permission before scheduling and runs one
  /// scheduling at a time. Returns whether a reminder is now scheduled (or
  /// correctly cleared when off).
  static Future<bool> reschedule() {
    return _serial(() async {
      if (kIsWeb || !_initialized) return false;
      if (!await isEnabled()) {
        final cancelled = await _cancelPending();
        if (!cancelled) _lastReason = ReviewReminderReason.scheduleFailed;
        return cancelled;
      }
      try {
        if (!await _plugin.hasPermission()) {
          await _setEnabledPreference(false);
          await _cancelPending();
          _lastReason = ReviewReminderReason.permissionDenied;
          return false;
        }
      } catch (_) {
        await _setEnabledPreference(false);
        await _cancelPending();
        _lastReason = ReviewReminderReason.permissionDenied;
        return false;
      }
      final scheduled = await _scheduleNow();
      if (!scheduled) {
        // The old notification was cancelled and the new one could not be
        // scheduled: save the switch off so the Settings screen never shows on
        // while nothing will arrive.
        await _setEnabledPreference(false);
        await _cancelPending();
        _lastReason = ReviewReminderReason.scheduleFailed;
        return false;
      }
      _lastReason = null;
      return true;
    });
  }

  static Future<bool> _scheduleNow() async {
    try {
      await _plugin.cancel();
      final prefs = await SharedPreferences.getInstance();
      final l10n = lookupAppLocalizations(
        Locale(prefs.getString('appLanguage') ?? 'en'),
      );
      final when = nextReminderTime(DateTime.now());
      final due = await SrsDao().countDueBy(when);
      return await _plugin.schedule(
        when: when,
        title: due > 0 ? l10n.reminderDueTitle(due) : l10n.reminderReadTitle,
        body: due > 0 ? l10n.reminderDueBody : l10n.reminderReadBody,
        payload: due > 0 ? kReviewReminderRoute : '/reading',
      );
    } catch (e) {
      if (kDebugMode) debugPrint('ReviewReminder schedule failed: $e');
      return false;
    }
  }
}

class ReviewReminderState {
  const ReviewReminderState({
    this.enabled = false,
    this.loaded = false,
    this.busy = false,
    this.reason,
  });

  final bool enabled;
  final bool loaded;
  final bool busy;
  final ReviewReminderReason? reason;

  ReviewReminderState copyWith({
    bool? enabled,
    bool? loaded,
    bool? busy,
    ReviewReminderReason? reason,
    bool clearReason = false,
  }) {
    return ReviewReminderState(
      enabled: enabled ?? this.enabled,
      loaded: loaded ?? this.loaded,
      busy: busy ?? this.busy,
      reason: clearReason ? null : reason ?? this.reason,
    );
  }
}

/// The evening reminder switch and the truth behind it.
final reviewReminderProvider =
    StateNotifierProvider.autoDispose<ReviewReminderNotifier, ReviewReminderState>(
      (ref) => ReviewReminderNotifier(),
    );

class ReviewReminderNotifier extends StateNotifier<ReviewReminderState> {
  ReviewReminderNotifier() : super(const ReviewReminderState()) {
    refresh();
  }

  Future<void> refresh() async {
    final outcome = await ReviewReminder.status();
    if (!mounted) return;
    state = ReviewReminderState(
      enabled: outcome.enabled,
      loaded: true,
      reason: outcome.reason,
    );
  }

  Future<void> set(bool enabled) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearReason: true);
    ReviewReminderOutcome outcome;
    try {
      outcome = await ReviewReminder.setEnabled(enabled);
    } catch (_) {
      outcome = const ReviewReminderOutcome(
        enabled: false,
        reason: ReviewReminderReason.scheduleFailed,
      );
    }
    if (!mounted) return;
    state = ReviewReminderState(
      enabled: outcome.enabled,
      loaded: true,
      busy: false,
      reason: outcome.reason,
    );
  }
}
