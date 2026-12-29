/// The first ten minutes, measured.
///
/// A reader who has never seen a Hebrew letter needs a path in, and a path is
/// only real if it is short enough to finish. This keeps the clock: when the app
/// was first opened, when the letters step was passed, when the first verse was
/// read, and when the first five words were reviewed. `/start` shows the result
/// as a number rather than a claim.
library;

import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/usage_events.dart';
import '../../data/database/reader_progress.dart';

const _launchKey = 'firstRunLaunchAt';
const _lettersKey = 'firstRunLettersAt';
const _verseKey = 'firstRunVerseAt';
const _reviewKey = 'firstRunReviewAt';
const _greekKey = 'firstRunGreek';
const _skipKey = 'firstRunSkipped';

class FirstRunState {
  /// First launch on this device. The clock starts here, not after onboarding.
  final DateTime? launchedAt;
  final DateTime? lettersAt;
  final DateTime? verseAt;
  final DateTime? reviewAt;
  final bool greek;
  final bool skipped;

  /// False until the stored stamps have been read. The startup gate waits for
  /// this, otherwise a returning reader whose steps are long done is briefly
  /// routed into the on-ramp on every launch.
  final bool isLoaded;

  const FirstRunState({
    this.launchedAt,
    this.lettersAt,
    this.verseAt,
    this.reviewAt,
    this.greek = false,
    this.skipped = false,
    this.isLoaded = false,
  });

  bool get hasReadFirstVerse => verseAt != null;
  bool get hasReviewedFirstWords => reviewAt != null;

  /// The whole on-ramp is behind the reader: the card on the home screen goes
  /// away for good.
  bool get isComplete => hasReadFirstVerse && hasReviewedFirstWords;
  bool get showLesson => !isComplete && !skipped;

  /// Minutes from first launch to the first verse they could actually read.
  /// Null until that verse is behind them.
  int? get minutesToFirstVerse {
    final start = launchedAt;
    final end = verseAt;
    if (start == null || end == null) return null;
    final seconds = end.difference(start).inSeconds;
    if (seconds < 0) return null;
    return seconds < 60 ? 0 : (seconds / 60).round();
  }

  FirstRunState copyWith({
    DateTime? launchedAt,
    DateTime? lettersAt,
    DateTime? verseAt,
    DateTime? reviewAt,
    bool? greek,
    bool? skipped,
  }) {
    return FirstRunState(
      launchedAt: launchedAt ?? this.launchedAt,
      lettersAt: lettersAt ?? this.lettersAt,
      verseAt: verseAt ?? this.verseAt,
      reviewAt: reviewAt ?? this.reviewAt,
      greek: greek ?? this.greek,
      skipped: skipped ?? this.skipped,
      isLoaded: isLoaded,
    );
  }
}

final firstRunProvider = StateNotifierProvider<FirstRunNotifier, FirstRunState>(
  (ref) => FirstRunNotifier(),
);

class FirstRunNotifier extends StateNotifier<FirstRunState> {
  FirstRunNotifier() : super(const FirstRunState()) {
    _loaded = _load();
  }

  late final Future<void> _loaded;

  Future<String?> _stored(String key) async {
    final value = await ReaderProgressStore.instance.read(key);
    if (value != null) return value;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey(key)) return null;
      return prefs.get(key)?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<int?> _storedInt(String key) async {
    final value = await _stored(key);
    return value == null ? null : int.tryParse(value);
  }

  Future<bool?> _storedBool(String key) async {
    final value = await _stored(key);
    if (value == null) return null;
    return value == 'true';
  }

  Future<void> _load() async {
    final launched = await _storedInt(_launchKey);
    final letters = await _storedInt(_lettersKey);
    final verse = await _storedInt(_verseKey);
    final review = await _storedInt(_reviewKey);
    final greek = await _storedBool(_greekKey);
    final skipped = await _storedBool(_skipKey);
    if (!mounted) return;
    DateTime? date(int? ms) =>
        ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    state = FirstRunState(
      launchedAt: date(launched),
      lettersAt: date(letters),
      verseAt: date(verse),
      reviewAt: date(review),
      greek: greek ?? false,
      skipped: skipped ?? false,
      isLoaded: true,
    );
  }

  Future<void> chooseGreek(bool greek) async {
    await _loaded;
    final saved = await ReaderProgressStore.instance.write(
      _greekKey,
      '$greek',
    );
    if (saved && mounted) state = state.copyWith(greek: greek);
  }

  Future<void> skipLesson() async {
    await _loaded;
    final saved = await ReaderProgressStore.instance.write(_skipKey, 'true');
    if (saved && mounted) state = state.copyWith(skipped: true);
  }

  /// Stamps the first launch, once. Called from the startup gate so the clock
  /// covers onboarding too.
  Future<void> touchLaunch() async {
    await _loaded;
    if (await _storedInt(_launchKey) != null) return;
    final now = DateTime.now();
    final saved = await ReaderProgressStore.instance.write(
      _launchKey,
      '${now.millisecondsSinceEpoch}',
    );
    if (saved && mounted) state = state.copyWith(launchedAt: now);
  }

  Future<void> completeLetters() async {
    await _loaded;
    await _stamp(_lettersKey, state.lettersAt);
  }

  Future<void> completeVerse() async {
    await _loaded;
    final now = DateTime.now();
    if (await _storedInt(_verseKey) == null) {
      final saved = await ReaderProgressStore.instance.write(
        _verseKey,
        '${now.millisecondsSinceEpoch}',
      );
      if (!saved) return;
    }
    if (mounted) {
      state = state.copyWith(
        verseAt: state.verseAt ?? now,
        launchedAt: state.launchedAt ?? now,
      );
    }
    UsageEvents.record(UsageEvent.firstVerseRead);
  }

  Future<void> completeReview() async {
    await _loaded;
    final now = DateTime.now();
    if (await _storedInt(_reviewKey) == null) {
      final saved = await ReaderProgressStore.instance.write(
        _reviewKey,
        '${now.millisecondsSinceEpoch}',
      );
      if (!saved) return;
    }
    if (mounted) state = state.copyWith(reviewAt: state.reviewAt ?? now);
    UsageEvents.record(UsageEvent.firstReviewDone);
  }

  /// "Start again" on the closing card: the steps repeat, the first-launch
  /// stamp does not (the measurement stays true to the first time).
  ///
  /// Cleared steps are written as empty/false values, not deleted rows, so an
  /// old preference value cannot migrate them back on the next start.
  Future<void> restart() async {
    await _loaded;
    final results = await Future.wait([
      ReaderProgressStore.instance.write(_lettersKey, ''),
      ReaderProgressStore.instance.write(_verseKey, ''),
      ReaderProgressStore.instance.write(_reviewKey, ''),
      ReaderProgressStore.instance.write(_skipKey, 'false'),
    ]);
    if (results.any((saved) => !saved)) return;
    if (mounted) {
      state = FirstRunState(
        launchedAt: state.launchedAt,
        greek: state.greek,
        isLoaded: true,
      );
    }
  }

  Future<void> _stamp(String key, DateTime? existing) async {
    if (existing != null) return;
    final now = DateTime.now();
    final saved = await ReaderProgressStore.instance.write(
      key,
      '${now.millisecondsSinceEpoch}',
    );
    if (!saved || !mounted) return;
    if (key == _lettersKey) {
      state = state.copyWith(lettersAt: now);
    }
  }
}
