/// Opt-in anonymous usage counts, sent to the Aleph proxy (proxy/worker.js)
/// and mirrored to PostHog by `posthog.dart`.
///
/// Off unless the reader turns it on in Settings. Each event carries only its
/// name, interface language, platform and whole days since
/// install: no id, no text, nothing about what was read. Failures are
/// swallowed; counting must never get in the way of reading.
///
/// The Settings switch is the only gate, and it is opt-in: default off, and
/// both destinations stay silent until the reader turns it on. Turning it off
/// is persisted first, cancels sends in flight, sends one final disclosed
/// `settings_analytics_opt_out` event, deletes the analytics identity and the
/// install day, and then sends nothing more.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../features/explain/explain_service.dart';
import 'posthog.dart';
import 'telemetry_gate.dart';

const _enabledKey = 'usageSharingEnabled';
const _installKey = 'installDay';
const _lastOpenKey = 'lastOpenPingDay';
const _firstValueKey = 'firstValueAt';

enum UsageEvent {
  appOpen('app_open', 'app_opened'),
  dailySessionDone('daily_session_done', 'daily_session_done'),
  pathStarted('path_started', 'path_started'),
  cardShared('card_shared', 'card_shared'),
  reminderEnabled('reminder_enabled', 'reminder_enabled'),

  /// The on-ramp, counted at the two points that decide whether a beginner
  /// stays: the first verse they could read, and the first review they
  /// finished. No text, no timing — the minutes themselves stay on the device.
  firstVerseRead('first_verse_read', 'first_verse_read'),
  firstReviewDone('first_review_done', 'first_review_done'),

  /// The tip jar, opened, started and completed. Counted like everything
  /// else here: only if the reader opted in, and never tied to an account
  /// because there are no accounts. The tier is a name, never a price the
  /// store did not say.
  supportOpened('support_opened', 'support_opened'),
  supportStarted('support_started', 'purchase_started'),
  supportCompleted('support_completed', 'purchase_completed'),

  /// Store-side failure, so a funnel can tell "did not finish" from "broke".
  supportFailed('support_failed', 'purchase_failed'),

  /// Onboarding reached the reader screen, however they left it (finished or
  /// skipped). No answers: the tradition they picked stays on the device.
  onboardingCompleted('onboarding_completed', 'onboarding_completed'),

  /// A chapter on screen. The book is an enum id (`GEN`, `JHN`) plus which
  /// testament; the chapter and verse numbers are never sent, and neither is
  /// anything the reader looked up while they were there.
  chapterRead('chapter_read', 'chapter_read'),

  /// The first chapter ever read on this device: the moment the product
  /// delivers. Sent once.
  firstValue('first_value', 'first_value'),

  /// A depth pane under a tapped word that the reader actively opened:
  /// `senses`, `root`, `forms` or `syntax_tree`. A layer name, nothing else.
  /// The panes that are simply always shown (participants, qere/ketiv) do not
  /// count, because nobody chose them.
  depthLayerOpened('depth_layer_opened', 'depth_layer_opened'),

  /// Every occurrence of a word, for concordance work.
  wordStudyOpened('word_study_opened', 'word_study_opened'),

  /// A step of the beginner on-ramp (`/start`) finished: letters, first verse,
  /// first review.
  beginnerLessonCompleted('beginner_lesson_completed', 'beginner_lesson_completed'),

  /// Sent once, before the switch takes effect, so an opt-out is visible.
  analyticsOptOut('analytics_opt_out', 'settings_analytics_opt_out');

  const UsageEvent(this.wireName, this.postHogName);

  /// The name the Aleph proxy counts.
  final String wireName;

  /// The name PostHog stores. Some differ so PostHog funnels read the same
  /// across every product.
  final String postHogName;
}

String _dateKey(DateTime now) {
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}

DateTime _localDay(DateTime now) => DateTime(now.year, now.month, now.day);

class UsageEvents {
  UsageEvents._();

  /// Clients currently sending an event, so opting out can stop work under way.
  static final Set<http.Client> _activeClients = {};

  /// In-flight milestone guards: the durable stamp is only written after a
  /// destination accepts the event, so a failed send can be retried.
  static String? _pendingOpenDay;
  static String? _pendingFirstValue;

  static http.Client _openTrackedClient() {
    final client = http.Client();
    _activeClients.add(client);
    return client;
  }

  static void _closeTrackedClient(http.Client? client) {
    if (client == null) return;
    _activeClients.remove(client);
    client.close();
  }

  /// Clears the in-memory milestone guards, e.g. after an opt-out.
  static void clearPendingMilestones() {
    _pendingOpenDay = null;
    _pendingFirstValue = null;
  }

  /// Aborts every usage event request still in flight and clears the
  /// milestone guards so a later opt-in starts clean.
  static void cancelInFlight() {
    for (final client in _activeClients.toList()) {
      client.close();
    }
    _activeClients.clear();
    clearPendingMilestones();
  }

  static void _clearPending({required bool open, required bool firstValue}) {
    if (open) _pendingOpenDay = null;
    if (firstValue) _pendingFirstValue = null;
  }

  /// Computes a valid install day (yyyy-mm-dd) without writing it, so a
  /// concurrent opt-out cannot be followed by this call recreating the key.
  static ({String day, bool needsWrite}) _installDayValue(
    SharedPreferences prefs,
    DateTime now,
  ) {
    final today = _dateKey(now);
    final raw = prefs.getString(_installKey);
    final parsed = raw == null ? null : DateTime.tryParse(raw);
    if (raw != null && parsed != null && !parsed.isAfter(_localDay(now))) {
      return (day: raw, needsWrite: false);
    }
    return (day: today, needsWrite: true);
  }

  /// Returns a valid install day, persisting a reset only when needed.
  static Future<String> _validInstallDay(
    SharedPreferences prefs,
    DateTime now,
  ) async {
    final value = _installDayValue(prefs, now);
    if (value.needsWrite) {
      await prefs.setString(_installKey, value.day);
    }
    return value.day;
  }

  static int _daysSince(String installDay) {
    final parsed = DateTime.tryParse(installDay);
    if (parsed == null) return 0;
    final now = _localDay(DateTime.now());
    final days = now.difference(_localDay(parsed)).inDays;
    return days < 0 ? 0 : days;
  }

  /// Sends [event] if the reader opted in.
  ///
  /// Two destinations, one gate: the proxy (when this build has one) and
  /// PostHog (always, since its key ships in the app). Either can fail alone
  /// without affecting the other, and neither can affect reading.
  ///
  /// The network work is dispatched, not awaited. Callers await this method
  /// before opening the tip jar sheet or marking a purchase in progress, and a
  /// slow analytics endpoint must never be visible as the app hanging. Both
  /// senders swallow their own failures and time out at 5 s.
  static Future<void> record(
    UsageEvent event, {
    Map<String, Object?> properties = const {},
  }) async {
    if (kIsWeb) return;
    // A development build must not write into the production counts: a
    // simulator pass or a test boot is not a reader. Consent below is a second,
    // independent gate.
    if (!TelemetryGate.usageCounts) return;
    var stampOpen = false;
    var stampFirstValue = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_enabledKey) ?? false)) return;

      final now = DateTime.now();
      final today = _dateKey(now);
      final installInfo = _installDayValue(prefs, now);
      final installDay = installInfo.day;
      if (event == UsageEvent.appOpen) {
        // One open per day, so the counts mean "people", not "launches".
        if (prefs.getString(_lastOpenKey) == today || _pendingOpenDay == today) {
          return;
        }
        _pendingOpenDay = today;
        stampOpen = true;
      }
      if (event == UsageEvent.firstValue) {
        if (prefs.getInt(_firstValueKey) != null ||
            _pendingFirstValue == today) {
          return;
        }
        _pendingFirstValue = today;
        stampFirstValue = true;
      }

      final language = prefs.getString('appLanguage') ?? 'en';
      final day = _daysSince(installDay);
      final needsPostHog = postHogEnabled();
      bool stillEnabled() => prefs.getBool(_enabledKey) ?? false;
      String? distinctId;
      if (needsPostHog) {
        try {
          distinctId = await analyticsDistinctId(isAllowed: stillEnabled);
        } catch (_) {
          _clearPending(open: stampOpen, firstValue: stampFirstValue);
          return;
        }
      }

      // Consent may have changed while preferences and the id were read.
      if (!stillEnabled()) {
        _clearPending(open: stampOpen, firstValue: stampFirstValue);
        return;
      }
      if (installInfo.needsWrite) {
        await prefs.setString(_installKey, installInfo.day);
        if (!stillEnabled()) {
          _clearPending(open: stampOpen, firstValue: stampFirstValue);
          return;
        }
      }

      final sends = <Future<bool>>[];
      if (kAiProxyUrl.isNotEmpty) {
        sends.add(_sendToProxy(event, language, day));
      }
      if (needsPostHog) {
        sends.add(
          _sendPostHogTracked(
            event,
            properties,
            language,
            day,
            distinctId,
          ),
        );
      }
      if (sends.isEmpty) {
        _clearPending(open: stampOpen, firstValue: stampFirstValue);
        return;
      }

      unawaited(
        Future.wait(sends).then((results) async {
          final accepted = results.any((ok) => ok);
          try {
            if (!accepted) {
              _clearPending(open: stampOpen, firstValue: stampFirstValue);
              return;
            }
            final prefs = await SharedPreferences.getInstance();
            if (!(prefs.getBool(_enabledKey) ?? false)) {
              _clearPending(open: stampOpen, firstValue: stampFirstValue);
              return;
            }
            if (stampOpen) {
              await prefs.setString(_lastOpenKey, today);
              if (_pendingOpenDay == today) _pendingOpenDay = null;
            }
            if (stampFirstValue) {
              await prefs.setInt(
                _firstValueKey,
                DateTime.now().millisecondsSinceEpoch,
              );
              if (_pendingFirstValue == today) _pendingFirstValue = null;
            }
          } catch (_) {
            _clearPending(open: stampOpen, firstValue: stampFirstValue);
          }
        }),
      );
    } catch (e) {
      _clearPending(open: stampOpen, firstValue: stampFirstValue);
      if (kDebugMode) debugPrint('UsageEvents: $e');
    }
  }

  static Future<bool> _sendToProxy(
    UsageEvent event,
    String language,
    int day,
  ) async {
    if (kAiProxyUrl.isEmpty) return false;
    final client = _openTrackedClient();
    try {
      final response = await client
          .post(
            Uri.parse(kAiProxyUrl).resolve('/event'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': event.wireName,
              'language': language,
              'platform': Platform.operatingSystem,
              'day': day,
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (kDebugMode) {
          debugPrint('UsageEvents: proxy answered ${response.statusCode}');
        }
        return false;
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('UsageEvents: $e');
      return false;
    } finally {
      _closeTrackedClient(client);
    }
  }

  static Future<bool> _sendPostHogTracked(
    UsageEvent event,
    Map<String, Object?> properties,
    String language,
    int day,
    String? distinctId,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    final client = debugPostHogClient == null ? _openTrackedClient() : null;
    try {
      return await sendToPostHog(
        optedIn: true, // checked by record before dispatch
        event: event.postHogName,
        properties: {...properties, 'days_since_install': day},
        locale: language,
        distinctId: distinctId,
        client: client,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('UsageEvents: $e');
      return false;
    } finally {
      _closeTrackedClient(client);
    }
  }

  /// Sends the one disclosed event that closes an opt-out.
  ///
  /// Called only after `usageSharingEnabled` has been persisted as false and
  /// in-flight sends have been cancelled. The normal gate would refuse this
  /// event, so it bypasses only that gate, never the build gate.
  static Future<void> recordAnalyticsOptOut(SharedPreferences prefs) async {
    if (kIsWeb || !TelemetryGate.usageCounts) return;
    try {
      final now = DateTime.now();
      final installDay = await _validInstallDay(prefs, now);
      final day = _daysSince(installDay);
      final language = prefs.getString('appLanguage') ?? 'en';
      final sends = <Future<bool>>[];
      if (kAiProxyUrl.isNotEmpty) {
        sends.add(_sendToProxy(UsageEvent.analyticsOptOut, language, day));
      }
      if (postHogEnabled()) {
        String? id = await existingAnalyticsDistinctId();
        id ??= await analyticsDistinctId();
        sends.add(
          _sendPostHogTracked(
            UsageEvent.analyticsOptOut,
            const {},
            language,
            day,
            id,
          ),
        );
      }
      if (sends.isNotEmpty) {
        await Future.wait(sends);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('UsageEvents: $e');
    }
  }

  /// True when the app has anywhere to send counts. The Settings switch shows
  /// only then, so it is never a dead control.
  static bool get isConfigured => kAiProxyUrl.isNotEmpty || postHogEnabled();

  /// Records a chapter on screen, and `first_value` the first time a chapter is
  /// read with consent. The milestone is the first chapter we are allowed to
  /// measure, not the first chapter ever opened.
  static Future<void> recordChapterRead({
    required String bookId,
    required bool isOldTestament,
  }) async {
    await record(
      UsageEvent.chapterRead,
      properties: {'book': bookId, 'testament': isOldTestament ? 'ot' : 'nt'},
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_enabledKey) ?? false)) return;
      if (prefs.getInt(_firstValueKey) != null) return;
      await record(UsageEvent.firstValue);
    } catch (e) {
      if (kDebugMode) debugPrint('UsageEvents: $e');
    }
  }
}

class UsageSharingState {
  final bool enabled;
  final bool loaded;
  final bool busy;

  const UsageSharingState({
    this.enabled = false,
    this.loaded = false,
    this.busy = false,
  });

  UsageSharingState copyWith({bool? enabled, bool? loaded, bool? busy}) =>
      UsageSharingState(
        enabled: enabled ?? this.enabled,
        loaded: loaded ?? this.loaded,
        busy: busy ?? this.busy,
      );
}

/// The Settings switch.
final usageSharingProvider =
    StateNotifierProvider<UsageSharingNotifier, UsageSharingState>(
      (ref) => UsageSharingNotifier(),
    );

class UsageSharingNotifier extends StateNotifier<UsageSharingState> {
  UsageSharingNotifier() : super(const UsageSharingState()) {
    _load();
  }

  bool _busy = false;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_enabledKey) ?? false;
      if (!enabled) {
        // A previous opt-out that could not finish removing its local data is
        // cleaned up on the next load, without sending anything.
        await _cleanupLocal(prefs);
      }
      if (mounted) {
        state = UsageSharingState(enabled: enabled, loaded: true);
      }
    } catch (_) {
      // Failed load is not consent: stay off, never send.
      if (mounted) {
        state = const UsageSharingState(enabled: false, loaded: true);
      }
    }
  }

  Future<bool> _cleanupLocal(SharedPreferences prefs) async {
    var cleaned = true;
    try {
      if (!(await prefs.remove(_installKey))) cleaned = false;
      if (!(await prefs.remove(_lastOpenKey))) cleaned = false;
      if (!(await prefs.remove(_firstValueKey))) cleaned = false;
      if (!(await clearAnalyticsIdentity())) cleaned = false;
    } catch (_) {
      cleaned = false;
    }
    return cleaned;
  }

  /// Saves the switch first. Returns false when the write failed, leaving the
  /// state unchanged so the UI can show the error and offer a retry.
  Future<bool> set(bool enabled) async {
    if (_busy) return false;
    _busy = true;
    if (mounted) state = state.copyWith(busy: true);
    try {
      final SharedPreferences prefs;
      try {
        prefs = await SharedPreferences.getInstance();
      } catch (_) {
        return false;
      }

      if (enabled) {
        if (prefs.getBool(_enabledKey) ?? false) {
          if (mounted) {
            state = const UsageSharingState(enabled: true, loaded: true);
          }
          return true;
        }
        // A previous opt-out cleanup may have failed; start the new identity
        // clean before enabling again.
        if (!await _cleanupLocal(prefs)) return false;
        final bool saved;
        try {
          saved = await prefs.setBool(_enabledKey, true);
          if (!saved) {
            try {
              await prefs.reload();
            } catch (_) {}
            return false;
          }
        } catch (_) {
          try {
            await prefs.reload();
          } catch (_) {}
          return false;
        }
        if (mounted) {
          state = const UsageSharingState(enabled: true, loaded: true);
        }
        return true;
      }

      final bool wasEnabled;
      final bool saved;
      try {
        wasEnabled =
            (prefs.getBool(_enabledKey) ?? false) ||
            (mounted && state.enabled);
        saved = await prefs.setBool(_enabledKey, false);
        if (!saved) {
          try {
            await prefs.reload();
          } catch (_) {}
          return false;
        }
      } catch (_) {
        try {
          await prefs.reload();
        } catch (_) {}
        return false;
      }

      // Persisted off first; the switch is off now even while the final event
      // and cleanup run. A busy switch refuses a second tap.
      if (mounted) {
        state = const UsageSharingState(
          enabled: false,
          loaded: true,
          busy: true,
        );
      }
      UsageEvents.cancelInFlight();
      if (wasEnabled) {
        await UsageEvents.recordAnalyticsOptOut(prefs);
      }
      // A cleanup failure is retried on next load; the switch itself was saved.
      await _cleanupLocal(prefs);
      return true;
    } finally {
      _busy = false;
      if (mounted) state = state.copyWith(busy: false);
    }
  }
}
