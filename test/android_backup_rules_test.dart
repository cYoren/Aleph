/// Backup keeps the learning progress and leaves consent and identifiers out.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();
  final backup = File(
    'android/app/src/main/res/xml/backup_rules.xml',
  ).readAsStringSync();
  final extraction = File(
    'android/app/src/main/res/xml/data_extraction_rules.xml',
  ).readAsStringSync();

  test('manifest points at both backup rule files', () {
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });

  test('Auto Backup keeps user_data.db and excludes shared preferences', () {
    expect(backup, contains('<include domain="database" path="user_data.db"'));
    expect(
      backup,
      contains('<exclude domain="sharedpref" path="FlutterSharedPreferences.xml"'),
    );
    expect(backup, isNot(contains('<include domain="sharedpref"')));
  });

  test('Android 12 rules apply the same policy to backup and transfer', () {
    for (final section in ['cloud-backup', 'device-transfer']) {
      final start = extraction.indexOf('<$section>');
      expect(start, greaterThanOrEqualTo(0), reason: 'missing $section');
      final end = extraction.indexOf('</$section>', start);
      final block = extraction.substring(start, end);
      expect(block, contains('<include domain="database" path="user_data.db"'));
      expect(
        block,
        contains('<exclude domain="sharedpref" path="FlutterSharedPreferences.xml"'),
      );
      expect(block, isNot(contains('<include domain="sharedpref"')));
    }
  });
  test('iOS and macOS AppDelegates exclude the preferences plist from backup',
      () {
    for (final path in [
      'ios/Runner/AppDelegate.swift',
      'macos/Runner/AppDelegate.swift',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, contains('isExcludedFromBackup = true'));
      expect(source, contains('Preferences/'));
      expect(source, contains('didChangeNotification'));
    }
  });

}
