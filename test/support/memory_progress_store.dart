import 'package:original_bible/data/database/reader_progress.dart';

class MemoryProgressStore extends ReaderProgressStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<String?> readOrThrow(String key) async => values[key];

  @override
  Future<bool> write(String key, String value) async {
    values[key] = value;
    return true;
  }
}
