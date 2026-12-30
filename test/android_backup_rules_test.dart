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

  test('Auto Backup includes only user_data.db allowlist entries', () {
    expect(backup, contains('<include domain="database" path="user_data.db"'));
    for (final suffix in ['-journal', '-wal', '-shm']) {
      expect(
        backup,
        contains('<include domain="database" path="user_data.db$suffix"'),
      );
    }
    // Allowlist mode already excludes FlutterSharedPreferences.xml by omission.
    expect(backup, isNot(contains('<include domain="sharedpref"')));
    expect(
      RegExp(r'<include\s+domain="([^"]+)"\s+path="([^"]+)"').allMatches(backup),
      everyElement(
        predicate<RegExpMatch>((m) {
          return m.group(1) == 'database' &&
              m.group(2)!.startsWith('user_data.db');
        }),
      ),
    );
    // Excludes are only valid for paths inside the included set; with the
    // allowlist covering everything needed there should be none at all.
    expect(backup, isNot(contains(RegExp(r'<exclude\s'))));
  });

  test('Android 12 rules apply the same policy to backup and transfer', () {
    for (final section in ['cloud-backup', 'device-transfer']) {
      final start = extraction.indexOf('<$section>');
      expect(start, greaterThanOrEqualTo(0), reason: 'missing $section');
      final end = extraction.indexOf('</$section>', start);
      final block = extraction.substring(start, end);
      expect(block, contains('<include domain="database" path="user_data.db"'));
      for (final suffix in ['-journal', '-wal', '-shm']) {
        expect(
          block,
          contains('<include domain="database" path="user_data.db$suffix"'),
        );
      }
      // Allowlist mode excludes FlutterSharedPreferences.xml by omission.
      expect(block, isNot(contains('<include domain="sharedpref"')));
      expect(
        RegExp(r'<include\s+domain="([^"]+)"\s+path="([^"]+)"').allMatches(block),
        everyElement(
          predicate<RegExpMatch>((m) {
            return m.group(1) == 'database' &&
                m.group(2)!.startsWith('user_data.db');
          }),
        ),
      );
      expect(block, isNot(contains(RegExp(r'<exclude\s'))));
    }
  });

}
