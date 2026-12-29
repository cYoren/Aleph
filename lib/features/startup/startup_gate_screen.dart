import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/database/database_mobile.dart';
import '../../features/onboarding/first_run.dart';
import '../../features/settings/settings_provider.dart';
import '../../l10n/generated/app_localizations.dart';

/// Jump straight to a screen on launch, for development and store screenshots:
///
///     flutter run --dart-define=START=/reading
///     flutter run --dart-define=START=/search
///
/// This is the same escape hatch Cirdoku, Tessera and Binar.io use, and it is
/// what makes screenshot capture scriptable without driving the UI. Empty in
/// every normal build, and guarded by kDebugMode so a release that somehow
/// carried the define still routes players through onboarding.
const String _startRoute = String.fromEnvironment('START');

class StartupGateScreen extends ConsumerStatefulWidget {
  const StartupGateScreen({
    super.key,
    this.prepareDatabase,
    this.forceDatabaseCheck,
  });

  /// Test seams: force the startup database check and replace its work.
  final Future<void> Function()? prepareDatabase;
  final bool? forceDatabaseCheck;

  @override
  ConsumerState<StartupGateScreen> createState() => _StartupGateScreenState();
}

class _StartupGateScreenState extends ConsumerState<StartupGateScreen> {
  bool _navigated = false;
  bool _databaseReady = false;
  bool _databaseChecking = false;
  Object? _databaseError;

  @override
  void initState() {
    super.initState();
    final runCheck = widget.forceDatabaseCheck ?? kReleaseMode;
    if (!runCheck) {
      _databaseReady = true;
      _touchLaunch();
    } else {
      _databaseChecking = true;
      _runDatabaseCheck();
    }
  }

  void _touchLaunch() {
    // The clock for "your first verse in N minutes" starts at the first launch
    // of the app, not when the reader reaches the reading screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(firstRunProvider.notifier).touchLaunch();
    });
  }

  Future<void> _runDatabaseCheck() async {
    try {
      final check = widget.prepareDatabase;
      if (check != null) {
        await check();
      } else {
        await DatabaseHelper.instance.database;
      }
      if (!mounted) return;
      setState(() {
        _databaseReady = true;
        _databaseChecking = false;
        _databaseError = null;
      });
      _touchLaunch();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _databaseChecking = false;
        _databaseError = e;
      });
    }
  }

  void _retryDatabase() {
    if (_databaseChecking) return;
    setState(() {
      _databaseChecking = true;
      _databaseError = null;
    });
    _runDatabaseCheck();
  }

  void _navigateIfReady(SettingsState settings, FirstRunState firstRun) {
    if (_navigated ||
        !_databaseReady ||
        !settings.isLoaded ||
        settings.loadFailed ||
        !firstRun.isLoaded ||
        !mounted) {
      return;
    }

    _navigated = true;
    final nextRoute = (kDebugMode && _startRoute.isNotEmpty)
        ? _startRoute
        : (settings.hasCompletedOnboarding ? '/' : '/language');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.go(nextRoute);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final firstRun = ref.watch(firstRunProvider);
    _navigateIfReady(settings, firstRun);

    if (_databaseError != null) {
      final l10n = AppLocalizations.of(context)!;
      final error = _databaseError;
      final noSpace =
          error is BundledDatabaseException &&
          error.reason == 'insufficient-space';
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.databaseRecoveryTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  noSpace
                      ? l10n.databaseRecoveryNoSpace
                      : l10n.databaseRecoveryGeneric,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _databaseChecking ? null : _retryDatabase,
                  child: _databaseChecking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.tryAgain),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (settings.loadFailed) {
      final l10n = AppLocalizations.of(context)!;
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.contentLoadError,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.read(settingsProvider.notifier).reload(),
                  child: Text(l10n.tryAgain),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
