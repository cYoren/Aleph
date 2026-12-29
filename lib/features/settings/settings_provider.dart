import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/settings_prefs.dart';
import '../../data/database/reader_progress.dart';
import '../../shared/utils/hebrew_display.dart';
import '../../shared/utils/reading_tradition.dart';

// Language to default translation mapping, unless the reader chose an edition.
const Map<String, String> languageToTranslation = {
  'en': 'KJV',
  'pt': 'ALMEIDA',
  'de': 'LUTHER1912',
  'fr': 'OSTERVALD',
  'es': 'VALERA1909',
  'ru': 'SYNODAL',
  'zh': 'CUVS',
  'ko': 'KOREAN',
};

const Set<String> _supportedTranslationIds = {
  'KJV',
  'ALMEIDA',
  'SYNODAL',
  'VALERA1909',
  'OSTERVALD',
  'LUTHER1912',
  'CUVS',
  'KOUGO',
  'KOREAN',
};
const Set<String> _supportedAppLanguages = {
  'en',
  'pt',
  'de',
  'fr',
  'es',
  'ru',
  'zh',
  'ko',
};

String normalizeAppLanguage(String? languageCode) {
  final normalized = (languageCode ?? '')
      .trim()
      .toLowerCase()
      .split(RegExp('[-_]'))
      .first;
  if (_supportedAppLanguages.contains(normalized)) {
    return normalized;
  }
  return 'en';
}

String normalizeTranslationCode(String? code, {String languageCode = 'en'}) {
  final normalized = (code ?? '').trim().toUpperCase();
  if (_supportedTranslationIds.contains(normalized)) {
    return normalized;
  }
  return languageToTranslation[normalizeAppLanguage(languageCode)] ?? 'KJV';
}

/// Uses the first supported device language on a new installation.
String appLanguageForDevice(Iterable<Locale> locales) {
  for (final locale in locales) {
    final language = locale.languageCode.toLowerCase();
    if (_supportedAppLanguages.contains(language)) return language;
  }
  return 'en';
}

String defaultTranslationForLanguage(String languageCode) {
  final normalizedLanguage = normalizeAppLanguage(languageCode);
  return normalizeTranslationCode(
    languageToTranslation[normalizedLanguage] ?? 'KJV',
  );
}

/// Clock seam for daily quotas and reset times, overridable in tests.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

const _readingPositionKey = 'readingPosition';

/// The saved reading position. The current format is one JSON value; older
/// installs stored the book, chapter and verse in separate keys. Reading the
/// legacy keys keeps the place a reader had in v1.0.9.
({String book, int chapter, int? verse}) readReadingPosition(
  SharedPreferences prefs,
) {
  final raw = prefs.getString(_readingPositionKey);
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map &&
          decoded['book'] is String &&
          decoded['chapter'] is int &&
          decoded['verse'] is int) {
        return (
          book: decoded['book'] as String,
          chapter: decoded['chapter'] as int,
          verse: decoded['verse'] as int,
        );
      }
    } catch (_) {}
  }
  final book = prefs.getString('lastReadBook') ?? 'GEN';
  final chapter = prefs.getInt('lastReadChapter') ?? 1;
  return (
    book: book,
    chapter: chapter,
    verse: prefs.getInt('verse:$book:$chapter'),
  );
}

/// The yyyy-mm-dd key used for the daily AI allowance.
String aiUsageDayKey(DateTime now) {
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}

/// The next local midnight, when the daily AI allowance resets.
DateTime nextAiReset(DateTime now) =>
    DateTime(now.year, now.month, now.day + 1);

enum AiQuotaStatus { reserved, limitReached, failed }

class AiQuotaReservation {
  const AiQuotaReservation(this.status, this.day);
  final AiQuotaStatus status;
  final String day;
}

// State model
class SettingsState {
  final ThemeMode themeMode;
  final double fontSize;
  final String translation;
  final String lastReadBook;
  final int lastReadChapter;
  final int lastReadVerse;

  /// Latin transliteration above each word. **On by default**: a reader who
  /// cannot yet sound out the alphabet has no way in without it, and someone
  /// fluent enough to be annoyed by it can find the toggle in the reader.
  final bool showPronunciation;
  final String appLanguage;
  final bool hasCompletedOnboarding;
  final bool learningModeEnabled;
  final bool readerModeEnabled;
  final HebrewTextDisplay hebrewTextDisplay;

  /// Space the Hebrew text at the Masoretic disjunctive accents, so a verse
  /// reads as phrases rather than a flat row of words.
  final bool showSenseUnits;

  /// Which scriptures the reader came for, and how they are arranged and
  /// named. Chosen once in onboarding, changeable in Settings.
  final ReadingTradition tradition;

  /// Draw curved connectors between every other occurrence of the word you
  /// tapped. **Off by default**: the lines cross the text you are trying to
  /// read, which is the opposite of a calm page. The same information is in
  /// the definition sheet's usage graph and the concordance.
  final bool showWordConnections;

  /// Whether the reader has dismissed the one-time hint about tap /
  /// long-press / recite. Onboarding teaches the same affordances, but a
  /// user who taps Skip there should still learn them somewhere.
  final bool hasSeenReadingHint;

  /// AI passage explanation. Offered during onboarding and **on by default**
  /// once accepted there. This is the only feature in the app that sends
  /// anything over the network — the passage text leaves the device when it is
  /// on — so onboarding states that plainly and the switch stays reachable in
  /// Settings.
  final bool aiExplainEnabled;

  /// True once the reader has bought the unlimited, better-model tier.
  ///
  /// Currently a local flag: there is no purchase flow yet, so nothing sets it
  /// outside of Settings. Wiring it to a real StoreKit / Play Billing
  /// entitlement is the remaining work before charging anyone.
  final bool aiProUnlocked;

  /// Free-tier usage, reset each day.
  final int aiExplainUsedToday;

  /// Whether crash reports (Sentry) may be initialised on the next launch.
  ///
  /// Defaults to true so existing installs keep today's behaviour until they
  /// switch it off. A failed settings load forces this false.
  final bool crashReportingEnabled;

  /// True when stored preferences could not be read. Startup shows a retry
  /// state instead of replaying onboarding or treating defaults as consent.
  final bool loadFailed;

  /// Day the counter above belongs to, as yyyy-mm-dd.
  final String aiExplainUsageDay;

  final bool hasManuallySelectedTranslation;
  final bool isLoaded;

  const SettingsState({
    this.themeMode = ThemeMode.system,
    this.fontSize = 18.0,
    this.translation = 'KJV',
    this.lastReadBook = 'GEN',
    this.lastReadChapter = 1,
    this.lastReadVerse = 1,
    this.showPronunciation = true,
    this.appLanguage = 'en',
    this.hasCompletedOnboarding = false,
    this.learningModeEnabled = false,
    this.readerModeEnabled = false,
    this.hebrewTextDisplay = HebrewTextDisplay.full,
    this.showSenseUnits = true,
    this.tradition = ReadingTradition.christian,
    this.showWordConnections = false,
    this.hasSeenReadingHint = false,
    this.aiExplainEnabled = false,
    this.aiProUnlocked = false,
    this.aiExplainUsedToday = 0,
    this.aiExplainUsageDay = '',
    this.crashReportingEnabled = true,
    this.loadFailed = false,
    this.hasManuallySelectedTranslation = false,
    this.isLoaded = false,
  });

  SettingsState copyWith({
    ThemeMode? themeMode,
    double? fontSize,
    String? translation,
    String? lastReadBook,
    int? lastReadChapter,
    int? lastReadVerse,
    bool? showPronunciation,
    String? appLanguage,
    bool? hasCompletedOnboarding,
    bool? learningModeEnabled,
    bool? readerModeEnabled,
    HebrewTextDisplay? hebrewTextDisplay,
    bool? showSenseUnits,
    ReadingTradition? tradition,
    bool? showWordConnections,
    bool? hasSeenReadingHint,
    bool? aiExplainEnabled,
    bool? aiProUnlocked,
    int? aiExplainUsedToday,
    String? aiExplainUsageDay,
    bool? crashReportingEnabled,
    bool? loadFailed,
    bool? hasManuallySelectedTranslation,
    bool? isLoaded,
  }) {
    return SettingsState(
      themeMode: themeMode ?? this.themeMode,
      fontSize: fontSize ?? this.fontSize,
      translation: translation ?? this.translation,
      lastReadBook: lastReadBook ?? this.lastReadBook,
      lastReadChapter: lastReadChapter ?? this.lastReadChapter,
      lastReadVerse: lastReadVerse ?? this.lastReadVerse,
      showPronunciation: showPronunciation ?? this.showPronunciation,
      appLanguage: appLanguage ?? this.appLanguage,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      learningModeEnabled: learningModeEnabled ?? this.learningModeEnabled,
      readerModeEnabled: readerModeEnabled ?? this.readerModeEnabled,
      hebrewTextDisplay: hebrewTextDisplay ?? this.hebrewTextDisplay,
      showSenseUnits: showSenseUnits ?? this.showSenseUnits,
      tradition: tradition ?? this.tradition,
      showWordConnections: showWordConnections ?? this.showWordConnections,
      hasSeenReadingHint: hasSeenReadingHint ?? this.hasSeenReadingHint,
      aiExplainEnabled: aiExplainEnabled ?? this.aiExplainEnabled,
      aiProUnlocked: aiProUnlocked ?? this.aiProUnlocked,
      aiExplainUsedToday: aiExplainUsedToday ?? this.aiExplainUsedToday,
      aiExplainUsageDay: aiExplainUsageDay ?? this.aiExplainUsageDay,
      crashReportingEnabled:
          crashReportingEnabled ?? this.crashReportingEnabled,
      loadFailed: loadFailed ?? this.loadFailed,
      hasManuallySelectedTranslation:
          hasManuallySelectedTranslation ?? this.hasManuallySelectedTranslation,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

Future<({String book, int chapter, int? verse})> _loadStoredReadingPosition(
  SharedPreferences prefs,
) async {
  final stored = parseReadingPositionRecord(
    await ReaderProgressStore.instance.read(kProgressReadingPosition),
  );
  if (stored != null) {
    return (book: stored.book, chapter: stored.chapter, verse: stored.verse);
  }
  return readReadingPosition(prefs);
}

// Provider
class SettingsNotifier extends StateNotifier<SettingsState> {
  SettingsNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(const SettingsState()) {
    _loadSettings();
  }

  final DateTime Function() _clock;
  Future<void> _quotaWrites = Future<void>.value();
  int _positionVersion = 0;

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!settingsPreferencesReadable(prefs)) {
        throw StateError('settings preferences could not be read');
      }
      final themeIndex = prefs.getInt('themeMode') ?? 0;
      final fontSize = prefs.getDouble('fontSize') ?? 18.0;
      final storedTranslation = prefs.getString('translation');
      final position = await _loadStoredReadingPosition(prefs);
      final lastReadBook = position.book;
      final lastReadChapter = position.chapter;
      final showPronunciation = prefs.getBool('showPronunciation') ?? true;
      final storedAppLanguage = prefs.getString('appLanguage');
      final appLanguage = storedAppLanguage == null
          ? appLanguageForDevice(
              WidgetsBinding.instance.platformDispatcher.locales,
            )
          : normalizeAppLanguage(storedAppLanguage);
      final hasCompletedOnboarding =
          prefs.getBool('hasCompletedOnboarding') ?? false;
      final learningModeEnabled = prefs.getBool('learningModeEnabled') ?? false;
      final readerModeEnabled = prefs.getBool('readerModeEnabled') ?? false;
      final hebrewTextDisplay = HebrewTextDisplay.fromName(
        prefs.getString('hebrewTextDisplay'),
      );
      final showSenseUnits = prefs.getBool('showSenseUnits') ?? true;
      final tradition = ReadingTradition.fromName(prefs.getString('tradition'));
      final showWordConnections = prefs.getBool('showWordConnections') ?? false;
      final hasSeenReadingHint = prefs.getBool('hasSeenReadingHint') ?? false;
      final aiExplainEnabled = prefs.getBool('aiExplainEnabled') ?? false;
      final aiProUnlocked = prefs.getBool('aiProUnlocked') ?? false;
      var aiExplainUsedToday = prefs.getInt('aiExplainUsedToday') ?? 0;
      var aiExplainUsageDay = prefs.getString('aiExplainUsageDay') ?? '';
      final quotaRaw = prefs.getString('aiExplainQuota');
      if (quotaRaw != null && quotaRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(quotaRaw);
          if (decoded is Map &&
              decoded['day'] is String &&
              decoded['used'] is int) {
            aiExplainUsageDay = decoded['day'] as String;
            aiExplainUsedToday = decoded['used'] as int;
          }
        } catch (_) {}
      }
      final crashReportingEnabled =
          prefs.getBool('crashReportingEnabled') ?? true;
      final hasManuallySelectedTranslation =
          prefs.getBool('hasManuallySelectedTranslation') ?? false;

      ThemeMode mode = ThemeMode.system;
      if (themeIndex == 1) mode = ThemeMode.light;
      if (themeIndex == 2) mode = ThemeMode.dark;

      // Anyone who never picked a translation by hand reads the Bible of their
      // own language. Earlier builds only applied this during onboarding, so
      // installs that predate it — or that changed language in Settings — were
      // left reading the KJV in a Portuguese interface.
      final translation = hasManuallySelectedTranslation
          ? normalizeTranslationCode(
              storedTranslation,
              languageCode: appLanguage,
            )
          : defaultTranslationForLanguage(appLanguage);

      if (storedTranslation != translation) {
        await prefs.setString('translation', translation);
      }
      if (storedAppLanguage != appLanguage) {
        await prefs.setString('appLanguage', appLanguage);
      }

      state = SettingsState(
        themeMode: mode,
        fontSize: fontSize,
        translation: translation,
        lastReadBook: lastReadBook,
        lastReadChapter: lastReadChapter,
        lastReadVerse: position.verse ?? 1,
        showPronunciation: showPronunciation,
        appLanguage: appLanguage,
        hasCompletedOnboarding: hasCompletedOnboarding,
        learningModeEnabled: learningModeEnabled,
        readerModeEnabled: readerModeEnabled,
        hebrewTextDisplay: hebrewTextDisplay,
        showSenseUnits: showSenseUnits,
        tradition: tradition,
        showWordConnections: showWordConnections,
        hasSeenReadingHint: hasSeenReadingHint,
        aiExplainEnabled: aiExplainEnabled,
        aiProUnlocked: aiProUnlocked,
        aiExplainUsedToday: aiExplainUsedToday,
        aiExplainUsageDay: aiExplainUsageDay,
        crashReportingEnabled: crashReportingEnabled,
        hasManuallySelectedTranslation: hasManuallySelectedTranslation,
        isLoaded: true,
      );
    } catch (_) {
      // A failed load must never look like consent or replay onboarding.
      state = const SettingsState(
        isLoaded: true,
        loadFailed: true,
        crashReportingEnabled: false,
      );
    }
  }

  /// Retries loading settings after a failed read.
  Future<void> reload() async {
    state = const SettingsState();
    await _loadSettings();
  }

  Future<SharedPreferences?> _prefsForSave() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// Persists a bool first and only then updates the in-memory state. Returns
  /// false when the write failed, reverting the optimistic plugin cache.
  Future<bool> _saveBool(String key, bool value) async {
    final prefs = await _prefsForSave();
    if (prefs == null) return false;
    try {
      final saved = await prefs.setBool(key, value);
      if (!saved) {
        try {
          await prefs.reload();
        } catch (_) {}
        return false;
      }
      return true;
    } catch (_) {
      try {
        await prefs.reload();
      } catch (_) {}
      return false;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    int index = 0;
    if (mode == ThemeMode.light) index = 1;
    if (mode == ThemeMode.dark) index = 2;
    await prefs.setInt('themeMode', index);
  }

  Future<void> setFontSize(double size) async {
    state = state.copyWith(fontSize: size);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('fontSize', size);
  }

  Future<void> setTranslation(String code) async {
    final normalized = normalizeTranslationCode(code);
    state = state.copyWith(
      translation: normalized,
      hasManuallySelectedTranslation: true,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('translation', normalized);
    await prefs.setBool('hasManuallySelectedTranslation', true);
  }

  Future<void> setTranslationFromSystem(String code) async {
    final normalized = normalizeTranslationCode(code);
    state = state.copyWith(translation: normalized);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('translation', normalized);
  }

  Future<bool> setLastRead(String bookId, int chapter, {int? verse}) async {
    if (state.lastReadBook == bookId && state.lastReadChapter == chapter) {
      if (verse != null) return rememberVerse(bookId, chapter, verse);
      return true;
    }
    final nextVerse = verse ?? 1;
    final previous = state;
    final version = ++_positionVersion;
    state = state.copyWith(
      lastReadBook: bookId,
      lastReadChapter: chapter,
      lastReadVerse: nextVerse,
    );
    if (!await _writeReadingPosition(bookId, chapter, nextVerse)) {
      if (version == _positionVersion) state = previous;
      return false;
    }
    return true;
  }

  Future<bool> rememberVerse(String bookId, int chapter, int verse) async {
    if (bookId != state.lastReadBook ||
        chapter != state.lastReadChapter ||
        verse == state.lastReadVerse ||
        verse < 1) {
      return true;
    }
    final previous = state;
    final version = ++_positionVersion;
    state = state.copyWith(lastReadVerse: verse);
    if (!await _writeReadingPosition(bookId, chapter, verse)) {
      // Only roll back if no newer position write has started; an older
      // failure must not overwrite a newer successful verse.
      if (version == _positionVersion) state = previous;
      return false;
    }
    return true;
  }

  /// One preference write, so a new book can never be paired with an old
  /// chapter or verse after a crash between writes. Returns false when the
  /// write did not confirm, so the caller can revert its optimistic state.
  Future<bool> _writeReadingPosition(
    String bookId,
    int chapter,
    int verse,
  ) async {
    try {
      return await ReaderProgressStore.instance.write(
        kProgressReadingPosition,
        encodeReadingPositionRecord(bookId, chapter, verse),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> setShowPronunciation(bool show) async {
    state = state.copyWith(showPronunciation: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showPronunciation', show);
  }

  Future<void> setAppLanguageOnly(String language) async {
    final normalizedLanguage = normalizeAppLanguage(language);
    state = state.copyWith(appLanguage: normalizedLanguage);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appLanguage', normalizedLanguage);
  }

  Future<void> ensureEnabledTranslationSelection(Set<String> enabledIds) async {
    if (enabledIds.isEmpty) {
      return;
    }
    final normalizedEnabled = enabledIds
        .map((id) => normalizeTranslationCode(id))
        .toSet();
    final currentTranslation = normalizeTranslationCode(state.translation);
    if (normalizedEnabled.contains(currentTranslation)) {
      return;
    }

    final languageDefault = defaultTranslationForLanguage(state.appLanguage);
    final fallbackTranslation = normalizedEnabled.contains(languageDefault)
        ? languageDefault
        : (normalizedEnabled.contains('KJV') ? 'KJV' : normalizedEnabled.first);

    if (fallbackTranslation == currentTranslation) {
      return;
    }

    state = state.copyWith(translation: fallbackTranslation);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('translation', fallbackTranslation);
  }

  /// Points the reader at the Bible of [language], unless they have chosen a
  /// translation by hand — in which case that choice wins and only the
  /// interface language moves.
  ///
  /// Called from onboarding *and* from Settings: picking Português there and
  /// still getting the King James was the single loudest complaint about the
  /// language switch.
  Future<void> applyLanguageDefaultTranslation(String language) async {
    final normalizedLanguage = normalizeAppLanguage(language);
    if (state.hasManuallySelectedTranslation) {
      await setAppLanguageOnly(normalizedLanguage);
      return;
    }

    final translation = defaultTranslationForLanguage(normalizedLanguage);
    state = state.copyWith(
      appLanguage: normalizedLanguage,
      translation: translation,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appLanguage', normalizedLanguage);
    await prefs.setString('translation', translation);
  }

  /// Switches the interface language and, with it, the Bible the reader sees.
  Future<void> setAppLanguage(String language) async {
    await setAppLanguageOnly(language);
    await applyLanguageDefaultTranslation(language);
  }

  Future<void> completeOnboarding() async {
    state = state.copyWith(hasCompletedOnboarding: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasCompletedOnboarding', true);
  }

  Future<void> setLearningMode(bool enabled) async {
    state = state.copyWith(learningModeEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('learningModeEnabled', enabled);
  }

  Future<void> setReaderMode(bool enabled) async {
    state = state.copyWith(readerModeEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('readerModeEnabled', enabled);
  }

  Future<void> setHebrewTextDisplay(HebrewTextDisplay mode) async {
    state = state.copyWith(hebrewTextDisplay: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('hebrewTextDisplay', mode.name);
  }

  Future<void> setShowSenseUnits(bool enabled) async {
    state = state.copyWith(showSenseUnits: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showSenseUnits', enabled);
  }

  Future<void> setTradition(ReadingTradition tradition) async {
    state = state.copyWith(tradition: tradition);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tradition', tradition.name);
  }

  Future<void> setShowWordConnections(bool enabled) async {
    state = state.copyWith(showWordConnections: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showWordConnections', enabled);
  }

  Future<bool> setAiExplainEnabled(bool enabled) async {
    if (!await _saveBool('aiExplainEnabled', enabled)) return false;
    state = state.copyWith(aiExplainEnabled: enabled);
    return true;
  }

  /// Saves the crash reporting switch. Startup reads the same key before
  /// initialising Sentry.
  Future<bool> setCrashReportingEnabled(bool enabled) async {
    if (!await _saveBool('crashReportingEnabled', enabled)) return false;
    state = state.copyWith(crashReportingEnabled: enabled);
    return true;
  }

  Future<void> setAiProUnlocked(bool unlocked) async {
    state = state.copyWith(aiProUnlocked: unlocked);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('aiProUnlocked', unlocked);
  }

  /// Claims one free explanation before the request is sent.
  ///
  /// The in-memory check and increment happen without an await between them,
  /// so two taps cannot both slip past the limit. The write is persisted
  /// before this returns reserved; a failed write rolls the claim back.
  Future<AiQuotaReservation> reserveAiExplainUse({required int limit}) async {
    final today = aiUsageDayKey(_clock());
    if (state.loadFailed) {
      return AiQuotaReservation(AiQuotaStatus.failed, today);
    }
    final usedToday = state.aiExplainUsageDay == today
        ? state.aiExplainUsedToday
        : 0;
    if (usedToday >= limit) {
      return AiQuotaReservation(AiQuotaStatus.limitReached, today);
    }
    final used = usedToday + 1;
    state = state.copyWith(aiExplainUsedToday: used, aiExplainUsageDay: today);
    final saved = await _persistQuota(used, today);
    if (!saved) {
      await _decrementInMemory(today);
      return AiQuotaReservation(AiQuotaStatus.failed, today);
    }
    return AiQuotaReservation(AiQuotaStatus.reserved, today);
  }

  /// Returns a reservation after a definite failure (the request did not
  /// reach the model). Only the reservation's own day is decremented.
  Future<void> releaseAiExplainReservation(String day) async {
    if (state.aiExplainUsageDay != day) return;
    final used = state.aiExplainUsedToday;
    if (used <= 0) return;
    final next = used - 1;
    state = state.copyWith(aiExplainUsedToday: next, aiExplainUsageDay: day);
    await _persistQuota(next, day);
  }

  Future<void> _decrementInMemory(String day) async {
    if (state.aiExplainUsageDay != day) return;
    final used = state.aiExplainUsedToday;
    if (used <= 0) return;
    final next = used - 1;
    state = state.copyWith(aiExplainUsedToday: next, aiExplainUsageDay: day);
    await _persistQuota(next, day);
  }

  Future<bool> _persistQuota(int used, String day) {
    final completer = Completer<bool>();
    _quotaWrites = _quotaWrites.then((_) async {
      var ok = false;
      try {
        final prefs = await _prefsForSave();
        if (prefs != null) {
          // One value, so day and count cannot disagree after a failed write.
          ok = await prefs.setString(
            'aiExplainQuota',
            jsonEncode({'day': day, 'used': used}),
          );
          if (!ok) {
            try {
              await prefs.reload();
            } catch (_) {}
          }
        }
      } catch (_) {
        ok = false;
      }
      if (!completer.isCompleted) completer.complete(ok);
    });
    return completer.future;
  }

  Future<void> dismissReadingHint() async {
    state = state.copyWith(hasSeenReadingHint: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSeenReadingHint', true);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, SettingsState>(
  (ref) {
    return SettingsNotifier(clock: ref.watch(clockProvider));
  },
);
