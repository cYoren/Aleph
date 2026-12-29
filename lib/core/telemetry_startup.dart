/// Starts the app, with crash reporting only when this build may report.
///
/// This exists because of a trap: handing `SentryFlutter.init` a null DSN does
/// **not** silence the SDK, it throws `ArgumentError('DSN is required.')`
/// (sentry 10.3.0, `lib/src/sentry.dart` and `hub.dart`), so `main()` would die
/// before the first frame and the app would never launch. A build that must stay
/// silent therefore has to skip the initialisation entirely, not pass it null.
///
/// See `core/telemetry_gate.dart` for which builds report.
library;

import 'package:sentry_flutter/sentry_flutter.dart';

import 'telemetry_gate.dart';
import 'telemetry_scrub.dart';

/// Runs [runApp], wrapped in Sentry when [release] says this build may report
/// and the reader has not switched crash reports off.
///
/// Separate from `main()` so the silent path can be tested without a simulator
/// and without the production project.
Future<void> startWithTelemetry({
  required bool release,
  required Future<void> Function() runApp,
  Future<bool> Function()? crashReportingAllowedOverride,
}) async {
  final config = sentryConfigFor(release: release);
  final dsn = config.dsn;
  if (dsn == null) {
    await runApp();
    return;
  }
  final allowed =
      await (crashReportingAllowedOverride ?? crashReportingAllowed)();
  if (!allowed) {
    await runApp();
    return;
  }

  await SentryFlutter.init(
    (options) {
      options.dsn = dsn;
      options.environment = config.environment;
      // 10% of sessions: enough to see a slow screen without paying for all of them.
      options.tracesSampleRate = 0.1;
      // Never attach IPs or account emails on its own.
      options.sendDefaultPii = false;
      // The reader's text, questions and URL parameters never leave the device.
      options.beforeSend = (event, hint) => scrubSentryEvent(event);
      options.beforeSendTransaction = (transaction, hint) {
        scrubSentryEvent(transaction);
        transaction.spans.clear();
        return transaction;
      };
      options.beforeBreadcrumb = (breadcrumb, hint) =>
          scrubBreadcrumb(breadcrumb);
    },
    appRunner: runApp,
  );
}
