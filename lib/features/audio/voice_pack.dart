import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'embedded_voices.dart';

class VoicePaths {
  const VoicePaths(this.model, this.tokens, this.lexicon);
  final String model;
  final String tokens;
  final String lexicon;
}

typedef VoiceFile = ({String asset, int bytes, String sha256});

// These are the converted sherpa model and its matching frontend, not the
// similarly named original Piper model. Never follow a moving branch.
const _source =
    'https://raw.githubusercontent.com/cYoren/Aleph/'
    'ff369ecfb664dfc85212578ba9fd3bb5464230f1/';
final greekVoiceFiles = <VoiceFile>[
  (
    asset: kEmbeddedGreekVoice.modelAsset,
    bytes: 63052450,
    sha256: '7824cd5c9912e8aab9fce653f7af9d609c4e2e1d6e4c81d823699afa6d1b1537',
  ),
  (
    asset: kEmbeddedGreekVoice.tokensAsset,
    bytes: 763,
    sha256: '42d1a69ed2b91a51928a711aa228ed9f3dc021c6d359a3e9c4f37eb1d20f80bd',
  ),
  (
    asset: kEmbeddedGreekVoice.lexiconAsset,
    bytes: 1188601,
    sha256: '8533f3a33a3ea8fb35f30dbb5d41a70475caee1af71a9c8af778e9dd46464a9f',
  ),
];

enum PackStatus {
  checking,
  absent,
  downloading,
  verifying,
  installed,
  deleting,
  failed,
}

enum PackError { connection, integrity, storage }

/// A single manager belongs to the recitation service. Playback never starts
/// a transfer, and never waits for a transfer already in progress.
class GreekVoicePack extends ChangeNotifier {
  GreekVoicePack({
    this.directory = getApplicationSupportDirectory,
    this.clientFactory = http.Client.new,
    List<VoiceFile>? files,
  }) : files = List.unmodifiable(files ?? greekVoiceFiles);

  final Future<Directory> Function() directory;
  final http.Client Function() clientFactory;
  final List<VoiceFile> files;
  int get totalBytes => files.fold(0, (sum, f) => sum + f.bytes);
  PackStatus status = PackStatus.checking;
  PackError? error;
  int received = 0;
  int installedBytes = 0;
  Future<void>? _inspection;
  Completer<void>? _abort;
  Directory? _base;
  bool _disposed = false;

  void _set(PackStatus next, [PackError? problem]) {
    status = next;
    error = problem;
    if (!_disposed) notifyListeners();
  }

  Future<Directory> _location() async => _base ??= Directory(
    p.join((await directory()).path, 'voices', kEmbeddedGreekVoice.id),
  );

  static File _file(Directory dir, VoiceFile item) =>
      File(p.join(dir.path, p.basename(item.asset)));

  static Future<void> _clean(Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  // Hash the actual files off the UI thread, including on upgrade from the
  // old asset cache. The old .version stamp alone is not proof of integrity.
  static Future<bool> _verify(String path, List<VoiceFile> items) =>
      Isolate.run(() async {
        for (final item in items) {
          final file = _file(Directory(path), item);
          if (!await file.exists() ||
              await file.length() != item.bytes ||
              (await sha256.bind(file.openRead()).first).toString() !=
                  item.sha256) {
            return false;
          }
        }
        return true;
      });

  Future<void> inspect() => _inspection ??= _inspect();

  Future<void> _inspect() async {
    try {
      final base = await _location();
      await _clean(Directory('${base.path}.part'));
      if (!await base.exists()) {
        _set(PackStatus.absent);
      } else if (await _verify(base.path, files)) {
        installedBytes = await base
            .list(recursive: true, followLinks: false)
            .where((f) => f is File)
            .asyncMap((f) => (f as File).length())
            .fold<int>(0, (sum, length) => sum + length);
        _set(PackStatus.installed);
      } else {
        await _clean(base);
        _set(PackStatus.failed, PackError.integrity);
      }
    } catch (_) {
      _set(PackStatus.failed, PackError.storage);
    }
  }

  Future<VoicePaths?> paths(EmbeddedVoice voice) async {
    if (voice.id != kEmbeddedGreekVoice.id) return null;
    await inspect();
    if (status != PackStatus.installed) return null;
    String local(String asset) => p.join(_base!.path, p.basename(asset));
    return VoicePaths(
      local(voice.modelAsset),
      local(voice.tokensAsset),
      local(voice.lexiconAsset),
    );
  }

  void cancel() {
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  Future<void> download() async {
    await inspect();
    if (_disposed ||
        _abort != null ||
        (status != PackStatus.absent && status != PackStatus.failed)) {
      return;
    }
    final abort = _abort = Completer<void>();
    received = 0;
    _set(PackStatus.downloading);
    Directory? stage;
    http.Client? client;
    PackError? problem;
    var installed = false;
    try {
      final base = await _location();
      stage = Directory('${base.path}.part');
      await _clean(stage);
      await stage.create(recursive: true);
      client = clientFactory();
      for (final item in files) {
        if (abort.isCompleted) return;
        await _fetch(client, stage, item, abort);
      }
      if (abort.isCompleted) return;
      _set(PackStatus.verifying);
      if (!await _verify(stage.path, files)) throw PackError.integrity;
      if (abort.isCompleted) return;
      // Only an invalid old cache can be present here. Publish all three
      // files with a single same-directory rename.
      await _clean(base);
      if (abort.isCompleted) return;
      await stage.rename(base.path);
      installedBytes = totalBytes;
      installed = true;
    } on PackError catch (e) {
      problem = e;
    } on FileSystemException {
      problem = PackError.storage;
    } catch (_) {
      problem = PackError.connection;
    } finally {
      client?.close();
      if (!installed && stage != null) {
        try {
          await _clean(stage);
        } on FileSystemException {
          problem = PackError.storage;
        }
      }
      _abort = null;
      if (installed) {
        _set(PackStatus.installed);
      } else if (abort.isCompleted && problem != PackError.storage) {
        _set(PackStatus.absent);
      } else {
        _set(PackStatus.failed, problem ?? PackError.connection);
      }
    }
  }

  Future<void> _fetch(
    http.Client client,
    Directory stage,
    VoiceFile item,
    Completer<void> abort,
  ) async {
    const timeout = Duration(seconds: 30);
    final request =
        http.AbortableRequest(
            'GET',
            Uri.parse('$_source${item.asset}'),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers[HttpHeaders.acceptEncodingHeader] = 'identity';
    final response = await client.send(request).timeout(timeout);
    if (response.statusCode != HttpStatus.ok) throw PackError.connection;
    if (response.contentLength != null &&
        response.contentLength != item.bytes) {
      throw PackError.integrity;
    }
    final target = _file(stage, item);
    final partial = File('${target.path}.part');
    final output = await partial.open(mode: FileMode.write);
    var written = 0;
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        if (abort.isCompleted) return;
        written += chunk.length;
        if (written > item.bytes) throw PackError.integrity;
        await output.writeFrom(chunk);
        final before = received * 100 ~/ totalBytes;
        received += chunk.length;
        if (received * 100 ~/ totalBytes != before) {
          _set(PackStatus.downloading);
        }
      }
      if (written != item.bytes) throw PackError.integrity;
      await output.flush();
    } finally {
      await output.close();
    }
    await partial.rename(target.path);
  }

  Future<void> delete() async {
    await inspect();
    if (status != PackStatus.installed) return;
    _set(PackStatus.deleting);
    try {
      // Unpublish before recursively removing the files.
      final base = await _location();
      final trash = await base.rename('${base.path}.part');
      installedBytes = 0;
      await _clean(trash);
      _set(PackStatus.absent);
    } catch (_) {
      _set(
        installedBytes == 0 ? PackStatus.failed : PackStatus.installed,
        PackError.storage,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
