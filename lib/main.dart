import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Desktop-only local testing path: the SQLite FFI factory that stands in for
// the native sqflite plugin on Linux/Windows. It stays a dev dependency because
// no shipped mobile/macOS build ever imports it, so the analyzer's
// `depend_on_referenced_packages` hint is intentionally silenced here.
// ignore: depend_on_referenced_packages
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;
import 'package:original_bible/shared/constants/app_identity.dart';

import 'l10n/generated/app_localizations.dart';
import '../app/router.dart';
import 'core/review_reminder.dart';
import 'core/usage_events.dart';
import 'core/licenses.dart';
import '../app/theme.dart';
import 'core/telemetry_startup.dart';
import '../features/settings/settings_provider.dart';
import '../providers/translations_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerContentLicenses();
  // Desktop (local testing) has no native sqflite; use the FFI factory.
  if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await startWithTelemetry(release: kReleaseMode, runApp: _runApp);
}

/// Everything that used to live in the Sentry `appRunner`: the app must start
/// the same way whether or not this build reports.
Future<void> _runApp() async {
  ReviewReminder.init(router.push).then((_) => ReviewReminder.reschedule());
  // Recount due words whenever the learner leaves, so tonight's reminder
  // reflects the reviews they just did.
  AppLifecycleListener(
    onPause: ReviewReminder.reschedule,
    onResume: () {
      UsageEvents.record(UsageEvent.appOpen);
      ReviewReminder.reschedule();
    },
  );
  UsageEvents.record(UsageEvent.appOpen);
  // Riverpod 3 retries a failed provider up to ten times with a growing delay
  // (200 ms to 6.4 s, ~30 s total). Everything here reads the bundled database
  // or local prefs: a failure is a real problem worth showing at once, not a
  // transient network blip, so keep the 2.x behaviour of surfacing it.
  runApp(
    ProviderScope(retry: (_, _) => null, child: const OriginalBibleApp()),
  );
}

class OriginalBibleApp extends ConsumerWidget {
  const OriginalBibleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    ref.listen(translationsProvider, (previous, next) {
      if (!ref.read(settingsProvider).isLoaded) return;
      final translations = next.value;
      if (translations == null || translations.isEmpty) return;
      final enabledIds = translations.map((t) => t.id).toSet();
      ref
          .read(settingsProvider.notifier)
          .ensureEnabledTranslationSelection(enabledIds);
    });

    ref.listen<SettingsState>(settingsProvider, (previous, next) {
      if (!next.isLoaded) return;
      final translations = ref.read(translationsProvider).value;
      if (translations == null || translations.isEmpty) return;
      final enabledIds = translations.map((t) => t.id).toSet();
      ref
          .read(settingsProvider.notifier)
          .ensureEnabledTranslationSelection(enabledIds);
    });

    return MaterialApp.router(
      onGenerateTitle: (context) =>
          AppLocalizations.of(context)?.appTitle ?? AppIdentity.publicAppName,

      // Localization
      locale: Locale(settings.appLanguage),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,

      // Theme
      themeMode: settings.themeMode,
      theme: AppTheme.light(settings.appLanguage),
      darkTheme: AppTheme.dark(settings.appLanguage),

      // Keep edge-to-edge status icons legible on pages without an AppBar.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: child ?? const SizedBox.shrink(),
      ),

      // Router - use static router
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
