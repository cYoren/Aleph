/// Publishing workflows fail loudly when signing, the AI proxy, the version
/// match or the tests are missing.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final release = File('.github/workflows/release.yml').readAsStringSync();
  final androidProduction = File(
    '.github/workflows/android-production.yml',
  ).readAsStringSync();
  final ios = File('.github/workflows/ios-testflight.yml').readAsStringSync();
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();
  final fdroid = File(
    'android/fdroid/com.originalbible.original_bible.yml',
  ).readAsStringSync();

  test('tag release checks version, signing, proxy and runs the release gates',
      () {
    expect(release, contains('tags:'));
    expect(release, contains("- 'v*'"));
    expect(release, contains('./scripts/check_release_tag.sh'));
    expect(release, contains('ANDROID_KEYSTORE_BASE64 is missing'));
    expect(release, contains('ANDROID_KEY_PROPERTIES is missing'));
    expect(release, contains('ALEPH_AI_PROXY variable is missing'));
    expect(release, contains('release_preflight.sh --skip-sim --allow-no-sim'));
    expect(
      release,
      contains('--dart-define=ALEPH_AI_PROXY="\${ALEPH_AI_PROXY}"'),
    );
    expect('flutter build apk'.allMatches(release), hasLength(1));
    expect(release, contains("ALEPH_REQUIRE_SIGNING: 'true'"));
    expect(release, isNot(contains('Configure Android Keystore (Optional)')));
    expect(release, isNot(contains('ALEPH_AI_PROXY="\${ALEPH_AI_PROXY:-}"')));
  });

  test('Android production requires proxy and signing and runs the gates', () {
    expect(androidProduction, contains('workflow_dispatch:'));
    expect(androidProduction, contains('ALEPH_AI_PROXY variable is missing'));
    expect(androidProduction, contains('Android key.properties is missing'));
    expect(androidProduction, contains('release_preflight.sh --skip-sim --allow-no-sim'));
    expect(
      androidProduction,
      contains('--dart-define=ALEPH_AI_PROXY="\${ALEPH_AI_PROXY}"'),
    );
    expect(androidProduction, contains("ALEPH_REQUIRE_SIGNING: 'true'"));
    expect(androidProduction, isNot(contains('--skip_upload_metadata true')));
  });

  test('iOS TestFlight requires proxy and signing and runs tests', () {
    expect(ios, contains('workflow_dispatch:'));
    expect(ios, contains('Require release signing and AI proxy'));
    expect(ios, contains('ALEPH_AI_PROXY'));
    expect(ios, contains('release_preflight.sh --skip-sim --allow-no-sim'));
    expect(ios, contains('--dart-define=ALEPH_AI_PROXY="\${ALEPH_AI_PROXY}"'));
    expect(ios, isNot(contains('ALEPH_AI_PROXY="\${ALEPH_AI_PROXY:-}"')));
  });

  test('a release build refuses the debug signing fallback when required', () {
    expect(gradle, contains('ALEPH_REQUIRE_SIGNING'));
    expect(gradle, contains('providers.environmentVariable'));
    expect(gradle, contains('GradleException'));
    expect(gradle, contains('Release signing is required'));
  });

  test('F-Droid recipe is pinned to the release tag and matches store steps',
      () {
    expect(
      fdroid,
      contains('commit: 4f8cafde623a6c3097b83a820e026c79f461bc87'),
    );
    expect(fdroid, isNot(contains('apply_gloss_translations')));
    expect(fdroid, contains('- Tracking'));
    expect(fdroid, contains('- NonFreeNet'));
  });

  test('check_release_tag.sh accepts the matching tag and rejects a mismatch',
      () async {
    final ok = await Process.run('./scripts/check_release_tag.sh', ['v1.0.10']);
    expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
    final bad = await Process.run('./scripts/check_release_tag.sh', ['v1.0.8']);
    expect(bad.exitCode, isNot(0));
  });
}
