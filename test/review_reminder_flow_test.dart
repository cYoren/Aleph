/// The reminder switch tells the truth: permission is checked before
/// scheduling, scheduling is serialised, and failures have a reason.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/app/theme.dart';
import 'package:original_bible/core/review_reminder.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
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
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeReminderPlatform implements ReviewReminderPlatform {
  bool initResult = true;
  bool requestResult = true;
  bool permission = true;
  bool scheduleResult = true;
  bool cancelResult = true;
  bool cancelThrows = false;
  Completer<void>? initGate;
  void Function(String route)? onOpen;
  int scheduleCalls = 0;
  int cancelCalls = 0;
  int requestCalls = 0;
  int activeSchedules = 0;
  int maxActiveSchedules = 0;
  Completer<void>? scheduleGate;

  @override
  Future<bool> initialize(void Function(String route) onOpen) async {
    final gate = initGate;
    if (gate != null) await gate.future;
    this.onOpen = onOpen;
    return initResult;
  }

  @override
  Future<bool> requestPermission() async {
    requestCalls++;
    if (requestResult) permission = true;
    return requestResult;
  }

  @override
  Future<bool> hasPermission() async => permission;

  @override
  Future<bool> cancel() async {
    cancelCalls++;
    if (cancelThrows) throw MissingPluginException('not initialized');
    return cancelResult;
  }

  @override
  Future<bool> schedule({
    required DateTime when,
    required String title,
    required String body,
    required String payload,
  }) async {
    scheduleCalls++;
    activeSchedules++;
    if (activeSchedules > maxActiveSchedules) {
      maxActiveSchedules = activeSchedules;
    }
    try {
      final gate = scheduleGate;
      if (gate != null) await gate.future;
      return scheduleResult;
    } finally {
      activeSchedules--;
    }
  }
}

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
}

Widget _settingsApp({Widget home = const SettingsScreen()}) {
  return ProviderScope(
    overrides: [
      bibleDaoProvider.overrideWithValue(_FakeBibleDao()),
      translationsProvider.overrideWith((ref) async => []),
      bookNamesProvider.overrideWithValue(BookNames.empty),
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

class _SettingsToggle extends StatelessWidget {
  const _SettingsToggle(this.show);
  final ValueNotifier<bool> show;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: show,
      builder: (context, visible, _) => visible
          ? const SettingsScreen()
          : const Scaffold(body: Text('away')),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader('Gentium')
      ..addFont(rootBundle.load('assets/fonts/Gentium-Regular.ttf'));
    await loader.load();
  });

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;
  late _FakeReminderPlatform platform;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-reminder-');
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride =
        '${temp.path}/user_data.db';
    SharedPreferences.setMockInitialValues({'appLanguage': 'en'});
    platform = _FakeReminderPlatform();
    ReviewReminder.resetForTesting();
    ReviewReminder.debugPlatform = platform;
  });

  tearDown(() async {
    ReviewReminder.resetForTesting();
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = null;
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('the manifest declares the Android notification permission', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(
      manifest,
      contains('android.permission.POST_NOTIFICATIONS'),
    );
  });

  test('turning on without permission stays off with a reason', () async {
    await ReviewReminder.init((_) {});
    platform.requestResult = false;

    final outcome = await ReviewReminder.setEnabled(true);

    expect(outcome.enabled, isFalse);
    expect(outcome.reason, ReviewReminderReason.permissionDenied);
    expect(await ReviewReminder.isEnabled(), isFalse);
    expect(platform.scheduleCalls, 0);
    expect(platform.cancelCalls, greaterThanOrEqualTo(1));
  });

  test('a schedule failure does not leave the switch saved as on', () async {
    await ReviewReminder.init((_) {});
    platform.scheduleResult = false;

    final outcome = await ReviewReminder.setEnabled(true);

    expect(outcome.enabled, isFalse);
    expect(outcome.reason, ReviewReminderReason.scheduleFailed);
    expect(await ReviewReminder.isEnabled(), isFalse);
  });

  test('turning on schedules once and saves true', () async {
    await ReviewReminder.init((_) {});

    final outcome = await ReviewReminder.setEnabled(true);

    expect(outcome.enabled, isTrue);
    expect(outcome.reason, isNull);
    expect(await ReviewReminder.isEnabled(), isTrue);
    expect(platform.scheduleCalls, 1);
    expect(platform.requestCalls, 1);
  });

  test('permission revoked later is checked on resume and turns the switch off',
      () async {
    await ReviewReminder.init((_) {});
    await ReviewReminder.setEnabled(true);
    expect(await ReviewReminder.isEnabled(), isTrue);
    platform.permission = false;

    final status = await ReviewReminder.status();

    expect(status.enabled, isFalse);
    expect(status.reason, ReviewReminderReason.permissionDenied);
    expect(await ReviewReminder.isEnabled(), isFalse);
    expect(platform.cancelCalls, greaterThanOrEqualTo(1));

    final scheduled = await ReviewReminder.reschedule();
    expect(scheduled, isTrue, reason: 'already off and cleared');
    expect(platform.scheduleCalls, 1, reason: 'must not schedule without permission');
  });

  test('reschedule checks permission before scheduling', () async {
    await ReviewReminder.init((_) {});
    await ReviewReminder.setEnabled(true);
    final before = platform.scheduleCalls;
    platform.permission = false;

    expect(await ReviewReminder.reschedule(), isFalse);
    expect(platform.scheduleCalls, before);
    expect(await ReviewReminder.isEnabled(), isFalse);
  });

  test('two reschedules never run at the same time', () async {
    await ReviewReminder.init((_) {});
    await ReviewReminder.setEnabled(true);
    platform.scheduleGate = Completer<void>();

    final first = ReviewReminder.reschedule();
    final second = ReviewReminder.reschedule();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(platform.activeSchedules, 1);
    platform.scheduleGate!.complete();
    await Future.wait([first, second]);

    expect(platform.maxActiveSchedules, 1);
  });


  test('a later reschedule failure turns the saved switch off with a reason',
      () async {
    await ReviewReminder.init((_) {});
    await ReviewReminder.setEnabled(true);
    expect(await ReviewReminder.isEnabled(), isTrue);
    platform.scheduleResult = false;

    expect(await ReviewReminder.reschedule(), isFalse);
    expect(await ReviewReminder.isEnabled(), isFalse);
    final status = await ReviewReminder.status();
    expect(status.enabled, isFalse);
    expect(status.reason, ReviewReminderReason.scheduleFailed);
  });

  test('cancelPending reaches the platform even before init', () async {
    // No ReviewReminder.init call here.
    expect(await ReviewReminder.cancelPending(), isTrue);
    expect(platform.cancelCalls, 1);
  });

  test('cancelPending waits for a queued reschedule and cancels after it',
      () async {
    await ReviewReminder.init((_) {});
    await ReviewReminder.setEnabled(true);
    final baseline = platform.cancelCalls;
    platform.scheduleGate = Completer<void>();

    final scheduled = ReviewReminder.reschedule();
    final cancelled = ReviewReminder.cancelPending();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // The reschedule has started (it cancels the old reminder before its
    // schedule call blocks), but cancelPending has not run yet.
    expect(platform.cancelCalls, baseline + 1);

    platform.scheduleGate!.complete();
    expect(await scheduled, isTrue);
    expect(await cancelled, isTrue);
    expect(platform.cancelCalls, baseline + 2);
  });


  test('cancel before init keeps the real tap callback working', () async {
    expect(await ReviewReminder.cancelPending(), isTrue);
    final routes = <String>[];
    expect(await ReviewReminder.init(routes.add), isTrue);
    platform.onOpen?.call('/vocabulary');
    expect(routes, ['/vocabulary']);
  });


  test('reentrant reschedule from init completion never overlaps', () async {
    platform.initGate = Completer<void>();
    final initFuture = ReviewReminder.init((_) {});
    final queued = ReviewReminder.reschedule();
    final chained = initFuture.then((_) => ReviewReminder.reschedule());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    platform.initGate!.complete();
    await Future.wait([queued, chained]);
    expect(platform.maxActiveSchedules, lessThanOrEqualTo(1));
  });

  test('cancelPending succeeds when notification init fails and cancel throws',
      () async {
    platform.initResult = false;
    platform.cancelThrows = true;
    expect(await ReviewReminder.cancelPending(), isTrue);
  });

  test('granting permission clears the stale denied reason', () async {
    await ReviewReminder.init((_) {});
    platform.requestResult = false;
    final denied = await ReviewReminder.setEnabled(true);
    expect(denied.reason, ReviewReminderReason.permissionDenied);
    platform.permission = true;
    final status = await ReviewReminder.status();
    expect(status.enabled, isFalse);
    expect(status.reason, isNull);
  });

  test('init failure is shown as unavailable', () async {
    platform.initResult = false;
    expect(await ReviewReminder.init((_) {}), isFalse);
    final outcome = await ReviewReminder.setEnabled(true);
    expect(outcome.enabled, isFalse);
    expect(outcome.reason, ReviewReminderReason.unavailable);
  });


  testWidgets('revisiting Settings after a permission revoke shows off and why',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'appLanguage': 'en',
      'reviewReminderEnabled': true,
    });
    platform.permission = true;
    await ReviewReminder.init((_) {});
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(_settingsApp(home: _SettingsToggle(show)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Daily review reminder'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Daily review reminder'));
    await tester.pumpAndSettle();
    var tile = tester.widget<SwitchListTile>(
      find.ancestor(
        of: find.text('Daily review reminder'),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(tile.value, isTrue);

    show.value = false;
    await tester.pumpAndSettle();
    platform.permission = false;
    show.value = true;
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Daily review reminder'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Daily review reminder'));
    await tester.pumpAndSettle();

    tile = tester.widget<SwitchListTile>(
      find.ancestor(
        of: find.text('Daily review reminder'),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(tile.value, isFalse);
    expect(find.textContaining('Notifications are off for Aleph'), findsOneWidget);
  });

  for (final entry in {
    'phone': const Size(390, 844),
    'tablet': const Size(834, 1112),
  }.entries) {
    testWidgets('the switch shows the reason when it cannot turn on at '
        '${entry.key}', (tester) async {
      await tester.binding.setSurfaceSize(entry.value);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await ReviewReminder.init((_) {});
      platform.requestResult = false;
      await tester.pumpWidget(_settingsApp());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Daily review reminder'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      final reminderTile = find.ancestor(
        of: find.text('Daily review reminder'),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(reminderTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: reminderTile, matching: find.byType(Switch)),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Notifications are off for Aleph'),
        findsOneWidget,
      );
      final tile = tester.widget<SwitchListTile>(
        find.ancestor(
          of: find.text('Daily review reminder'),
          matching: find.byType(SwitchListTile),
        ),
      );
      expect(tile.value, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
