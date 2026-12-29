/// One place that decides whether this build may report anything at all.
///
/// Two things leave the app by themselves: crashes and hangs (Sentry) and the
/// opt-in usage counts (the proxy and PostHog). Both used to be wired into
/// every build, so a simulator launch, a local device run or a test that boots
/// the app wrote into the same production projects the store builds use. Sentry
/// ALEPH-3 and ALEPH-4 were exactly that: one debug simulator pass whose "app
/// hangs" were the bundled database unpacking under the JIT and the smoke's own
/// terminate calls.
///
/// A released app is always a release build, so gating on [kReleaseMode] leaves
/// every shipped behaviour untouched while making a development build silent.
library;

import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted switch for crash reports. Absent means the default (on), which
/// keeps existing installs reporting crashes until the reader switches it off.
const String kCrashReportingPreferenceKey = 'crashReportingEnabled';

/// Public by design: it ships inside the app and cannot read anything.
const String kSentryDsn =
    'https://e39562958e8e46bfef713a8c56fd91b5@o4510739590742016.ingest.us.sentry.io/4512405014183936';

/// The DSN a build reports to, or null when it must stay silent.
///
/// A null DSN is not something the SDK accepts (it throws), it is the signal to
/// skip initialisation entirely: see `core/telemetry_startup.dart`. Expressed as
/// a function of `release` rather than read from [kReleaseMode] directly so both
/// answers can be tested.
String? sentryDsnFor({required bool release}) => release ? kSentryDsn : null;

/// One decision, in one object, so `main.dart` cannot mix and match: the DSN and
/// the environment a build reports with.
class SentryConfig {
  const SentryConfig({required this.dsn, required this.environment});

  /// Null means "this build must not initialise the SDK at all". It must never
  /// be handed to the SDK: sentry 10 throws on a null DSN.
  final String? dsn;
  final String environment;
}

SentryConfig sentryConfigFor({required bool release}) => SentryConfig(
      dsn: sentryDsnFor(release: release),
      environment: sentryEnvironmentFor(release: release),
    );

/// Labels the environment on every event, so a release report is never confused
/// with a development one.
String sentryEnvironmentFor({required bool release}) =>
    release ? 'production' : 'debug';

/// Whether the opt-in usage counts may be dispatched at all. Consent is a
/// second, independent gate inside `UsageEvents.record`.
bool usageCountsFor({required bool release}) => release;

/// Test seam. A test process is a debug build, so the tests that prove what
/// `record()` does when the reader has opted in must be able to open the gate;
/// they set this and reset it in `tearDown`. Nothing in `lib/` may set it.
@visibleForTesting
bool? debugUsageCountsOverride;

/// Whether crash reporting is allowed to start on this launch.
///
/// Reads the Settings switch. A fresh install or an install that predates the
/// switch has no stored value and keeps today's default (on). If preferences
/// cannot be read, the answer is no: a failed load must never act as consent.
Future<bool> crashReportingAllowed() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!_settingsPreferencesReadable(prefs)) return false;
    return prefs.getBool(kCrashReportingPreferenceKey) ?? true;
  } catch (_) {
    return false;
  }
}

/// Mirrors the typed reads in SettingsNotifier._loadSettings. If any stored
/// value has the wrong type, settings load will fail, and that failure must
/// not silently leave Sentry reporting on.
bool _settingsPreferencesReadable(SharedPreferences prefs) {
  try {
    prefs.getInt('themeMode');
    prefs.getDouble('fontSize');
    prefs.getString('translation');
    final lastReadBook = prefs.getString('lastReadBook') ?? 'GEN';
    final lastReadChapter = prefs.getInt('lastReadChapter') ?? 1;
    prefs.getInt('verse:$lastReadBook:$lastReadChapter');
    prefs.getBool('showPronunciation');
    prefs.getString('appLanguage');
    prefs.getBool('hasCompletedOnboarding');
    prefs.getBool('learningModeEnabled');
    prefs.getBool('readerModeEnabled');
    prefs.getString('hebrewTextDisplay');
    prefs.getBool('showSenseUnits');
    prefs.getString('tradition');
    prefs.getBool('showWordConnections');
    prefs.getBool('hasSeenReadingHint');
    prefs.getBool('aiExplainEnabled');
    prefs.getBool('aiProUnlocked');
    prefs.getInt('aiExplainUsedToday');
    prefs.getString('aiExplainUsageDay');
    prefs.getBool(kCrashReportingPreferenceKey);
    prefs.getBool('hasManuallySelectedTranslation');
    return true;
  } catch (_) {
    return false;
  }
}

/// What this build should do, resolved once at startup.
class TelemetryGate {
  const TelemetryGate._();

  static SentryConfig get sentry => sentryConfigFor(release: kReleaseMode);

  static bool get usageCounts =>
      debugUsageCountsOverride ?? usageCountsFor(release: kReleaseMode);
}
