/// A bundled database that cannot be prepared shows a named recovery screen
/// and can be retried.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/data/database/database_mobile.dart';
import 'package:original_bible/features/startup/startup_gate_screen.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Future<void> Function() prepareDatabase) {
  final router = GoRouter(
    initialLocation: '/startup',
    routes: [
      GoRoute(
        path: '/startup',
        builder: (context, state) => StartupGateScreen(
          forceDatabaseCheck: true,
          prepareDatabase: prepareDatabase,
        ),
      ),
      GoRoute(
        path: '/language',
        builder: (context, state) => const Scaffold(body: Text('language')),
      ),
    ],
  );
  return ProviderScope(
    child: MaterialApp.router(
      locale: const Locale('en'),
      theme: AppTheme.light('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Gentium')
      ..addFont(rootBundle.load('assets/fonts/Gentium-Regular.ttf'));
    await loader.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'appLanguage': 'en',
      'hasCompletedOnboarding': false,
    });
  });

  for (final entry in {
    'phone': const Size(390, 844),
    'tablet': const Size(834, 1112),
  }.entries) {
    testWidgets('shows the no-space reason and recovers on retry at '
        '${entry.key}', (tester) async {
      await tester.binding.setSurfaceSize(entry.value);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var calls = 0;
      await tester.pumpWidget(
        _app(() async {
          calls++;
          if (calls == 1) {
            throw const BundledDatabaseException('insufficient-space');
          }
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not prepare the Bible text'), findsOneWidget);
      expect(
        find.textContaining('not enough free space'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('language'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('shows the generic recovery reason for another failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(() async => throw StateError('broken copy')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not prepare the Bible text'), findsOneWidget);
    expect(
      find.text('The Bible database could not be prepared. Try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
