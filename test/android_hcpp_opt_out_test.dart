/// HCPP's Android 14+ SurfaceControl/AHB swapchain crashes the Impeller Vulkan
/// teardown in the Mali driver while a present-completion callback is pending
/// (flutter/flutter#187140, flutter/flutter#197004). The engine fix
/// (flutter/flutter#197325) is not in the Flutter 3.50.x stable engine yet, and
/// Aleph uses no Android platform views, so the manifest opts out explicitly
/// instead of relying on the build tool's channel default.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('manifest disables HCPP for every build variant', () {
    final entries = RegExp(
      r'<meta-data\b[^>]*android:name="io\.flutter\.embedding\.android\.EnableHcpp"[^>]*/>',
    ).allMatches(manifest).toList();

    expect(entries, hasLength(1));
    expect(entries.single.group(0), contains('android:value="false"'));
  });
}
