/// Covers how [RecitationService] decides an utterance is over.
///
/// These drive the real `flutter_tts` plugin against a stand-in for the native
/// side, because the bug they guard against lives exactly in the gap between
/// the two: the engine has more ways to finish an utterance than it has ways
/// to answer the `speak` call that started it.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:original_bible/features/audio/recitation_provider.dart';
import 'package:original_bible/features/audio/recitation_service.dart';

const MethodChannel _channel = MethodChannel('flutter_tts');

/// Stands in for the speech engine on the far side of the plugin channel.
class _FakeEngine {
  _FakeEngine() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call.method);
          if (call.method == 'getVoices') return voices;
          if (call.method == 'setVoice') selected = call.arguments;
          if (call.method == 'setSpeechRate') rate = call.arguments;
          if (call.method == 'speak') {
            // Never answered: with awaitSpeakCompletion the real engine holds
            // this call open until the utterance ends, and when the utterance
            // fails it never answers at all.
            return speakReply;
          }
          if (call.method == 'isLanguageAvailable') return languageAvailable;
          return 1;
        });
  }

  final List<String> calls = [];
  final voices = [
    {'name': 'old-hebrew-tag', 'locale': 'iw_IL'},
    {'name': 'cloud', 'locale': 'he-IL', 'network_required': '1'},
    {'name': 'missing', 'locale': 'he-IL', 'features': 'notInstalled'},
    {'name': 'greek', 'locale': 'el-GR', 'identifier': 'el-id'},
  ];
  dynamic selected;
  dynamic rate;

  /// Non-null only when the engine refuses the text up front.
  Object? speakReply;

  bool languageAvailable = true;

  /// Delivers one of the plugin's native-to-Dart callbacks.
  Future<void> report(String event, [Object? arguments]) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(MethodCall(event, arguments)),
          (_) {},
        );
  }

  void dispose() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  }
}

/// Puts the service in the state it is in mid-chapter: configured, handlers
/// installed, ready to be handed a verse.
Future<RecitationService> _configuredService() async {
  final service = RecitationService();
  await service.configure(languageCode: 'he-IL', rate: 0.5);
  return service;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeEngine engine;

  setUp(() => engine = _FakeEngine());
  tearDown(() => engine.dispose());

  test(
    'offers local voices only and restores both choices and speed for words',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = RecitationService();
      final hebrew = (await first.installedVoices('he-IL')).single;
      final greek = (await first.installedVoices('el-GR')).single;
      expect(hebrew.name, 'old-hebrew-tag');
      expect(greek.identifier, 'el-id');
      await first.selectVoice('he-IL', hebrew);
      await first.selectVoice('el-GR', greek);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('recitationRate', 0.6);
      final second = RecitationService();
      final player = RecitationNotifier(second);
      addTearDown(player.dispose);
      await player.restorePreferences();
      for (final isHebrew in [true, false]) {
        final word = player.speakWord(
          isHebrew ? 'שָׁלוֹם' : 'ἀγάπη',
          isHebrew: isHebrew,
        );
        await Future<void>.delayed(Duration.zero);
        expect(engine.selected, isHebrew ? hebrew.arguments : greek.arguments);
        expect(engine.rate, closeTo(0.3, 0.0001));
        await engine.report('speak.onComplete');
        expect(await word, isTrue);
      }
      await second.selectVoice('el-GR', null);
      expect(prefs.getString('voice:el-GR'), isNull);
      expect(second.selectedVoice('he-IL'), hebrew.id);
    },
  );

  test('an utterance that finishes normally reports success', () async {
    final service = await _configuredService();

    final spoken = service.speak('בְּרֵאשִׁית');
    await engine.report('speak.onComplete');

    expect(await spoken, isTrue);
  });

  test('an utterance the engine fails ends the wait rather than hanging', () async {
    final service = await _configuredService();

    // The regression: Android's TextToSpeech reports a failed utterance through
    // this callback and leaves the `speak` call unanswered forever. A service
    // that waited on `speak` alone would never reach the next verse, leaving the
    // transport bar claiming to play a chapter in silence.
    final spoken = service.speak('בְּרֵאשִׁית');
    await engine.report('speak.onError', 'Error from TextToSpeech (speak) - 5');

    expect(await spoken, isFalse);
  });

  test('a cancelled utterance ends the wait', () async {
    final service = await _configuredService();

    final spoken = service.speak('בְּרֵאשִׁית');
    await engine.report('speak.onCancel');

    expect(await spoken, isFalse);
  });

  test('text the engine refuses outright reports failure', () async {
    engine.speakReply = 0;
    final service = await _configuredService();

    // No callback follows a refusal — there is no utterance to report on — so
    // the reply to `speak` is the only signal there will ever be.
    expect(await service.speak('בְּרֵאשִׁית'), isFalse);
  });

  test('stopping releases a verse that had not started sounding', () async {
    final service = await _configuredService();

    final spoken = service.speak('בְּרֵאשִׁית');
    await service.stop();

    expect(await spoken, isFalse);
  });

  test('empty text is not handed to the engine', () async {
    final service = await _configuredService();
    engine.calls.clear();

    expect(await service.speak('   '), isTrue);
    expect(engine.calls, isEmpty);
  });

  group('speech rate', () {
    test('1.0 is an ordinary pace on both platforms', () {
      expect(platformSpeechRate(1.0, isAndroid: true), 0.5);
      expect(platformSpeechRate(1.0, isAndroid: false), 0.5);
    });

    test('native Android multiplier matches every selected pace after flutter_tts conversion', () {
      for (final rate in kRecitationRates) {
        expect(platformSpeechRate(rate, isAndroid: true) * 2, rate);
      }
    });

    test('every offered rate stays within each platform range', () {
      for (final rate in kRecitationRates) {
        expect(platformSpeechRate(rate, isAndroid: true), greaterThan(0));
        final ios = platformSpeechRate(rate, isAndroid: false);
        expect(ios, inInclusiveRange(0.0, 1.0));
      }
    });
  });

  test('a missing voice is re-probed, so installing one takes effect', () async {
    final service = await _configuredService();

    engine.languageAvailable = false;
    expect(
      await service.availabilityFor('he-IL'),
      VoiceAvailability.voiceMissing,
    );

    // The user goes to the system settings, installs the voice, and comes back
    // without restarting the app.
    engine.languageAvailable = true;
    expect(await service.availabilityFor('he-IL'), VoiceAvailability.ready);
  });

  group('device voice for single words', () {
    test(
      'reports the device voice even when it was never configured',
      () async {
        final service = await _configuredService();

        expect(await service.hasDeviceVoice('el-GR'), isTrue);
      },
    );

    test('reports no device voice when the engine has none', () async {
      final service = await _configuredService();
      engine.languageAvailable = false;

      expect(await service.hasDeviceVoice('el-GR'), isFalse);
    });

    test('configure(preferDevice: true) does not prepare the bundled voice', () async {
      final service = await _configuredService();
      engine.calls.clear();

      await service.configure(
        languageCode: 'el-GR',
        rate: 1.0,
        preferDevice: true,
      );

      // The device path is what gets configured: the plugin is told a language.
      // A bundled voice would have skipped this call entirely.
      expect(engine.calls, contains('setLanguage'));
    });
  });
}
