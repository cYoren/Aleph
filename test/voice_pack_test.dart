import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:original_bible/features/audio/embedded_voices.dart';
import 'package:original_bible/features/audio/recitation_provider.dart';
import 'package:original_bible/features/audio/recitation_service.dart';
import 'package:original_bible/features/audio/voice_pack.dart';
import 'package:original_bible/features/audio/widgets/voice_pack_control.dart';
import 'package:original_bible/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final calls = <String>[];
  final files = [
    for (final (i, f) in greekVoiceFiles.indexed)
      (asset: f.asset, bytes: 2, sha256: sha256.convert([i, i]).toString()),
  ];
  late Directory root;
  late Directory base;
  late Directory stage;
  late GreekVoicePack pack;
  late http.Client Function() client;
  late int requests;

  GreekVoicePack manager() => GreekVoicePack(
    directory: () async => root,
    clientFactory: () => client(),
    files: files,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'isLanguageAvailable' ? true : 1;
        });
    root = await Directory.systemTemp.createTemp('aleph-voice-');
    base = Directory('${root.path}/voices/${kEmbeddedGreekVoice.id}');
    stage = Directory('${base.path}.part');
    requests = 0;
    client = () => MockClient((r) async {
      requests++;
      expect(r.url.host, 'raw.githubusercontent.com');
      expect(r.url.path, matches(r'/cYoren/Aleph/[a-f0-9]{40}/assets/voices/'));
      expect(base.existsSync(), isFalse);
      final i = files.indexWhere((f) => r.url.path.endsWith(f.asset));
      return http.Response.bytes([i, i], 200);
    });
    pack = manager();
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  test('only publishes a full verified pack and reuses it offline', () async {
    final progress = <int>[];
    pack.addListener(() {
      if (pack.status == PackStatus.downloading) progress.add(pack.received);
      if (pack.status == PackStatus.verifying) {
        expect(base.existsSync(), isFalse);
      }
    });
    await Future.wait([pack.download(), pack.download()]);
    expect(requests, 3);
    expect(progress, [0, 2, 4, 6]);
    expect(pack.status, PackStatus.installed);
    expect(pack.installedBytes, 6);
    expect(stage.existsSync(), isFalse);
    final paths = (await pack.paths(kEmbeddedGreekVoice))!;
    expect(File(paths.model).readAsBytesSync(), [0, 0]);
    expect(File(paths.tokens).readAsBytesSync(), [1, 1]);
    expect(File(paths.lexicon).readAsBytesSync(), [2, 2]);
    File('${base.path}/.version').writeAsStringSync('4');
    final upgrade = manager();
    await upgrade.download();
    expect(upgrade.installedBytes, 7);
    expect(requests, 3);
    await upgrade.delete();
    expect(upgrade.status, PackStatus.absent);
    expect(await upgrade.paths(kEmbeddedGreekVoice), isNull);
    expect(base.existsSync(), isFalse);
  });

  test('rejects corrupt bytes of the right size, then retries', () async {
    final good = client;
    client = () => MockClient((_) async => http.Response.bytes([0, 0], 200));
    await pack.download();
    expect(pack.error, PackError.integrity);
    expect(base.existsSync() || stage.existsSync(), isFalse);
    client = good;
    await pack.download();
    expect(pack.status, PackStatus.installed);
    final paths = (await pack.paths(kEmbeddedGreekVoice))!;
    File(paths.model).writeAsBytesSync([9, 9]);
    final nextLaunch = manager();
    expect(await nextLaunch.paths(kEmbeddedGreekVoice), isNull);
    expect(nextLaunch.error, PackError.integrity);
    expect(base.existsSync(), isFalse);
  });

  test(
    'reclaims interrupted installs and rejects truncated or oversized streams',
    () async {
      stage.createSync(recursive: true);
      File('${stage.path}/model.part').writeAsStringSync('stale');
      await pack.inspect();
      expect(stage.existsSync(), isFalse);
      for (final body in [
        [0],
        [0, 0, 0],
      ]) {
        client = () => MockClient.streaming(
          (_, _) async => http.StreamedResponse(Stream.value(body), 200),
        );
        await pack.download();
        expect(pack.error, PackError.integrity);
        expect(stage.existsSync() || base.existsSync(), isFalse);
      }
    },
  );

  test(
    'cancels mid-file, aborts the request and removes the partial',
    () async {
      final started = Completer<void>();
      client = () => MockClient.streaming((request, _) async {
        Stream<List<int>> body() async* {
          yield [0];
          started.complete();
          await (request as http.Abortable).abortTrigger!;
          throw http.RequestAbortedException();
        }

        return http.StreamedResponse(body(), 200);
      });
      final download = pack.download();
      await started.future;
      expect(stage.listSync().single.path, endsWith('.part'));
      pack.cancel();
      await download;
      expect(pack.status, PackStatus.absent);
      expect(stage.existsSync() || base.existsSync(), isFalse);
    },
  );

  test('uses flutter_tts before download, offline and after removal', () async {
    final service = RecitationService(
      voicePack: pack,
      enableEmbeddedVoices: true,
    );
    addTearDown(service.dispose);
    Future<void> device() async {
      expect(await service.availabilityFor('el-GR'), VoiceAvailability.ready);
      await service.configure(languageCode: 'el-GR', rate: 1);
      expect(calls, contains('setLanguage'));
    }

    await device();
    expect(requests, 0);
    final good = client;
    client = () =>
        MockClient((_) async => throw const SocketException('offline'));
    await pack.download();
    expect(pack.error, PackError.connection);
    expect(stage.existsSync(), isFalse);
    await device();
    client = good;
    await pack.download();
    await pack.delete();
    await device();
    expect(requests, 3);
  });

  testWidgets(
    'Settings shows the download, exact installed size and delete action',
    (tester) async {
      final service = RecitationService(
        voicePack: pack,
        enableEmbeddedVoices: true,
      );
      addTearDown(service.dispose);
      await tester.runAsync(pack.inspect);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [recitationServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: VoicePackControl()),
          ),
        ),
      );
      expect(find.text('Download voice'), findsOneWidget);
      await tester.runAsync(pack.download);
      await tester.pumpAndSettle();
      expect(find.textContaining('6 bytes'), findsOneWidget);
      expect(find.text('Delete voice'), findsOneWidget);
      await tester.runAsync(pack.delete);
      await tester.pumpAndSettle();
      expect(find.text('Download voice'), findsOneWidget);
    },
  );
}
