import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/shared/utils/share_position_origin.dart';

void main() {
  testWidgets('anchors to the box of the control that opened the sheet', (
    tester,
  ) async {
    late Rect origin;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => SizedBox(
                width: 120,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => origin = sharePositionOriginOf(context),
                  child: const Text('Share'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Share'));

    final buttonRect = tester.getRect(find.byType(ElevatedButton));
    expect(origin, buttonRect);
  });

  testWidgets('a laid-out zero-size box falls back to the window centre', (
    tester,
  ) async {
    late BuildContext zeroBox;
    late Rect origin;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Builder(
                builder: (context) {
                  zeroBox = context;
                  return const SizedBox(width: 0, height: 0);
                },
              ),
              ElevatedButton(
                onPressed: () => origin = sharePositionOriginOf(zeroBox),
                child: const Text('Go'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Go'));

    // The 800x600 test window has its centre at 400,300.
    expect(origin.center.dx, closeTo(400, 1));
    expect(origin.center.dy, closeTo(300, 1));
    expect(origin.width, greaterThan(0));
    expect(origin.height, greaterThan(0));
  });

  testWidgets('a context with no laid-out child still yields a non-empty '
      'rect', (tester) async {
    late Rect origin;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) {
            origin = sharePositionOriginOf(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(origin.width, greaterThan(0));
    expect(origin.height, greaterThan(0));
  });

  test('returns a non-empty rect without a context', () {
    final origin = sharePositionOriginOf(null);
    expect(origin.width, greaterThan(0));
    expect(origin.height, greaterThan(0));
  });
}
