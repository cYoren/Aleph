import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/features/reading/widgets/verse_list.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/temp_user_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(setUpTempUserDatabase);
  tearDown(tearDownTempUserDatabase);
  test(
    'cold start restores verse; a new chapter rejects stale scroll events',
    () async {
      SharedPreferences.setMockInitialValues({});
      Future<SettingsNotifier> load() async {
        final settings = SettingsNotifier();
        addTearDown(settings.dispose);
        for (var i = 0; i < 100 && !settings.state.isLoaded; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        return settings;
      }

      final first = await load();
      await first.setLastRead('PSA', 119);
      await first.rememberVerse('PSA', 119, 137);
      final second = await load();
      expect(second.state.lastReadVerse, 137);
      await second.setLastRead('PSA', 120);
      await second.rememberVerse('PSA', 119, 140);
      expect((await load()).state.lastReadVerse, 1);
    },
  );

  testWidgets(
    'resume in a long chapter at different text sizes and scroll both ways',
    (tester) async {
      for (final height in [110.0, 320.0]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: VerseList(
              key: ValueKey(height),
              start: 136,
              count: 176,
              padding: EdgeInsets.zero,
              itemBuilder: (_, i) => SizedBox(
                height: height + (i % 3) * 20,
                child: Text('verse ${i + 1}'),
              ),
            ),
          ),
        );
        expect(tester.getTopLeft(find.text('verse 137')).dy, 0);
        await tester.drag(find.byType(Scrollable), const Offset(0, 240));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('verse 136')).dy, lessThan(600));
        await tester.drag(find.byType(Scrollable), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('verse 138')).dy, lessThan(600));
      }
    },
  );
}
