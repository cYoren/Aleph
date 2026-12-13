/// Continuous recitation of a chapter in its original language.
///
/// The reader hands this notifier a chapter's verses; it speaks them in order,
/// publishing which verse is currently sounding so the reader can highlight
/// and scroll to it. Playback is driven by awaiting each utterance rather than
/// by timers, so the highlight cannot drift out of step with the voice.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../data/models/verse.dart';
import 'recitation_service.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'recitation_text.dart';

/// How fast the voice reads, as a multiplier where 1.0 is an ordinary pace.
///
/// The slow end matters more than the fast end here: a learner following an
/// unfamiliar script needs the voice well under conversational speed to keep
/// their eye on the word being spoken.
const List<double> kRecitationRates = [0.3, 0.4, 0.5, 0.6, 0.8, 1.0, 1.25];

/// Deliberately slower than speech: this is a text most users are still
/// learning to read.
const double kDefaultRecitationRate = 0.8;

/// What the player is doing.
enum RecitationStatus { idle, preparing, playing, finished, failed }

class RecitationState {
  final RecitationStatus status;

  /// Chapter being recited, if any.
  final String? bookId;
  final int? chapter;

  /// Verse currently being spoken, for highlighting in the reader.
  final int? currentVerseNumber;

  /// Which voice the current run uses, so a rate change reconfigures the right
  /// one.
  final bool isHebrew;

  final double rate;

  /// Set when playback could not start, e.g. no voice installed.
  final VoiceAvailability? failure;

  const RecitationState({
    this.status = RecitationStatus.idle,
    this.bookId,
    this.chapter,
    this.currentVerseNumber,
    this.isHebrew = true,
    this.rate = kDefaultRecitationRate,
    this.failure,
  });

  bool get isActive =>
      status == RecitationStatus.playing ||
      status == RecitationStatus.preparing;

  /// True when [verseNumber] of [book]/[chapterNumber] is sounding right now.
  bool isSpeaking(String book, int chapterNumber, int verseNumber) =>
      status == RecitationStatus.playing &&
      bookId == book &&
      chapter == chapterNumber &&
      currentVerseNumber == verseNumber;

  RecitationState copyWith({
    RecitationStatus? status,
    String? bookId,
    int? chapter,
    int? currentVerseNumber,
    bool? isHebrew,
    double? rate,
    VoiceAvailability? failure,
    bool clearVerse = false,
    bool clearFailure = false,
  }) {
    return RecitationState(
      status: status ?? this.status,
      bookId: bookId ?? this.bookId,
      chapter: chapter ?? this.chapter,
      currentVerseNumber: clearVerse
          ? null
          : (currentVerseNumber ?? this.currentVerseNumber),
      isHebrew: isHebrew ?? this.isHebrew,
      rate: rate ?? this.rate,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }
}

class RecitationNotifier extends StateNotifier<RecitationState> {
  RecitationNotifier(this._service) : super(const RecitationState());

  SharedPreferences? _preferences;
  bool _rateSelected = false;

  Future<void>? _restoring;
  Future<void> restorePreferences() => _restoring ??= _restore();

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _preferences = prefs;
    await _service.restoreVoices(prefs, [
      kGreekVoiceLanguage,
      kHebrewVoiceLanguage,
    ]);
    if (!mounted) return;
    if (_rateSelected) {
      await prefs.setDouble('recitationRate', state.rate);
      return;
    }
    final saved = prefs.getDouble('recitationRate');
    if (saved != null && kRecitationRates.contains(saved)) {
      state = state.copyWith(rate: saved);
    }
  }

  final RecitationService _service;

  Future<bool> _configure(
    String language,
    int generation, {
    bool word = false,
  }) async {
    try {
      await _service.configure(
        languageCode: language,
        rate: state.rate,
        preferDevice: word,
      );
      return mounted && generation == _generation;
    } catch (_) {
      if (mounted && generation == _generation) {
        state = state.copyWith(
          status: word ? RecitationStatus.idle : RecitationStatus.failed,
          failure: VoiceAvailability.unsupported,
        );
      }
      return false;
    }
  }

  /// Bumped on every stop or restart so an utterance finishing late cannot
  /// advance a run that has already been cancelled.
  int _generation = 0;
  Object? _sampleOwner;

  /// Play one sample through the real word or chapter route without starting
  /// a chapter, changing the reading position or publishing verse highlights.
  Future<VoiceAvailability?> preview(
    Object owner, {
    required bool isHebrew,
    required bool verse,
  }) async {
    final stopping = stop();
    final generation = _generation;
    _sampleOwner = owner;
    bool current() => mounted && _generation == generation;
    try {
      await stopping;
      await _restoring;
      if (!current()) return null;
      final language = voiceLanguageFor(isHebrew: isHebrew);
      final availability = verse
          ? await _service.availabilityFor(language)
          : await _service.hasDeviceVoice(language)
          ? VoiceAvailability.ready
          : VoiceAvailability.voiceMissing;
      if (!current()) return null;
      if (availability != VoiceAvailability.ready) return availability;
      await _service.configure(
        languageCode: language,
        rate: state.rate,
        preferDevice: !verse,
      );
      if (!current()) return null;
      final text = verse
          ? sampleVerse(isHebrew: isHebrew)
          : sampleWord(isHebrew: isHebrew);
      final ok = await _service.speak(
        prepareForSpeech(text, isHebrew: isHebrew),
      );
      return !current() || ok ? null : VoiceAvailability.unsupported;
    } catch (_) {
      return current() ? VoiceAvailability.unsupported : null;
    } finally {
      if (current()) _sampleOwner = null;
    }
  }

  Future<void> stopPreview(Object owner) async {
    if (mounted && identical(_sampleOwner, owner)) await stop();
  }

  /// Reads [verses] aloud in order, from [startVerse] onwards.
  Future<void> startChapter({
    required String bookId,
    required int chapter,
    required List<Verse> verses,
    required bool isHebrew,
    int? startVerse,
  }) async {
    final stopping = stop();
    final generation = _generation;
    await stopping;
    await _restoring;
    if (!mounted || generation != _generation || verses.isEmpty) return;
    state = state.copyWith(
      status: RecitationStatus.preparing,
      bookId: bookId,
      chapter: chapter,
      isHebrew: isHebrew,
      clearVerse: true,
      clearFailure: true,
    );

    final language = voiceLanguageFor(isHebrew: isHebrew);
    final availability = await _service.availabilityFor(language);
    if (!mounted || generation != _generation) return;
    if (availability != VoiceAvailability.ready) {
      if (generation != _generation) return;
      state = state.copyWith(
        status: RecitationStatus.failed,
        failure: availability,
      );
      return;
    }

    if (!await _configure(language, generation)) return;

    final startIndex = startVerse == null
        ? 0
        : verses
              .indexWhere((v) => v.verseNumber == startVerse)
              .clamp(0, verses.length - 1);

    state = state.copyWith(status: RecitationStatus.playing);

    for (int i = startIndex; i < verses.length; i++) {
      if (generation != _generation) return;

      final verse = verses[i];
      state = state.copyWith(currentVerseNumber: verse.verseNumber);

      final spoken = prepareForSpeech(verse.textContent, isHebrew: isHebrew);
      final ok = await _service.speak(spoken);

      if (generation != _generation) return;
      if (!ok) {
        state = state.copyWith(status: RecitationStatus.failed);
        return;
      }
    }

    if (generation != _generation) return;
    state = state.copyWith(status: RecitationStatus.finished, clearVerse: true);
  }

  /// Speaks a single word, for the definition sheet and vocabulary drills.
  Future<bool> speakWord(String text, {required bool isHebrew}) async {
    final stopping = stop();
    final generation = _generation;
    await stopping;
    await _restoring;
    if (!mounted || generation != _generation) return false;
    state = state.copyWith(clearFailure: true);
    final language = voiceLanguageFor(isHebrew: isHebrew);
    // Avoid loading the chapter model just to pronounce a single word.
    // The device voice speaks one word correctly; the bundled Greek model is
    // only usable at verse length (see [RecitationService.hasDeviceVoice]).
    // When the device has no voice for the language, one word through the
    // bundled model is seconds of nonsense, so say the voice is missing
    // instead of playing it.
    if (!await _service.hasDeviceVoice(language)) {
      if (!mounted || generation != _generation) return false;
      state = state.copyWith(failure: VoiceAvailability.voiceMissing);
      return false;
    }
    if (!mounted || generation != _generation) return false;
    if (!await _configure(language, generation, word: true)) return false;
    final ok = await _service.speak(prepareForSpeech(text, isHebrew: isHebrew));
    // A newer preview or a stop superseded this word; neither is an error.
    if (mounted && generation == _generation && !ok) {
      state = state.copyWith(failure: VoiceAvailability.unsupported);
    }
    return ok;
  }

  Future<void> stop() async {
    _sampleOwner = null;
    final generation = ++_generation;
    await _service.stop();
    if (!mounted || generation != _generation) return;
    state = state.copyWith(status: RecitationStatus.idle, clearVerse: true);
  }

  /// Changes the reading pace. Takes effect on the next verse.
  Future<void> setRate(double rate) async {
    if (!kRecitationRates.contains(rate)) return;
    _rateSelected = true;
    state = state.copyWith(rate: rate);
    final save = _preferences?.setDouble('recitationRate', rate);
    if (state.isActive) {
      await _configure(voiceLanguageFor(isHebrew: state.isHebrew), _generation);
    }
    await save;
  }

  @override
  void dispose() {
    _generation++;
    _service.dispose();
    super.dispose();
  }
}

final recitationServiceProvider = Provider<RecitationService>((ref) {
  final service = RecitationService();
  ref.onDispose(service.dispose);
  return service;
});

final recitationProvider =
    StateNotifierProvider<RecitationNotifier, RecitationState>((ref) {
      return RecitationNotifier(ref.watch(recitationServiceProvider))
        ..restorePreferences();
    });
