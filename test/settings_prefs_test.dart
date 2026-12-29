import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/core/settings_prefs.dart';

void main() {
  test('every preference read by SettingsNotifier is validated at startup', () {
    final source = File(
      'lib/features/settings/settings_provider.dart',
    ).readAsStringSync();
    final reads = RegExp(
      r"prefs\.get(?:Int|Double|String|Bool)\('([^']+)'\)",
    ).allMatches(source).map((m) => m.group(1)!);
    for (final key in reads) {
      if (key.startsWith('verse:')) continue;
      expect(
        kSettingsPreferenceTypes.containsKey(key),
        isTrue,
        reason: 'settings key "$key" is missing from kSettingsPreferenceTypes',
      );
    }
  });
}
