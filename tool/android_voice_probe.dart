/// Android-only diagnostic entrypoint. Build with `flutter build apk --debug
/// -t tool/android_voice_probe.dart`. Writes only public verse samples into
/// the app's cache. Never reads private study material or changes preferences.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:original_bible/features/audio/embedded_tts_engine.dart';
import 'package:original_bible/features/audio/embedded_voices.dart';
import 'package:original_bible/features/audio/recitation_provider.dart';
import 'package:original_bible/features/audio/recitation_service.dart';
import 'package:original_bible/features/audio/recitation_text.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid) throw UnsupportedError('Android only');
  final progress = ValueNotifier('Preparing voice samples…');
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: ValueListenableBuilder(
          valueListenable: progress,
          builder: (_, value, _) => Text(value),
        ),
      ),
    ),
  );
  final dir = Directory('${(await getTemporaryDirectory()).path}/voice-probe');
  await dir.create(recursive: true);
  final tts = FlutterTts();
  final service = RecitationService(tts: tts);
  final embedded = EmbeddedTtsEngine(provision: service.voicePack.paths);
  try {
    await tts.awaitSynthCompletion(true);
    for (final hebrew in [true, false]) {
      final tag = voiceLanguageFor(isHebrew: hebrew);
      final passage = prepareForSpeech(
        sampleVerse(isHebrew: hebrew),
        isHebrew: hebrew,
      );
      final word = prepareForSpeech(
        sampleWord(isHebrew: hebrew),
        isHebrew: hebrew,
      );
      final voices = await service.installedVoices(tag);
      if (voices.isEmpty) throw StateError('No local $tag voices');
      await service.configure(
        languageCode: tag,
        rate: kDefaultRecitationRate,
        preferDevice: true,
      );
      for (final (index, voice) in voices.indexed) {
        if (await tts.setVoice(voice.arguments) != 1) {
          throw StateError(voice.name);
        }
        for (final (label, text) in [('word', word), ('verse', passage)]) {
          final name = '$tag-${index + 1}-$label';
          progress.value = name;
          final file = File('${dir.path}/$name.wav');
          if (await file.exists()) await file.delete();
          final result = await tts
              .synthesizeToFile(text, file.path, true)
              .timeout(const Duration(seconds: 30));
          if (result != 1 || await file.length() <= 44) throw StateError(name);
          debugPrint(
            'voice-probe $name ${voice.name} ${await file.length()} bytes',
          );
        }
      }
      if (!hebrew) {
        await service.voicePack.download();
        if (!await embedded.prepare(kEmbeddedGreekVoice)) {
          throw StateError('Greek model unavailable');
        }
        final audio = await embedded.synthesize(
          passage,
          speed: kDefaultRecitationRate,
        );
        if (audio == null) throw StateError('Empty Greek synthesis');
        await File('${dir.path}/el-bundled-verse.wav')
            .writeAsBytes(audio.toWav());
      }
    }
    progress.value = 'Samples ready';
    debugPrint('voice-probe complete');
  } catch (e) {
    progress.value = 'Failed: $e';
    rethrow;
  } finally {
    service.dispose();
    embedded.dispose();
  }
}
