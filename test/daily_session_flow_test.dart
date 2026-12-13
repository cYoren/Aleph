import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:original_bible/features/paths/daily_session.dart';
import 'package:original_bible/features/vocabulary/vocabulary_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('an empty session cannot mint a streak', (tester) async {
    SharedPreferences.setMockInitialValues({});
    int? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dueVocabularyProvider.overrideWith((_) async => [])],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async {
                result = await runDailySession(context, ref);
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(result, 0);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('a word due for review is not also introduced as new', () {
    VocabularyDeckItem item(String id) => VocabularyDeckItem(
      lexiconKey: id,
      frequency: 1,
      entry: null,
      progress: null,
      isHebrew: true,
    );
    final queue = dailyQueue([item('H1')], [item('H1'), item('H2')]);
    expect(queue.map((i) => i.lexiconKey), ['H1', 'H2']);
  });
}
