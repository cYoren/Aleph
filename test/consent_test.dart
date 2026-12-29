import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:original_bible/core/posthog.dart';
import 'package:original_bible/core/telemetry_gate.dart';
import 'package:original_bible/core/telemetry_scrub.dart';
import 'package:original_bible/core/telemetry_startup.dart';
import 'package:original_bible/core/usage_events.dart';
import 'package:original_bible/features/explain/explain_health.dart';
import 'package:original_bible/features/explain/explain_model.dart';
import 'package:original_bible/features/explain/explain_provider.dart';
import 'package:original_bible/features/explain/explain_service.dart';
import 'package:original_bible/features/explain/widgets/explain_sheet.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class _FailingWriteStore extends InMemorySharedPreferencesStore {
  _FailingWriteStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

class _FailingRemoveOnceStore extends InMemorySharedPreferencesStore {
  _FailingRemoveOnceStore(super.data) : super.withData();
  bool _failed = false;

  @override
  Future<bool> remove(String key) async {
    if (!_failed) {
      _failed = true;
      return false;
    }
    return super.remove(key);
  }
}

class _FailingReadStore extends InMemorySharedPreferencesStore {
  _FailingReadStore() : super.empty();

  @override
  Future<Map<String, Object>> getAll() async =>
      throw StateError('preferences unavailable');
}

class _RecordingClient extends http.BaseClient {
  final List<String> events = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = jsonDecode(await request.finalize().bytesToString());
    for (final entry in (body['batch'] as List)) {
      events.add((entry as Map)['event'] as String);
    }
    return http.StreamedResponse(const Stream<List<int>>.empty(), 200);
  }
}

class _BlockingClient extends http.BaseClient {
  final List<String> events = [];
  final Completer<http.StreamedResponse> gate = Completer();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = jsonDecode(await request.finalize().bytesToString());
    for (final entry in (body['batch'] as List)) {
      events.add((entry as Map)['event'] as String);
    }
    return gate.future;
  }

  void release() {
    if (!gate.isCompleted) {
      gate.complete(http.StreamedResponse(const Stream<List<int>>.empty(), 200));
    }
  }
}

class _AbortAwareClient extends http.BaseClient {
  final Completer<void> started = Completer<void>();
  bool aborted = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!started.isCompleted) started.complete();
    final trigger = request is http.Abortable ? request.abortTrigger : null;
    final completer = Completer<http.StreamedResponse>();
    trigger?.then((_) {
      aborted = true;
      if (!completer.isCompleted) {
        completer.completeError(http.RequestAbortedException(request.url));
      }
    });
    return completer.future;
  }
}

Future<void> _waitFor(bool Function() condition, {int turns = 200}) async {
  for (var i = 0; i < turns; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('condition did not become true');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugUsageCountsOverride = null;
    debugPostHogClient = null;
    SharedPreferences.setMockInitialValues({});
  });

  group('settings consent saves', () {
    test('a failed AI save keeps the switch off and is not consent', () async {
      SharedPreferencesStorePlatform.instance = _FailingWriteStore({
        'flutter.aiExplainEnabled': false,
      });
      SharedPreferences.resetStatic();

      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.isLoaded);

      final saved = await notifier.setAiExplainEnabled(true);
      expect(saved, isFalse);
      expect(notifier.state.aiExplainEnabled, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('aiExplainEnabled') ?? false, isFalse);
    });

    test('a failed crash-report switch save keeps the old value', () async {
      SharedPreferencesStorePlatform.instance = _FailingWriteStore({
        'flutter.crashReportingEnabled': true,
      });
      SharedPreferences.resetStatic();

      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.isLoaded);

      final saved = await notifier.setCrashReportingEnabled(false);
      expect(saved, isFalse);
      expect(notifier.state.crashReportingEnabled, isTrue);
      expect(await crashReportingAllowed(), isTrue);
    });

    test('a failed settings load never counts as consent', () async {
      SharedPreferencesStorePlatform.instance = _FailingReadStore();
      SharedPreferences.resetStatic();

      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.isLoaded);

      expect(notifier.state.loadFailed, isTrue);
      expect(notifier.state.aiExplainEnabled, isFalse);
      expect(notifier.state.crashReportingEnabled, isFalse);
      expect(await crashReportingAllowed(), isFalse);
    });

    test('a failed usage-setting load stays off', () async {
      SharedPreferencesStorePlatform.instance = _FailingReadStore();
      SharedPreferences.resetStatic();

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);

      expect(notifier.state.enabled, isFalse);
    });
  });

  group('usage sharing opt-out', () {
    test('saves off first, discloses one event, erases identity and day',
        () async {
      debugUsageCountsOverride = true;
      SharedPreferences.setMockInitialValues({
        'usageSharingEnabled': true,
        'installDay': '2026-12-01',
        'analyticsDistinctId': 'reader-1',
        'lastOpenPingDay': '2026-12-01',
        'appLanguage': 'en',
      });
      final client = _RecordingClient();
      debugPostHogClient = client;

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);
      expect(notifier.state.enabled, isTrue);

      final ok = await notifier.set(false);
      expect(ok, isTrue);
      expect(notifier.state.enabled, isFalse);
      expect(client.events, ['settings_analytics_opt_out']);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('usageSharingEnabled'), isFalse);
      expect(prefs.getString('installDay'), isNull);
      expect(prefs.getString('analyticsDistinctId'), isNull);

      // Nothing is sent after the opt-out.
      await UsageEvents.record(UsageEvent.chapterRead);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(client.events, ['settings_analytics_opt_out']);
    });

    test('a failed opt-out save is reported and sends nothing', () async {
      debugUsageCountsOverride = true;
      SharedPreferencesStorePlatform.instance = _FailingWriteStore({
        'flutter.usageSharingEnabled': true,
        'flutter.installDay': '2026-12-01',
        'flutter.analyticsDistinctId': 'reader-1',
      });
      SharedPreferences.resetStatic();
      final client = _RecordingClient();
      debugPostHogClient = client;

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);
      expect(notifier.state.enabled, isTrue);

      final ok = await notifier.set(false);
      expect(ok, isFalse);
      expect(notifier.state.enabled, isTrue);
      expect(client.events, isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('usageSharingEnabled'), isTrue);
      expect(prefs.getString('analyticsDistinctId'), 'reader-1');
    });

    test('a corrupt or future install day is reset, not used to skew events',
        () async {
      debugUsageCountsOverride = true;
      SharedPreferences.setMockInitialValues({
        'usageSharingEnabled': true,
        'installDay': '2999-01-01',
        'analyticsDistinctId': 'reader-1',
        'appLanguage': 'en',
      });
      final client = _RecordingClient();
      debugPostHogClient = client;

      await UsageEvents.record(UsageEvent.supportOpened);
      await _waitFor(() => client.events.isNotEmpty);

      final prefs = await SharedPreferences.getInstance();
      final day = prefs.getString('installDay')!;
      expect(DateTime.tryParse(day), isNotNull);
      expect(DateTime.parse(day).year, lessThanOrEqualTo(DateTime.now().year));
      expect(client.events, ['support_opened']);
    });

    test('concurrent first events share one analytics identity', () async {
      SharedPreferences.setMockInitialValues({});
      final ids = await Future.wait([
        analyticsDistinctId(),
        analyticsDistinctId(),
        analyticsDistinctId(),
      ]);
      expect(ids.toSet(), hasLength(1));
    });

    test('analytics identity is not minted once consent is off', () async {
      SharedPreferences.setMockInitialValues({});
      await expectLater(
        analyticsDistinctId(isAllowed: () => false),
        throwsStateError,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('analyticsDistinctId'), isNull);
    });

    test('a failed opt-out cleanup is retried on re-opt-in', () async {
      SharedPreferencesStorePlatform.instance = _FailingRemoveOnceStore({
        'flutter.usageSharingEnabled': true,
        'flutter.installDay': '2026-12-01',
        'flutter.analyticsDistinctId': 'reader-1',
        'flutter.firstValueAt': 123,
        'flutter.appLanguage': 'en',
      });
      SharedPreferences.resetStatic();

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);

      expect(await notifier.set(false), isTrue);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(prefs.getString('installDay'), '2026-12-01');

      expect(await notifier.set(true), isTrue);
      await prefs.reload();
      expect(prefs.getString('installDay'), isNull);
      expect(prefs.getString('analyticsDistinctId'), isNull);
      expect(prefs.getInt('firstValueAt'), isNull);
    });

    test('re-opting in starts clean and sends first_value again', () async {
      debugUsageCountsOverride = true;
      SharedPreferences.setMockInitialValues({
        'usageSharingEnabled': true,
        'installDay': '2026-12-01',
        'analyticsDistinctId': 'reader-1',
        'appLanguage': 'en',
      });
      final client = _RecordingClient();
      debugPostHogClient = client;

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);

      await UsageEvents.recordChapterRead(bookId: 'GEN', isOldTestament: true);
      await _waitFor(() => client.events.length >= 2);
      expect(client.events, ['chapter_read', 'first_value']);

      expect(await notifier.set(false), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('firstValueAt'), isNull);
      expect(prefs.getString('analyticsDistinctId'), isNull);
      expect(prefs.getString('installDay'), isNull);
      expect(client.events.last, 'settings_analytics_opt_out');

      expect(await notifier.set(true), isTrue);
      final before = client.events.length;
      await UsageEvents.recordChapterRead(bookId: 'JHN', isOldTestament: false);
      await _waitFor(() => client.events.length >= before + 2);
      expect(
        client.events.sublist(before),
        ['chapter_read', 'first_value'],
      );
    });

    test('concurrent opt-out toggles are ignored while the first runs',
        () async {
      debugUsageCountsOverride = true;
      SharedPreferences.setMockInitialValues({
        'usageSharingEnabled': true,
        'installDay': '2026-12-01',
        'analyticsDistinctId': 'reader-1',
        'firstValueAt': 123,
        'appLanguage': 'en',
      });
      final client = _BlockingClient();
      debugPostHogClient = client;

      final notifier = UsageSharingNotifier();
      addTearDown(notifier.dispose);
      await _waitFor(() => notifier.state.loaded);

      final first = notifier.set(false);
      await _waitFor(() => client.events.isNotEmpty);
      expect(notifier.state.enabled, isFalse);
      expect(notifier.state.busy, isTrue);

      expect(await notifier.set(false), isFalse);
      expect(await notifier.set(true), isFalse);
      expect(client.events, ['settings_analytics_opt_out']);

      client.release();
      expect(await first, isTrue);
      expect(notifier.state.enabled, isFalse);
      expect(notifier.state.busy, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('usageSharingEnabled'), isFalse);
      expect(prefs.getString('analyticsDistinctId'), isNull);
      expect(prefs.getString('installDay'), isNull);
      expect(prefs.getInt('firstValueAt'), isNull);
    });
  });

  group('Sentry consent and scrub', () {
    test('startup skips Sentry when the saved switch is off', () async {
      SharedPreferences.setMockInitialValues({'crashReportingEnabled': false});
      var started = 0;
      await startWithTelemetry(
        release: true,
        runApp: () async => started++,
      );
      expect(started, 1);
      expect(Sentry.isEnabled, isFalse);
    });

    test('startup skips Sentry when preferences cannot be read', () async {
      SharedPreferencesStorePlatform.instance = _FailingReadStore();
      SharedPreferences.resetStatic();
      var started = 0;
      await startWithTelemetry(
        release: true,
        runApp: () async => started++,
      );
      expect(started, 1);
      expect(Sentry.isEnabled, isFalse);
    });

    test('a corrupt settings value keeps Sentry off at startup', () async {
      SharedPreferences.setMockInitialValues({
        'themeMode': 'not an int',
        'crashReportingEnabled': true,
      });
      expect(await crashReportingAllowed(), isFalse);
      var started = 0;
      await startWithTelemetry(
        release: true,
        runApp: () async => started++,
      );
      expect(started, 1);
      expect(Sentry.isEnabled, isFalse);
    });

    test('the startup switch reads saved prefs and defaults on', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await crashReportingAllowed(), isTrue);
      SharedPreferences.setMockInitialValues({'crashReportingEnabled': false});
      expect(await crashReportingAllowed(), isFalse);
      SharedPreferences.setMockInitialValues({'crashReportingEnabled': true});
      expect(await crashReportingAllowed(), isTrue);
    });

    test('beforeSend drops reader text, questions and URL parameters', () {
      final event = SentryEvent(
        message: SentryMessage('Reader asked about Genesis 1:1 in Portuguese'),
        transaction: '/reading?book=GEN&verse=1#top',
        tags: {
          'email': 'reader@example.com',
          'route': '/reading?q=secret',
          'platform': 'ios',
        },
        request: SentryRequest(
          url: 'https://example.com/api?token=secret#frag',
          method: 'POST',
          queryString: 'token=secret',
          cookies: 'session=abc',
          data: 'reader body',
          headers: {'Authorization': 'Bearer secret'},
        ),
        breadcrumbs: [
          Breadcrumb(
            message: 'Tapped "explain this verse"',
            category: 'ui.click',
            type: 'http',
            data: {
              'url': 'https://example.com/search?q=reader+question#frag',
              'q': 'reader question',
              'text': 'reader text',
              'method': 'POST',
              'status_code': 200,
            },
          ),
        ],
        exceptions: [
          SentryException(
            type: 'FormatException',
            value: 'Unexpected reader text at position 3',
          ),
        ],
      );

      final clean = scrubSentryEvent(event)!;
      expect(clean.message, isNull);
      expect(clean.transaction, '/reading');
      expect(clean.request!.url, 'https://example.com/api');
      expect(clean.request!.queryString, isNull);
      expect(clean.request!.cookies, isNull);
      expect(clean.request!.data, isNull);
      expect(clean.request!.headers, isEmpty);
      expect(clean.tags!.containsKey('email'), isFalse);
      expect(clean.tags!['route'], '/reading');
      final crumb = clean.breadcrumbs!.single;
      expect(crumb.message, isNull);
      expect(crumb.data!['url'], 'https://example.com/search');
      expect(crumb.data!.containsKey('q'), isFalse);
      expect(crumb.data!.containsKey('text'), isFalse);
      expect(crumb.data!['method'], 'POST');
      expect(crumb.data!['status_code'], 200);
      expect(clean.exceptions!.single.type, 'FormatException');
      expect(clean.exceptions!.single.value, isNot(contains('reader')));
    });

    test('beforeBreadcrumb strips message and query parameters', () {
      final crumb = scrubBreadcrumb(
        Breadcrumb(
          message: 'User asked: what does bara mean?',
          category: 'navigation',
          data: {
            'url': 'https://example.com/read?ref=GEN.1.1#v1',
            'from': '/search?q=bara',
          },
        ),
      )!;
      expect(crumb.message, isNull);
      expect(crumb.data!['url'], 'https://example.com/read');
      expect(crumb.data!.containsKey('from'), isFalse);
    });
  });

  group('AI consent', () {
    test('turning AI off aborts a request in flight', () async {
      SharedPreferences.setMockInitialValues({'aiExplainEnabled': true});
      final client = _AbortAwareClient();
      final service = ExplainService(
        client: client,
        apiKeyOverride: '',
        proxyUrlOverride: 'https://proxy.example/explain',
      );
      final container = ProviderContainer(
        overrides: [explainServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      addTearDown(service.dispose);
      await _waitFor(
        () => container.read(settingsProvider).isLoaded,
      );

      final notifier = container.read(explainProvider.notifier);
      final pending = notifier.request(
        const ExplainRequest(
          reference: 'Genesis 1:1',
          originalText: 'בְּרֵאשִׁית',
          translationText: 'In the beginning',
          isHebrew: true,
        ),
      );
      await client.started.future.timeout(const Duration(seconds: 2));

      final saved =
          await container.read(settingsProvider.notifier).setAiExplainEnabled(false);
      expect(saved, isTrue);
      await pending.timeout(const Duration(seconds: 2));

      expect(client.aborted, isTrue);
      expect(container.read(explainProvider), isA<ExplainIdle>());
      expect(await ExplainHealthStore().samples(), isEmpty);
    });

    test('closing the sheet aborts the network request', () async {
      SharedPreferences.setMockInitialValues({'aiExplainEnabled': true});
      final client = _AbortAwareClient();
      final service = ExplainService(
        client: client,
        apiKeyOverride: '',
        proxyUrlOverride: 'https://proxy.example/explain',
      );
      addTearDown(service.dispose);
      final notifier = ExplainNotifier(
        service,
        'English',
        kFreeModel,
        reserve: (_) async =>
            const AiQuotaReservation(AiQuotaStatus.reserved, '2026-12-29'),
        release: (_) async {},
        now: DateTime.now,
      );
      addTearDown(notifier.dispose);

      final pending = notifier.request(
        const ExplainRequest(
          reference: 'Genesis 1:1',
          originalText: 'בְּרֵאשִׁית',
          translationText: 'In the beginning',
          isHebrew: true,
        ),
      );
      await client.started.future.timeout(const Duration(seconds: 2));
      notifier.reset();
      await pending.timeout(const Duration(seconds: 2));
      expect(client.aborted, isTrue);
      expect(notifier.state, isA<ExplainIdle>());
      expect(await ExplainHealthStore().samples(), isEmpty);
    });

    testWidgets('closing the explain sheet aborts the request', (tester) async {
      SharedPreferences.setMockInitialValues({'aiExplainEnabled': true});
      final client = _AbortAwareClient();
      final service = ExplainService(
        client: client,
        apiKeyOverride: '',
        proxyUrlOverride: 'https://proxy.example/explain',
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [explainServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const _SheetHost(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open explain'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await client.started.future.timeout(const Duration(seconds: 2));
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(client.aborted, isTrue);
      final samples = await ExplainHealthStore().samples();
      expect(samples, isEmpty, reason: '${samples.map((s) => s.note).toList()}');
    });
  });
}

class _SheetHost extends ConsumerWidget {
  const _SheetHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(settingsProvider.select((s) => s.isLoaded));
    return Scaffold(
      body: Center(
        child: loaded
            ? ElevatedButton(
                onPressed: () => ExplainSheet.show(
                  context,
                  ref,
                  reference: 'Genesis 1:1',
                  request: const ExplainRequest(
                    reference: 'Genesis 1:1',
                    originalText: 'בְּרֵאשִׁית',
                    translationText: 'In the beginning',
                    isHebrew: true,
                  ),
                ),
                child: const Text('Open explain'),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}
