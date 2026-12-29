import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../data/models/verse.dart';
import '../../providers/database_provider.dart';
import '../../data/database/daos/bible_dao.dart';
import '../settings/settings_provider.dart';

const _unsetError = Object();

class ReadingState {
  final String bookId;
  final int chapter;
  final List<Verse> verses;
  final Map<String, String> translations; // verseId -> translated text
  final bool isLoading;
  final String? errorMessage;

  /// Increments when saving the reading position fails, so the screen can
  /// show a retry without replacing the loaded chapter with an error state.
  final int positionSaveFailures;

  const ReadingState({
    this.bookId = 'GEN',
    this.chapter = 1,
    this.verses = const [],
    this.translations = const {},
    this.isLoading = false,
    this.errorMessage,
    this.positionSaveFailures = 0,
  });

  ReadingState copyWith({
    String? bookId,
    int? chapter,
    List<Verse>? verses,
    Map<String, String>? translations,
    bool? isLoading,
    Object? errorMessage = _unsetError,
    int? positionSaveFailures,
  }) {
    return ReadingState(
      bookId: bookId ?? this.bookId,
      chapter: chapter ?? this.chapter,
      verses: verses ?? this.verses,
      translations: translations ?? this.translations,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: identical(errorMessage, _unsetError)
          ? this.errorMessage
          : errorMessage as String?,
      positionSaveFailures:
          positionSaveFailures ?? this.positionSaveFailures,
    );
  }

  /// Get translation for a specific verse
  String? getTranslation(String verseId) => translations[verseId];
}

class ReadingNotifier extends StateNotifier<ReadingState> {
  final BibleDAO _dao;
  final Ref _ref;
  int _loadRequestId = 0;
  String? _pendingPositionBook;
  int? _pendingPositionChapter;
  int? _pendingPositionVerse;

  ReadingNotifier(this._dao, this._ref) : super(const ReadingState()) {
    _loadLastRead();
  }

  Future<void> _loadLastRead() async {
    while (!_ref.read(settingsProvider).isLoaded) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
    }
    if (_loadRequestId != 0) return;
    final settings = _ref.read(settingsProvider);
    await loadChapter(settings.lastReadBook, settings.lastReadChapter);
  }

  Future<void> loadChapter(String bookId, int chapter, {int? verse}) async {
    final requestId = ++_loadRequestId;
    _pendingPositionBook = null;
    _pendingPositionChapter = null;
    _pendingPositionVerse = null;
    if (kDebugMode) {
      debugPrint('ReadingNotifier: loadChapter($bookId, $chapter)');
    }
    state = state.copyWith(
      isLoading: true,
      bookId: bookId,
      chapter: chapter,
      errorMessage: null,
    );

    try {
      // Fetch original verses
      final verses = await _dao.getVersesForChapter(bookId, chapter);

      // Fetch translations
      final settings = _ref.read(settingsProvider);
      final translations = await loadChapterTranslations(
        dao: _dao,
        bookId: bookId,
        chapter: chapter,
        translationId: settings.translation,
      );

      if (kDebugMode) {
        debugPrint(
          'ReadingNotifier: Loaded ${verses.length} verses, ${translations.length} translations',
        );
      }

      // The provider is rebuilt when the gloss language changes (it watches
      // bibleDaoProvider), so a load can outlive the notifier that began it.
      if (!mounted || requestId != _loadRequestId) {
        return;
      }

      state = state.copyWith(
        verses: verses,
        translations: translations,
        isLoading: false,
        errorMessage: null,
      );

      // Save reading progress. A failed position write must not hide the
      // chapter that already loaded; remember the destination for retry.
      final destination =
          verse != null && verses.any((v) => v.verseNumber == verse)
          ? verse
          : null;
      final saved = await _ref
          .read(settingsProvider.notifier)
          .setLastRead(bookId, chapter, verse: destination);
      if (mounted && requestId == _loadRequestId) {
        if (saved) {
          _pendingPositionBook = null;
          _pendingPositionChapter = null;
          _pendingPositionVerse = null;
        } else {
          _pendingPositionBook = bookId;
          _pendingPositionChapter = chapter;
          _pendingPositionVerse = destination;
          state = state.copyWith(
            positionSaveFailures: state.positionSaveFailures + 1,
          );
        }
      }
    } catch (e) {
      if (!mounted || requestId != _loadRequestId) {
        return;
      }
      if (kDebugMode) {
        debugPrint('ReadingNotifier ERROR: $e');
      }
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  /// Retries the last reading-position write that failed.
  Future<void> retrySavePosition() async {
    final book = _pendingPositionBook;
    final chapter = _pendingPositionChapter;
    if (book == null || chapter == null) return;
    // The reader may have moved on while the retry snackbar was visible; never
    // overwrite a newer loaded chapter with the old pending destination.
    if (state.bookId != book || state.chapter != chapter) {
      _pendingPositionBook = null;
      _pendingPositionChapter = null;
      _pendingPositionVerse = null;
      return;
    }
    final saved = await _ref
        .read(settingsProvider.notifier)
        .setLastRead(book, chapter, verse: _pendingPositionVerse);
    if (!mounted) return;
    if (saved) {
      _pendingPositionBook = null;
      _pendingPositionChapter = null;
      _pendingPositionVerse = null;
    } else {
      state = state.copyWith(
        positionSaveFailures: state.positionSaveFailures + 1,
      );
    }
  }

  /// Reload current chapter with new translation
  Future<void> reloadWithTranslation(String translationCode) async {
    await loadChapter(state.bookId, state.chapter);
  }
}

@visibleForTesting
Future<Map<String, String>> loadChapterTranslations({
  required BibleDAO dao,
  required String bookId,
  required int chapter,
  required String translationId,
}) async {
  // A missing chapter is a content gap, not a change of language preference.
  // The reader already has a localized "translation unavailable" message.
  // Showing English here used to persist KJV for every subsequent chapter.
  return dao.getTranslationVersesForChapter(
    bookId,
    chapter,
    translationId.trim().toUpperCase(),
  );
}

final readingProvider = StateNotifierProvider<ReadingNotifier, ReadingState>((
  ref,
) {
  final dao = ref.watch(bibleDaoProvider);
  return ReadingNotifier(dao, ref);
});
