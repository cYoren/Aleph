import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:original_bible/features/explain/explain_model.dart';
import 'package:original_bible/features/explain/explain_provider.dart';
import 'package:original_bible/features/explain/explain_service.dart';
import 'package:original_bible/features/explain/widgets/explain_sheet.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailingWriteStore extends InMemorySharedPreferencesStore {
  _FailingWriteStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

http.Response _completion([String text = 'The word creates. It is a full sentence answer for the reader.']) {
  return http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'choices': [
          {
            'message': {'role': 'assistant', 'content': text},
            'finish_reason': 'stop',
          },
        ],
      }),
    ),
    200,
    headers: {'content-type': 'application/json'},
  );
}

const _request = ExplainRequest(
  reference: 'Genesis 1:1',
  originalText: 'בְּרֵאשִׁית בָּרָא אֱלֹהִים',
  translationText: 'In the beginning God created',
  isHebrew: true,
);

Future<void> _waitFor(bool Function() condition, {int turns = 400}) async {
  for (var i = 0; i < turns; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('condition did not become true');
}

Future<void> _waitSettingsLoaded(ProviderContainer c) async {
  final n = c.read(settingsProvider.notifier);
  await _waitFor(() => n.state.isLoaded);
}

ProviderContainer _container(
  DateTime Function() clock,
  Future<http.Response> Function(http.Request) handler,
) {
  final service = ExplainService(
    apiKeyOverride: 'test-key',
    client: MockClient(handler),
  );
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock),
      explainServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(() {
    container.dispose();
    service.dispose();
  });
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => SharedPreferences.setMockInitialValues({}));

  group('daily AI limit', () {
    test('reserves before sending, and success keeps the count', () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      final started = Completer<void>();
      final response = Completer<http.Response>();
      final c = _container(() => now, (request) {
        if (!started.isCompleted) started.complete();
        return response.future;
      });
      await _waitSettingsLoaded(c);

      final pending = c.read(explainProvider.notifier).request(_request);
      await started.future.timeout(const Duration(seconds: 2));

      // Reserved and persisted before the network reply arrives.
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('aiExplainQuota')!) as Map;
      expect(stored['used'], 1);
      expect(stored['day'], aiUsageDayKey(now));

      response.complete(_completion());
      await pending;
      expect(c.read(explainProvider), isA<ExplainReady>());
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
    });

    test('a definite failure releases the reservation', () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      final c = _container(() => now, (_) async => http.Response('slow', 429));
      await _waitSettingsLoaded(c);

      await c.read(explainProvider.notifier).request(_request);
      expect(c.read(explainProvider), isA<ExplainFailed>());
      expect(c.read(settingsProvider).aiExplainUsedToday, 0);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('aiExplainQuota')!) as Map;
      expect(stored['used'], 0);
    });

    test('an uncertain result stays counted', () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      final c = _container(
        () => now,
        (_) async => http.Response('not json', 200),
      );
      await _waitSettingsLoaded(c);

      await c.read(explainProvider.notifier).request(_request);
      expect(c.read(explainProvider), isA<ExplainFailed>());
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('aiExplainQuota')!) as Map;
      expect(stored['used'], 1);
    });

    test('double tap does not start two requests or claim twice', () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      var calls = 0;
      final started = Completer<void>();
      final response = Completer<http.Response>();
      final c = _container(() => now, (_) {
        calls++;
        if (!started.isCompleted) started.complete();
        return response.future;
      });
      await _waitSettingsLoaded(c);

      final first = c.read(explainProvider.notifier).request(_request);
      final second = c.read(explainProvider.notifier).request(_request);
      await started.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(calls, 1);
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);

      response.complete(_completion());
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
    });

    test('limit reached blocks the request and exposes the reset time',
        () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': kFreeModel.dailyLimit!,
      });
      var calls = 0;
      final c = _container(() => now, (_) async {
        calls++;
        return _completion();
      });
      await _waitSettingsLoaded(c);

      expect(c.read(explainRemainingTodayProvider), 0);
      await c.read(explainProvider.notifier).request(_request);
      final state = c.read(explainProvider);
      expect(state, isA<ExplainLimitReached>());
      expect(
        (state as ExplainLimitReached).resetsAt,
        DateTime(2026, 12, 30),
      );
      expect(calls, 0);
      expect(c.read(settingsProvider).aiExplainUsedToday, 5);
    });

    test('counts reset at midnight and survive restart', () async {
      var now = DateTime(2026, 12, 29, 23, 50);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
      });
      final c = _container(() => now, (_) async => _completion());
      await _waitSettingsLoaded(c);

      for (var i = 0; i < 5; i++) {
        await c.read(explainProvider.notifier).request(_request);
      }
      expect(c.read(settingsProvider).aiExplainUsedToday, 5);
      expect(c.read(explainProvider), isA<ExplainReady>());

      // Still the same day: blocked.
      c.invalidate(explainRemainingTodayProvider);
      expect(c.read(explainRemainingTodayProvider), 0);
      await c.read(explainProvider.notifier).request(_request);
      expect(c.read(explainProvider), isA<ExplainLimitReached>());

      // New day: the allowance is available again and persists independently.
      now = DateTime(2026, 12, 30, 0, 5);
      c.invalidate(explainRemainingTodayProvider);
      expect(c.read(explainRemainingTodayProvider), 5);
      await c.read(explainProvider.notifier).request(_request);
      expect(c.read(explainProvider), isA<ExplainReady>());
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
      expect(
        c.read(settingsProvider).aiExplainUsageDay,
        aiUsageDayKey(now),
      );

      final restarted = SettingsNotifier(clock: () => now);
      addTearDown(restarted.dispose);
      await _waitFor(() => restarted.state.isLoaded);
      expect(restarted.state.aiExplainUsedToday, 1);
      expect(restarted.state.aiExplainUsageDay, aiUsageDayKey(now));
    });

    test('reservation respects a custom limit', () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 1,
      });
      final notifier = SettingsNotifier(clock: () => now);
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.isLoaded);

      final limit = await notifier.reserveAiExplainUse(limit: 1);
      expect(limit.status, AiQuotaStatus.limitReached);
    });

    test('a failed reserve write blocks sending and rolls the count back',
        () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferencesStorePlatform.instance = _FailingWriteStore({
        'flutter.aiExplainEnabled': true,
        'flutter.aiExplainUsageDay': aiUsageDayKey(now),
        'flutter.aiExplainUsedToday': 0,
      });
      SharedPreferences.resetStatic();
      var calls = 0;
      final c = _container(() => now, (_) async {
        calls++;
        return _completion();
      });
      await _waitSettingsLoaded(c);

      await c.read(explainProvider.notifier).request(_request);
      expect(calls, 0);
      expect(c.read(explainProvider), isA<ExplainFailed>());
      expect(c.read(settingsProvider).aiExplainUsedToday, 0);
    });

    test('provider disposal during a definite failure releases the use',
        () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      late ProviderContainer c;
      final service = ExplainService(
        apiKeyOverride: 'test-key',
        client: MockClient((request) async {
          // Rebuilds and disposes explainProvider while the request is in flight.
          await c.read(settingsProvider.notifier).setAppLanguage('pt');
          return http.Response('slow down', 429);
        }),
      );
      c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          explainServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() {
        c.dispose();
        service.dispose();
      });
      await _waitSettingsLoaded(c);

      final pending = c.read(explainProvider.notifier).request(_request);
      await pending.timeout(const Duration(seconds: 2));
      expect(c.read(settingsProvider).aiExplainUsedToday, 0);
      expect(c.read(explainProvider), isA<ExplainIdle>());
    });

    test('turning AI off during a request counts the uncertain use',
        () async {
      final now = DateTime(2026, 12, 29, 10);
      SharedPreferences.setMockInitialValues({
        'aiExplainEnabled': true,
        'aiExplainUsageDay': aiUsageDayKey(now),
        'aiExplainUsedToday': 0,
      });
      late ProviderContainer c;
      final service = ExplainService(
        apiKeyOverride: 'test-key',
        client: MockClient((request) async {
          await c.read(settingsProvider.notifier).setAiExplainEnabled(false);
          return _completion();
        }),
      );
      c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          explainServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() {
        c.dispose();
        service.dispose();
      });
      await _waitSettingsLoaded(c);

      final pending = c.read(explainProvider.notifier).request(_request);
      await pending.timeout(const Duration(seconds: 2));
      expect(c.read(settingsProvider).aiExplainUsedToday, 1);
      expect(c.read(explainProvider), isA<ExplainIdle>());
    });
  });

  group('limit UI', () {
    for (final entry in {
      'phone': const Size(390, 844),
      'tablet': const Size(834, 1112),
    }.entries) {
      testWidgets('explain sheet shows reset time at ${entry.key}', (
        tester,
      ) async {
        final now = DateTime(2026, 12, 29, 14, 30);
        SharedPreferences.setMockInitialValues({
          'aiExplainEnabled': true,
          'aiExplainUsageDay': aiUsageDayKey(now),
          'aiExplainUsedToday': kFreeModel.dailyLimit!,
        });
        final service = ExplainService(
          apiKeyOverride: 'test-key',
          client: MockClient((_) async => _completion()),
        );
        addTearDown(service.dispose);
        await tester.binding.setSurfaceSize(entry.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              clockProvider.overrideWithValue(() => now),
              explainServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const _LimitHost(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Daily limit reached'), findsOneWidget);
        expect(find.textContaining('reset at'), findsOneWidget);
        expect(find.textContaining('12:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

class _LimitHost extends ConsumerStatefulWidget {
  const _LimitHost();

  @override
  ConsumerState<_LimitHost> createState() => _LimitHostState();
}

class _LimitHostState extends ConsumerState<_LimitHost> {
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_opened || !mounted) return;
      _opened = true;
      final settings = ref.read(settingsProvider.notifier);
      while (!settings.state.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      if (!mounted) return;
      ExplainSheet.show(
        context,
        ref,
        reference: 'Genesis 1:1',
        request: _request,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Container());
  }
}
