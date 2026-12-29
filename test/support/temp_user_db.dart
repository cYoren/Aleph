import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Directory? _tempDir;

/// Points UserDatabaseHelper at a fresh temporary database for one test.
Future<void> setUpTempUserDatabase() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await UserDatabaseHelper.instance.close();
  _tempDir = await Directory.systemTemp.createTemp('aleph-user-db-');
  UserDatabaseHelper.debugDatabasePathOverride =
      '${_tempDir!.path}/user_data.db';
}

Future<void> tearDownTempUserDatabase() async {
  await UserDatabaseHelper.instance.close();
  UserDatabaseHelper.debugDatabasePathOverride = null;
  if (_tempDir != null && await _tempDir!.exists()) {
    await _tempDir!.delete(recursive: true);
  }
  _tempDir = null;
}
