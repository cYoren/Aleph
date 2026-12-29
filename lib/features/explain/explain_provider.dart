/// State for the opt-in AI passage explanation.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../settings/settings_provider.dart';
import 'explain_health.dart';
import 'explain_model.dart';
import 'explain_service.dart';

/// Answer in the reader's own interface language, so a Portuguese reader gets
/// a Portuguese explanation rather than an English one about a Hebrew verse.
const Map<String, String> kExplainLanguageNames = {
  'en': 'English',
  'pt': 'Portuguese',
  'de': 'German',
  'fr': 'French',
  'es': 'Spanish',
  'ru': 'Russian',
  'zh': 'Simplified Chinese',
  'ko': 'Korean',
};

final explainServiceProvider = Provider<ExplainService>((ref) {
  final service = ExplainService();
  ref.onDispose(service.dispose);
  return service;
});

/// Whether the explain feature should appear at all.
///
/// Requires both a compiled-in key and the reader having switched it on. With
/// no key the switch is hidden too, so an unconfigured build looks like a
/// clean offline app rather than a broken feature.
final explainAvailableProvider = Provider<bool>((ref) {
  final configured = ref.watch(explainServiceProvider).isConfigured;
  final enabled = ref.watch(settingsProvider.select((s) => s.aiExplainEnabled));
  return configured && enabled;
});

/// True when the build could support explanations, regardless of the toggle —
/// used to decide whether to show the setting itself.
final explainConfiguredProvider = Provider<bool>((ref) {
  return ref.watch(explainServiceProvider).isConfigured;
});

/// Which model this reader gets.
final explainTierProvider = Provider<ExplainTier>((ref) {
  final pro = ref.watch(settingsProvider.select((s) => s.aiProUnlocked));
  return pro ? ExplainTier.pro : ExplainTier.free;
});

final explainModelProvider = Provider<ExplainModelConfig>((ref) {
  return modelForTier(ref.watch(explainTierProvider));
});

/// How many free explanations remain today, or null when unlimited.
final explainRemainingTodayProvider = Provider<int?>((ref) {
  final config = ref.watch(explainModelProvider);
  final limit = config.dailyLimit;
  if (limit == null) return null;

  final settings = ref.watch(settingsProvider);
  final today = aiUsageDayKey(ref.watch(clockProvider)());
  final used = settings.aiExplainUsageDay == today
      ? settings.aiExplainUsedToday
      : 0;
  final remaining = limit - used;
  return remaining < 0 ? 0 : remaining;
});

/// Health of every model this device has actually used.
final explainHealthProvider = FutureProvider<List<ModelHealth>>((ref) async {
  return ExplainHealthStore().health();
});

class ExplainRequest {
  const ExplainRequest({
    required this.reference,
    required this.originalText,
    required this.translationText,
    required this.isHebrew,
  });

  final String reference;
  final String originalText;
  final String translationText;
  final bool isHebrew;
}

sealed class ExplainState {
  const ExplainState();
}

class ExplainIdle extends ExplainState {
  const ExplainIdle();
}

class ExplainLoading extends ExplainState {
  const ExplainLoading();
}

class ExplainReady extends ExplainState {
  const ExplainReady(this.text);
  final String text;
}

class ExplainFailed extends ExplainState {
  const ExplainFailed(this.failure);
  final ExplainFailure failure;
}

/// The free allowance for today is spent. Shows when it resets next.
class ExplainLimitReached extends ExplainState {
  const ExplainLimitReached(this.resetsAt);
  final DateTime resetsAt;
}

class ExplainNotifier extends StateNotifier<ExplainState> {
  ExplainNotifier(
    this._service,
    this._languageName,
    this._config, {
    required this.reserve,
    required this.release,
    required this.now,
  }) : super(const ExplainIdle());

  final ExplainService _service;
  final String _languageName;
  final ExplainModelConfig _config;
  final Future<AiQuotaReservation> Function(int limit) reserve;
  final Future<void> Function(String day) release;
  final DateTime Function() now;

  ExplainModelConfig get config => _config;

  /// Guards against a slow response landing after the reader moved on.
  int _generation = 0;

  /// Completes to abort the HTTP request when the sheet closes, the consent
  /// switches off, or another request replaces this one.
  Completer<void>? _abort;

  Future<void> request(ExplainRequest request) async {
    // A double tap while one request is in flight must not start a second
    // request or claim a second daily use.
    if (state is ExplainLoading) return;
    final generation = ++_generation;
    if (_abort != null && !_abort!.isCompleted) _abort!.complete();
    final abort = Completer<void>();
    _abort = abort;
    state = const ExplainLoading();

    AiQuotaReservation? reservation;
    try {
      if (!await _service.hasConsent()) {
        if (generation != _generation || !mounted) return;
        state = const ExplainFailed(ExplainFailure.notConsented);
        return;
      }

      if (!_config.isUnlimited) {
        reservation = await reserve(_config.dailyLimit!);
        if (generation != _generation || !mounted) {
          // Nothing was sent, so a claimed use is a definite failure.
          if (reservation.status == AiQuotaStatus.reserved) {
            await _safeRelease(reservation.day);
          }
          return;
        }
        if (reservation.status == AiQuotaStatus.limitReached) {
          state = ExplainLimitReached(nextAiReset(now()));
          return;
        }
        if (reservation.status == AiQuotaStatus.failed) {
          state = const ExplainFailed(ExplainFailure.failed);
          return;
        }
      }

      final text = await _service.explain(
        reference: request.reference,
        originalText: request.originalText,
        translationText: request.translationText,
        isHebrew: request.isHebrew,
        languageName: _languageName,
        config: _config,
        abortTrigger: abort.future,
      );
      if (generation != _generation || !mounted) return;
      state = ExplainReady(text);
    } on ExplainException catch (e) {
      // Definite failures (the model did not answer) return the reserved use.
      // Timeouts, aborts, malformed 200s and empty answers stay counted
      // because the request may already have reached the model.
      if (reservation != null &&
          reservation.status == AiQuotaStatus.reserved &&
          !e.uncertain) {
        await _safeRelease(reservation.day);
      }
      if (generation != _generation || !mounted) return;
      state = ExplainFailed(e.failure);
    } catch (_) {
      // An unknown outcome may have reached the model: keep the reservation.
      if (generation != _generation || !mounted) return;
      state = const ExplainFailed(ExplainFailure.failed);
    } finally {
      if (identical(_abort, abort)) _abort = null;
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<void> _safeRelease(String day) async {
    try {
      await release(day);
    } catch (_) {
      // A disposed provider must not turn a failed request into an unhandled
      // exception; the captured settings notifier normally handles this.
    }
  }

  void reset() {
    _generation++;
    if (_abort != null && !_abort!.isCompleted) _abort!.complete();
    _abort = null;
    if (mounted) state = const ExplainIdle();
  }

  @override
  void dispose() {
    if (_abort != null && !_abort!.isCompleted) _abort!.complete();
    _abort = null;
    super.dispose();
  }
}

final explainProvider =
    StateNotifierProvider<ExplainNotifier, ExplainState>((ref) {
  final language = ref.watch(settingsProvider.select((s) => s.appLanguage));
  // Rebuild (and dispose the old notifier, aborting its request) when the
  // reader turns AI explanations off.
  ref.watch(settingsProvider.select((s) => s.aiExplainEnabled));
  // Capture the settings notifier now: the closures below can outlive this
  // provider's Ref when the provider is disposed mid-request.
  final settings = ref.read(settingsProvider.notifier);
  final clock = ref.watch(clockProvider);
  return ExplainNotifier(
    ref.watch(explainServiceProvider),
    kExplainLanguageNames[language] ?? 'English',
    ref.watch(explainModelProvider),
    reserve: (limit) => settings.reserveAiExplainUse(limit: limit),
    release: (day) => settings.releaseAiExplainReservation(day),
    now: clock,
  );
});
