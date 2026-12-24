import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:original_bible/shared/widgets/share_card_dialog.dart';

/// ALEPH-8: the share card opened an iPad popover with no anchor, which
/// share_plus 10.x (the build in 1.0.8+31) rejected with a fatal
/// PlatformException and 13.x replaces with a sheet at the middle of the
/// screen. The dialog has to hand the plugin the share button's rectangle.
void main() {
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  Map<String, dynamic>? shareArguments;
  Completer<void> shareRequested = Completer<void>();
  Directory tempDir = Directory.systemTemp;
  bool temporaryDirectoryRequested = false;

  setUp(() {
    shareArguments = null;
    shareRequested = Completer<void>();
    temporaryDirectoryRequested = false;
    tempDir = Directory.systemTemp.createTempSync('aleph_share_test_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getTemporaryDirectory') {
        temporaryDirectoryRequested = true;
        return tempDir.path;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shareArguments = Map<String, dynamic>.from(call.arguments as Map);
      if (!shareRequested.isCompleted) shareRequested.complete();
      return 'success';
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(shareChannel, null);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  testWidgets('anchors the iPad share sheet to the share button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: ShareCardDialog(
            glyph: 'אָב',
            isHebrew: true,
            headline: 'Father',
            line: 'A short example',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    // Image capture, the temp file write and the share channel call each need
    // the real event loop, and each continuation needs a pump. Alternate the
    // two until the plugin has been called.
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!shareRequested.isCompleted && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(shareRequested.isCompleted, isTrue, reason: 'share was not called');
    expect(temporaryDirectoryRequested, isTrue);
    expect(shareArguments, isNotNull);
    expect(shareArguments!['paths'], hasLength(1));

    // The popover origin is the share button's rectangle, not the window's.
    final buttonRect = tester.getRect(find.byType(FilledButton));
    expect(shareArguments!['originX'], buttonRect.left);
    expect(shareArguments!['originY'], buttonRect.top);
    expect(shareArguments!['originWidth'], buttonRect.width);
    expect(shareArguments!['originHeight'], buttonRect.height);
    expect(buttonRect.width, greaterThan(0));
    expect(buttonRect.height, greaterThan(0));
    expect(tempDir.listSync().whereType<File>(), hasLength(1));
  });
}
