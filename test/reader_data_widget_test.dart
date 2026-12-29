/// Settings export and delete rows: honest failure, retry, fresh-install flow.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/core/reader_data.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/models/book.dart';
import 'package:original_bible/data/models/lexicon_entry.dart';
import 'package:original_bible/data/models/translation.dart';
import 'package:original_bible/data/models/verse.dart';
import 'package:original_bible/data/models/word.dart';
import 'package:original_bible/features/settings/settings_screen.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/providers/book_names_provider.dart';
import 'package:original_bible/providers/database_provider.dart';
import 'package:original_bible/providers/translations_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _FakeReaderDataService extends ReaderDataService {
  int deleteCalls = 0;
  int exportCalls = 0;
  bool failFirstDelete = true;

  @override
  Future<File> export({Directory? directory, DateTime? now}) async {
    exportCalls++;
    return File('${directory?.path ?? Directory.systemTemp.path}/export.json');
  }

  @override
  Future<void> share(File file, {Rect? sharePositionOrigin}) async {
    expect(sharePositionOrigin, isNotNull);
  }

  @override
  Future<ReaderDataDeletion> deleteAll() async {
    deleteCalls++;
    if (failFirstDelete && deleteCalls == 1) {
      return const ReaderDataDeletion(failedParts: ['database']);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    return const ReaderDataDeletion(failedParts: []);
  }
}

Widget _app(ReaderDataService service) {
  final router = GoRouter(
    initialLocation: '/settings',
    routes: [
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/language',
        builder: (context, state) => const Scaffold(body: Text('language')),
      ),
    ],
  );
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
      bookNamesProvider.overrideWithValue(BookNames.empty),
      readerDataServiceProvider.overrideWithValue(service),
    ],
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
      'hasCompletedOnboarding': true,
    });
  });

  for (final entry in {
    'phone': const Size(390, 844),
    'tablet': const Size(834, 1112),
    'desktop': const Size(1280, 800),
  }.entries) {
    testWidgets('data section fits and delete confirms at ${entry.key}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(entry.value);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = _FakeReaderDataService();
      await tester.pumpWidget(_app(service));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Delete all reader data'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Export reader data'), findsOneWidget);
      expect(find.text('Delete all reader data'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Delete all reader data'));
      await tester.pumpAndSettle();
      expect(find.text('Delete all reader data?'), findsOneWidget);
      expect(
        find.textContaining('spaced repetition progress'),
        findsOneWidget,
      );
      expect(find.textContaining('consent choices'), findsOneWidget);
      expect(find.textContaining('analytics identity'), findsOneWidget);
      expect(find.textContaining('AI usage counters'), findsOneWidget);

      // First delete fails: dialog stays open with the error.
      await tester.tap(find.text('Delete everything'));
      await tester.pumpAndSettle();
      expect(service.deleteCalls, 1);
      expect(
        find.text('Could not delete all reader data. Try again.'),
        findsOneWidget,
      );
      expect(
        find.text('Still to remove: progress and bookmarks'),
        findsOneWidget,
      );
      expect(find.text('Delete all reader data?'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Retry succeeds and lands on language selection, like a new install.
      await tester.tap(find.text('Delete everything'));
      await tester.pumpAndSettle();
      expect(service.deleteCalls, 2);
      expect(find.text('language'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('export tap calls the export and share path', (tester) async {
    final service = _FakeReaderDataService();
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Export reader data'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Export reader data'));
    await tester.pumpAndSettle();
    expect(service.exportCalls, 1);
  });
}
