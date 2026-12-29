import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:original_bible/features/audio/voice_pack.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/features/audio/embedded_voices.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('voice stays out of the bundle and both reading fonts load', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    expect(
      manifest.listAssets().where((a) => a.startsWith('assets/voices/')),
      isEmpty,
    );
    final fonts =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final (family, file) in [
      ('EzraSIL', 'EzraSIL.ttf'),
      ('Gentium', 'Gentium-Regular.ttf'),
    ]) {
      final asset = 'assets/fonts/$file';
      final font = fonts.singleWhere((f) => f['family'] == family);
      expect(font['fonts'].single['asset'], asset);
      expect(
        (await rootBundle.load(asset)).lengthInBytes,
        File(asset).lengthSync(),
      );
    }
  });

  test('download pins match the verified sherpa and corpus files', () async {
    for (final item in greekVoiceFiles) {
      final source = File(item.asset);
      expect(await source.length(), item.bytes);
      expect(
        (await sha256.bind(source.openRead()).first).toString(),
        item.sha256,
      );
    }
  });

  group('embedded voice registry', () {
    test('offers a Greek voice and no Hebrew voice', () {
      expect(kEmbeddedVoices.containsKey('el-GR'), isTrue);
      expect(kEmbeddedVoices.containsKey('he-IL'), isFalse);

      final greek = embeddedVoiceFor(isHebrew: false);
      expect(greek, isNotNull);
      expect(greek!.languageCode, 'el-GR');
      expect(greek.isHebrew, isFalse);

      expect(embeddedVoiceFor(isHebrew: true), isNull);
    });

    test('asset paths are rooted at the voice id', () {
      for (final voice in kEmbeddedVoices.values) {
        final prefix = 'assets/voices/${voice.id}/';
        expect(voice.modelAsset.startsWith(prefix), isTrue);
        expect(voice.tokensAsset.startsWith(prefix), isTrue);
        expect(voice.lexiconAsset.startsWith(prefix), isTrue);
        expect(voice.modelAsset.endsWith('.onnx'), isTrue);
        expect(voice.sampleRate, greaterThan(0));
      }
    });

    test('every voice records its license and attribution', () {
      for (final voice in kEmbeddedVoices.values) {
        expect(voice.license.trim(), isNotEmpty);
        expect(voice.attribution.trim(), isNotEmpty);
      }
    });

    test('the Hebrew gap is explained, not silently empty', () {
      expect(kHebrewEmbeddedVoiceUnavailableReason.trim(), isNotEmpty);
      expect(
        kHebrewEmbeddedVoiceUnavailableReason.toLowerCase(),
        contains('device voice'),
      );
    });
  });
}
