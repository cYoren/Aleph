/// Typed keys read by `SettingsNotifier._loadSettings`.
///
/// Shared with the startup Sentry consent check so a corrupt preference fails
/// closed everywhere instead of letting crash reporting start on a load that
/// Settings itself will reject.
library;

import 'package:shared_preferences/shared_preferences.dart';

enum SettingsPrefType { intValue, doubleValue, stringValue, boolValue }

const Map<String, SettingsPrefType> kSettingsPreferenceTypes = {
  'themeMode': SettingsPrefType.intValue,
  'fontSize': SettingsPrefType.doubleValue,
  'translation': SettingsPrefType.stringValue,
  'lastReadBook': SettingsPrefType.stringValue,
  'lastReadChapter': SettingsPrefType.intValue,
  'readingPosition': SettingsPrefType.stringValue,
  'showPronunciation': SettingsPrefType.boolValue,
  'appLanguage': SettingsPrefType.stringValue,
  'hasCompletedOnboarding': SettingsPrefType.boolValue,
  'learningModeEnabled': SettingsPrefType.boolValue,
  'readerModeEnabled': SettingsPrefType.boolValue,
  'hebrewTextDisplay': SettingsPrefType.stringValue,
  'showSenseUnits': SettingsPrefType.boolValue,
  'tradition': SettingsPrefType.stringValue,
  'showWordConnections': SettingsPrefType.boolValue,
  'hasSeenReadingHint': SettingsPrefType.boolValue,
  'aiExplainEnabled': SettingsPrefType.boolValue,
  'aiProUnlocked': SettingsPrefType.boolValue,
  'aiExplainUsedToday': SettingsPrefType.intValue,
  'aiExplainUsageDay': SettingsPrefType.stringValue,
  'aiExplainQuota': SettingsPrefType.stringValue,
  'crashReportingEnabled': SettingsPrefType.boolValue,
  'hasManuallySelectedTranslation': SettingsPrefType.boolValue,
};

bool settingsPreferencesReadable(SharedPreferences prefs) {
  try {
    for (final entry in kSettingsPreferenceTypes.entries) {
      switch (entry.value) {
        case SettingsPrefType.intValue:
          prefs.getInt(entry.key);
        case SettingsPrefType.doubleValue:
          prefs.getDouble(entry.key);
        case SettingsPrefType.stringValue:
          prefs.getString(entry.key);
        case SettingsPrefType.boolValue:
          prefs.getBool(entry.key);
      }
    }
    final lastReadBook = prefs.getString('lastReadBook') ?? 'GEN';
    final lastReadChapter = prefs.getInt('lastReadChapter') ?? 1;
    prefs.getInt('verse:$lastReadBook:$lastReadChapter');
    return true;
  } catch (_) {
    return false;
  }
}
