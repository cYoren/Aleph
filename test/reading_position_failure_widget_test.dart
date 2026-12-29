/// A failed verse-position write during reading is shown with a retry.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/models/book.dart';
import 'package:original_bible/data/models/lexicon_entry.dart';
import 'package:original_bible/data/models/translation.dart';
import 'package:original_bible/data/models/verse.dart';
import 'package:original_bible/data/models/word.dart';
import 'package:original_bible/features/reading/reading_provider.dart';
import 'package:original_bible/features/reading/reading_screen.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/providers/database_provider.dart';
import 'package:original_bible/data/database/reader_progress.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FakeBibleDao extends BibleDAO {
  @override
  Future<List<Book>> getBooks() async => [
    Book(
      id: 1,
      abbreviation: 'GEN',
      name: 'Genesis',
      testament: 'OT',
      order: 1,
      chapterCount: 50,
    ),
  ];
  @override
  Future<List<Verse>> getVersesForChapter(String bookId, int chapter) async => [
    for (var i = 1; i <= 30; i++)
      Verse(
        id: '$bookId.$chapter.$i',
        bookId: bookId,
        chapter: chapter,
        verseNumber: i,
        textContent: 'בראשית $i',
      ),
  ];
  @override
  Future<Map<String, String>> getTranslationVersesForChapter(
    String bookId,
    int chapter,
    String translationId,
  ) async => {
    for (var i = 1; i <= 30; i++) '$bookId.$chapter.$i': 'In the beginning $i',
  };
  @override
  Future<List<Verse>> search(String query, {required String translationId}) async => [];
  @override
  Future<List<Word>> getWordsForVerse(String verseId) async => [];
  @override
  Future<LexiconEntry?> getLexiconEntry(String key) async => null;
  @override
  Future<List<Translation>> getTranslations() async => [
    Translation(id: 'KJV', name: 'KJV', language: 'en', abbreviation: 'KJV'),
  ];
}

class _FailingPositionStore extends InMemorySharedPreferencesStore {
  _FailingPositionStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key.contains('readingPosition')) return false;
    return super.setValue(valueType, key, value);
  }
}


class _ToggleProgressStore extends ReaderProgressStore {
  bool fail = true;
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<bool> write(String key, String value) async {
    if (fail) return false;
    values[key] = value;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Gentium')
      ..addFont(rootBundle.load('assets/fonts/Gentium-Regular.ttf'));
    await loader.load();
  });

  testWidgets('scroll end with a failed position write shows a retry', (
    tester,
  ) async {
    SharedPreferencesStorePlatform.instance = _FailingPositionStore({
      'flutter.appLanguage': 'en',
      'flutter.translation': 'KJV',
      'flutter.hasCompletedOnboarding': true,
      'flutter.hasSeenReadingHint': true,
      'flutter.lastReadBook': 'GEN',
      'flutter.lastReadChapter': 1,
      'flutter.verse:GEN:1': 1,
    });
    SharedPreferences.resetStatic();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bibleDaoProvider.overrideWithValue(_FakeBibleDao())],
        child: MaterialApp(
          locale: const Locale('en'),
          theme: AppTheme.light('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ReadingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.fling(find.byType(CustomScrollView).first, const Offset(0, -600), 2000);
    await tester.pumpAndSettle();

    expect(
      find.text('Could not save this setting. Try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('chapter change with a failed position write keeps the text', (
    tester,
  ) async {
    SharedPreferencesStorePlatform.instance = _FailingPositionStore({
      'flutter.appLanguage': 'en',
      'flutter.translation': 'KJV',
      'flutter.hasCompletedOnboarding': true,
      'flutter.hasSeenReadingHint': true,
      'flutter.lastReadBook': 'GEN',
      'flutter.lastReadChapter': 1,
      'flutter.verse:GEN:1': 1,
    });
    SharedPreferences.resetStatic();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bibleDaoProvider.overrideWithValue(_FakeBibleDao())],
        child: MaterialApp(
          locale: const Locale('en'),
          theme: AppTheme.light('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ReadingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ReadingScreen)),
    );

    await container.read(readingProvider.notifier).loadChapter('GEN', 2);
    await tester.pumpAndSettle();

    final state = container.read(readingProvider);
    expect(state.errorMessage, isNull);
    expect(state.chapter, 2);
    expect(state.verses, isNotEmpty);
    expect(state.positionSaveFailures, 1);
    expect(find.text('Could not load this content. Try again.'), findsNothing);
    expect(
      find.text('Could not save this setting. Try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale retry never overwrites a newer loaded chapter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'appLanguage': 'en',
      'translation': 'KJV',
      'hasCompletedOnboarding': true,
      'hasSeenReadingHint': true,
    });
    final progress = _ToggleProgressStore();
    ReaderProgressStore.debugOverride = progress;
    addTearDown(() => ReaderProgressStore.debugOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bibleDaoProvider.overrideWithValue(_FakeBibleDao())],
        child: MaterialApp(
          locale: const Locale('en'),
          theme: AppTheme.light('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ReadingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ReadingScreen)),
    );
    final notifier = container.read(readingProvider.notifier);

    await notifier.loadChapter('GEN', 2);
    await tester.pumpAndSettle();
    expect(container.read(readingProvider).positionSaveFailures, 1);

    progress.fail = false;
    await notifier.loadChapter('GEN', 3);
    await tester.pumpAndSettle();
    await notifier.retrySavePosition();
    await tester.pumpAndSettle();

    final settings = container.read(settingsProvider);
    expect(settings.lastReadBook, 'GEN');
    expect(settings.lastReadChapter, 3);
  });

}
