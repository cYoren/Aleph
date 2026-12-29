import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/models/book.dart';
import 'package:original_bible/data/models/lexicon_entry.dart';
import 'package:original_bible/data/models/translation.dart';
import 'package:original_bible/data/models/verse.dart';
import 'package:original_bible/data/models/word.dart';
import 'package:original_bible/features/explain/explain_provider.dart';
import 'package:original_bible/features/explain/explain_service.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:original_bible/features/settings/settings_screen.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/providers/book_names_provider.dart';
import 'package:original_bible/providers/database_provider.dart';
import 'package:original_bible/providers/translations_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FakeBibleDao extends BibleDAO {
  @override
  Future<List<Translation>> getTranslations() async => [
    Translation(
      id: 'KJV',
      name: 'King James Version',
      language: 'en',
      abbreviation: 'KJV',
    ),
  ];

  @override
  Future<List<Book>> getBooks() async => [];
  @override
  Future<List<Verse>> getVersesForChapter(String bookId, int chapter) async => [];
  @override
  Future<Map<String, String>> getTranslationVersesForChapter(
    String bookId,
    int chapter,
    String translationId,
  ) async => {};
  @override
  Future<List<Verse>> search(String query, {required String translationId}) async => [];
  @override
  Future<List<Word>> getWordsForVerse(String verseId) async => [];
  @override
  Future<LexiconEntry?> getLexiconEntry(String key) async => null;
}

class _FailingWriteStore extends InMemorySharedPreferencesStore {
  _FailingWriteStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

Widget _app(Widget child) {
  return ProviderScope(
    overrides: [
      bibleDaoProvider.overrideWithValue(_FakeBibleDao()),
      translationsProvider.overrideWith(
        (ref) async => [
          Translation(
            id: 'KJV',
            name: 'King James Version',
            language: 'en',
            abbreviation: 'KJV',
          ),
        ],
      ),
      explainServiceProvider.overrideWithValue(
        ExplainService(
          apiKeyOverride: 'test-key',
          client: MockClient((_) async => throw StateError('not called')),
        ),
      ),
      bookNamesProvider.overrideWithValue(BookNames.empty),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      theme: AppTheme.light('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

Future<void> _pumpSettings(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(_app(const SettingsScreen()));
  await tester.pumpAndSettle();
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
      'aiExplainEnabled': true,
      'crashReportingEnabled': true,
      'usageSharingEnabled': false,
      'appLanguage': 'en',
      'hasCompletedOnboarding': true,
    });
  });

  for (final entry in {
    'phone': const Size(390, 844),
    'tablet': const Size(834, 1112),
  }.entries) {
    testWidgets('settings with consent switches fits at ${entry.key}', (
      tester,
    ) async {
      await _pumpSettings(tester, entry.value);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Send crash reports'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Send crash reports'), findsOneWidget);
      expect(find.text('Share anonymous usage counts'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('AI switch shows the limit reset time when exhausted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'aiExplainEnabled': true,
      'aiExplainUsedToday': 5,
      'aiExplainUsageDay': aiUsageDayKey(DateTime.now()),
      'crashReportingEnabled': true,
      'usageSharingEnabled': false,
      'appLanguage': 'en',
      'hasCompletedOnboarding': true,
    });
    await _pumpSettings(tester, const Size(390, 844));
    await tester.scrollUntilVisible(
      find.textContaining('Daily limit reached'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Daily limit reached'), findsOneWidget);
    expect(find.textContaining('reset at'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed save shows an error and leaves the switch on', (
    tester,
  ) async {
    SharedPreferencesStorePlatform.instance = _FailingWriteStore({
      'flutter.aiExplainEnabled': true,
      'flutter.crashReportingEnabled': true,
      'flutter.usageSharingEnabled': false,
      'flutter.appLanguage': 'en',
      'flutter.hasCompletedOnboarding': true,
    });
    SharedPreferences.resetStatic();

    await _pumpSettings(tester, const Size(390, 844));
    await tester.scrollUntilVisible(
      find.text('Send crash reports'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Send crash reports'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Could not save this setting. Try again.'), findsOneWidget);
    final tile = tester.widget<SwitchListTile>(
      find.ancestor(
        of: find.text('Send crash reports'),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(tile.value, isTrue);

    SharedPreferences.setMockInitialValues({});
  });
}
