/// Failed progress writes stay visible and can be retried.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/database/daos/srs_dao.dart';
import 'package:original_bible/data/database/daos/user_data_dao.dart';
import 'package:original_bible/data/models/book.dart';
import 'package:original_bible/data/models/bookmark.dart';
import 'package:original_bible/data/models/lexicon_entry.dart';
import 'package:original_bible/data/models/translation.dart';
import 'package:original_bible/data/models/verse.dart';
import 'package:original_bible/data/models/word.dart';
import 'package:original_bible/features/bookmarks/bookmarks_screen.dart';
import 'package:original_bible/features/reading/widgets/srs_micro_quiz_sheet.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/providers/book_names_provider.dart';
import 'package:original_bible/providers/bookmarks_provider.dart';
import 'package:original_bible/providers/database_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBibleDao extends BibleDAO {
  @override
  Future<List<Translation>> getTranslations() async => [];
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
  @override
  Future<String?> getVerseTextWithFallback({
    required String translationId,
    required String bookId,
    required int chapter,
    required int verse,
  }) async => 'In the beginning';
}

class _FlakySrsDao extends SrsDao {
  _FlakySrsDao({this.failures = 0, this.delay = Duration.zero});
  int failures;
  Duration delay;
  int calls = 0;

  @override
  Future<void> recordReview(String strongsId, {required bool isCorrect}) async {
    calls++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (calls <= failures) throw StateError('disk full');
  }
}

class _FlakyUserDao extends UserDataDAO {
  _FlakyUserDao(this.bookmarks);
  final List<Bookmark> bookmarks;
  int failures = 1;
  int removeCalls = 0;

  @override
  Future<List<Bookmark>> getBookmarks({String? collectionName}) async =>
      List.of(bookmarks);

  @override
  Future<bool> removeBookmark(String verseId) async {
    removeCalls++;
    if (removeCalls <= failures) throw StateError('disk full');
    final before = bookmarks.length;
    bookmarks.removeWhere((b) => b.verseId == verseId);
    return bookmarks.length != before;
  }
}

Widget _app(Widget home, List<Override> overrides) {
  return ProviderScope(
    overrides: [
      bibleDaoProvider.overrideWithValue(_FakeBibleDao()),
      bookNamesProvider.overrideWithValue(BookNames.empty),
      ...overrides,
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      theme: AppTheme.light('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

Word _word() => Word(
  id: -1,
  verseId: '',
  position: 0,
  displayText: 'אֱלֹהִים',
  strongs: 'H430',
  language: 'heb',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'appLanguage': 'en'});
  });

  testWidgets('a failed review shows the error and can be retried', (
    tester,
  ) async {
    final dao = _FlakySrsDao(failures: 1);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => SrsMicroQuizSheet.show(
                  context,
                  originalWord: _word(),
                  translatedWord: 'God',
                  isOT: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        [srsDaoProvider.overrideWithValue(dao)],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reveal Answer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Knew It'));
    await tester.pumpAndSettle();
    expect(dao.calls, 1);
    expect(find.text('Could not save this review. Try again.'), findsOneWidget);
    expect(find.text('Knew It'), findsOneWidget, reason: 'sheet must stay open');

    await tester.tap(find.text('Knew It'));
    await tester.pumpAndSettle();
    expect(dao.calls, 2);
    expect(find.text('Knew It'), findsNothing, reason: 'sheet closes on success');
  });

  testWidgets('double tapping Knew It records one review', (tester) async {
    final dao = _FlakySrsDao(delay: const Duration(milliseconds: 200));
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => SrsMicroQuizSheet.show(
                context,
                originalWord: _word(),
                translatedWord: 'God',
                isOT: true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
        [srsDaoProvider.overrideWithValue(dao)],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reveal Answer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Knew It'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Knew It'), warnIfMissed: false);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(dao.calls, 1);
  });

  for (final entry in {
    'phone': const Size(390, 844),
    'tablet': const Size(834, 1112),
  }.entries) {
    testWidgets('bookmark delete failure keeps the dialog at ${entry.key}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(entry.value);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dao = _FlakyUserDao([
        Bookmark(verseId: 'GEN.1.1', createdAt: DateTime(2026, 12, 1)),
      ]);
      await tester.pumpWidget(
        _app(
          const BookmarksScreen(),
          [userDataDaoProvider.overrideWithValue(dao)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Dismissible), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(find.text('Remove this bookmark?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Remove bookmark'));
      await tester.pumpAndSettle();
      expect(find.text('Could not remove this bookmark. Try again.'),
          findsOneWidget);
      expect(find.text('Remove this bookmark?'), findsOneWidget);
      expect(dao.removeCalls, 1);
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Remove bookmark'));
      await tester.pumpAndSettle();
      expect(dao.removeCalls, 2);
      expect(find.text('Remove this bookmark?'), findsNothing);
      expect(find.text('No bookmarks yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
