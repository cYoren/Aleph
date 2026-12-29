import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:original_bible/shared/constants/app_identity.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../features/settings/settings_provider.dart';
import '../../providers/translations_provider.dart';
import '../../shared/utils/hebrew_display.dart';
import '../../shared/utils/reading_tradition.dart';

import 'package:go_router/go_router.dart';

import '../explain/explain_provider.dart';
import '../../core/reader_data.dart';
import '../../core/review_reminder.dart';
import '../../core/support_service.dart';
import '../../core/usage_events.dart';
import 'support_sheet.dart';
import '../audio/recitation_provider.dart';
import '../audio/recitation_text.dart';
import '../audio/recitation_service.dart';
import '../audio/voice_setup.dart';
import '../../providers/book_names_provider.dart';
import '../../providers/bookmarks_provider.dart';
import '../onboarding/first_run.dart';
import '../paths/book_path.dart';
import '../paths/daily_session.dart';
import '../reading/reading_provider.dart';
import '../vocabulary/vocabulary_provider.dart';

const _interfaceLanguages = <String, String>{
  'en': 'English',
  'pt': 'Português',
  'de': 'Deutsch',
  'fr': 'Français',
  'es': 'Español',
  'ru': 'Русский',
  'zh': '中文（简体）',
  'ko': '한국어',
};

final _voiceChoices = FutureProvider.autoDispose
    .family<List<DeviceVoice>, String>((ref, language) async {
      final service = ref.watch(recitationServiceProvider);
      await ref.watch(recitationProvider.notifier).restorePreferences();
      return service.installedVoices(language);
    });

class _VoiceChoice extends ConsumerStatefulWidget {
  const _VoiceChoice({required this.hebrew});

  final bool hebrew;

  @override
  ConsumerState<_VoiceChoice> createState() => _VoiceChoiceState();
}

class _VoiceChoiceState extends ConsumerState<_VoiceChoice> {
  bool? _playingVerse;
  late final RecitationNotifier _player = ref.read(recitationProvider.notifier);
  late final AppLifecycleListener _lifecycle;
  bool get hebrew => widget.hebrew;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) {
          ref.invalidate(_voiceChoices(voiceLanguageFor(isHebrew: hebrew)));
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_playingVerse != null) _player.stopPreview(this);
    super.dispose();
  }

  Future<void> _preview(bool verse) async {
    if (_playingVerse == verse) {
      await _player.stopPreview(this);
      return;
    }
    setState(() => _playingVerse = verse);
    final failure = await _player.preview(this, isHebrew: hebrew, verse: verse);
    if (!mounted || _playingVerse != verse) return;
    setState(() => _playingVerse = null);
    if (failure == null) return;
    final l10n = AppLocalizations.of(context)!;
    final missing = failure == VoiceAvailability.voiceMissing;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          missing
              ? l10n.voiceMissingFor(
                  hebrew ? l10n.hebrewLabel : l10n.greekLabel,
                )
              : l10n.recitationFailed,
        ),
        action: missing && canInstallVoices
            ? SnackBarAction(
                label: l10n.voiceInstall,
                onPressed: openVoiceDownload,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final language = voiceLanguageFor(isHebrew: hebrew);
    final voices =
        ref.watch(_voiceChoices(language)).value ?? const <DeviceVoice>[];
    final service = ref.watch(recitationServiceProvider);
    final selected = voices
        .where((v) => v.id == service.selectedVoice(language))
        .firstOrNull;
    final label = hebrew ? l10n.hebrewLabel : l10n.greekLabel;
    final book = ref.watch(bookNamesProvider).nameFor(hebrew ? 'GEN' : 'JHN');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        if (voices.isNotEmpty)
          DropdownButton<String>(
            isExpanded: true,
            value: selected?.id ?? '',
            items: [
              DropdownMenuItem(value: '', child: Text(l10n.autoVoice)),
              for (final (index, voice) in voices.indexed)
                DropdownMenuItem(
                  value: voice.id,
                  child: Text(
                    RegExp(r'-(?:local|language)$').hasMatch(voice.name)
                        ? '$label ${index + 1}'
                        : voice.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) async {
              if (id == null) return;
              await ref.read(recitationProvider.notifier).stop();
              await service.selectVoice(
                language,
                voices.where((v) => v.id == id).firstOrNull,
              );
              if (context.mounted) {
                ref.invalidate(_voiceChoices(language));
              }
            },
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final verse in [false, true])
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: Icon(
                  _playingVerse == verse
                      ? Icons.stop_rounded
                      : Icons.play_arrow_rounded,
                ),
                label: Text(
                  _playingVerse == verse
                      ? l10n.recitationStop
                      : verse
                      ? '$book 1:1'
                      : sampleWord(isHebrew: hebrew),
                  style: verse || _playingVerse == verse
                      ? null
                      : TextStyle(
                          fontSize: 20,
                          fontFamily: hebrew ? 'EzraSIL' : 'Gentium',
                        ),
                ),
                onPressed: () => _preview(verse),
              ),
          ],
        ),
      ],
    );
  }
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final translationsAsync = ref.watch(translationsProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        children: [
          // Appearance Section
          _buildSectionHeader(l10n.theme, colorScheme),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: Text(l10n.theme),
            subtitle: Text(_themeName(settings.themeMode, l10n)),
            trailing: DropdownButton<ThemeMode>(
              value: settings.themeMode,
              onChanged: (ThemeMode? newValue) {
                if (newValue != null) {
                  notifier.setThemeMode(newValue);
                }
              },
              items: ThemeMode.values.map<DropdownMenuItem<ThemeMode>>((
                ThemeMode value,
              ) {
                return DropdownMenuItem<ThemeMode>(
                  value: value,
                  child: Text(_themeName(value, l10n)),
                );
              }).toList(),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.text_fields),
            title: Text(l10n.fontSize),
            subtitle: Text('${settings.fontSize.toInt()}'),
            trailing: SizedBox(
              width: 150,
              child: Slider(
                value: settings.fontSize,
                min: 12,
                max: 32,
                divisions: 10,
                label: settings.fontSize.round().toString(),
                onChanged: (double value) {
                  notifier.setFontSize(value);
                },
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l10n.selectLanguage),
            subtitle: Text(
              _interfaceLanguages[settings.appLanguage] ??
                  _interfaceLanguages['en']!,
            ),
            trailing: DropdownButton<String>(
              value: _interfaceLanguages.containsKey(settings.appLanguage)
                  ? settings.appLanguage
                  : 'en',
              onChanged: (String? newValue) {
                if (newValue != null) {
                  notifier.setAppLanguage(newValue);
                }
              },
              items: _interfaceLanguages.entries.map((entry) {
                return DropdownMenuItem<String>(
                  value: entry.key,
                  child: Text(entry.value),
                );
              }).toList(),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.record_voice_over),
            title: Text(l10n.pronunciation),
            subtitle: Text(l10n.pronunciationDesc),
            value: settings.showPronunciation,
            onChanged: (bool value) {
              notifier.setShowPronunciation(value);
            },
          ),
          ListTile(
            leading: const Icon(Icons.text_fields),
            title: Text(l10n.hebrewTextTitle),
            subtitle: Text(l10n.hebrewTextDesc),
            trailing: DropdownButton<HebrewTextDisplay>(
              value: settings.hebrewTextDisplay,
              underline: const SizedBox.shrink(),
              onChanged: (mode) {
                if (mode != null) {
                  notifier.setHebrewTextDisplay(mode);
                }
              },
              items: [
                DropdownMenuItem(
                  value: HebrewTextDisplay.full,
                  child: Text(l10n.hebrewTextFull),
                ),
                DropdownMenuItem(
                  value: HebrewTextDisplay.noCantillation,
                  child: Text(l10n.hebrewTextNoCantillation),
                ),
                DropdownMenuItem(
                  value: HebrewTextDisplay.consonantal,
                  child: Text(l10n.hebrewTextConsonantal),
                ),
                DropdownMenuItem(
                  value: HebrewTextDisplay.qere,
                  child: Text(l10n.hebrewTextQere),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.format_align_right),
            title: Text(l10n.phraseSpacingTitle),
            subtitle: Text(l10n.phraseSpacingDesc),
            value: settings.showSenseUnits,
            onChanged: (bool value) {
              notifier.setShowSenseUnits(value);
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.timeline),
            title: Text(l10n.wordConnections),
            subtitle: Text(l10n.wordConnectionsDesc),
            value: settings.showWordConnections,
            onChanged: (bool value) {
              notifier.setShowWordConnections(value);
            },
          ),
          ListTile(
            leading: const Icon(Icons.import_contacts_outlined),
            title: Text(l10n.traditionSettingTitle),
            subtitle: Text(
              settings.tradition == ReadingTradition.jewish
                  ? l10n.traditionJewish
                  : l10n.traditionChristian,
            ),
            trailing: DropdownButton<ReadingTradition>(
              value: settings.tradition,
              underline: const SizedBox.shrink(),
              onChanged: (value) {
                if (value != null) notifier.setTradition(value);
              },
              items: [
                DropdownMenuItem(
                  value: ReadingTradition.christian,
                  child: Text(l10n.traditionChristian),
                ),
                DropdownMenuItem(
                  value: ReadingTradition.jewish,
                  child: Text(l10n.traditionJewish),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.abc_outlined),
            title: Text(l10n.alphabetTitle),
            subtitle: Text(l10n.alphabetLettersSection),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/alphabet'),
          ),
          ListTile(
            leading: const Icon(Icons.graphic_eq),
            title: Text(l10n.recitationVoiceTitle),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.recitationVoiceDesc),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<double>(
                      value: ref.watch(
                        recitationProvider.select((s) => s.rate),
                      ),
                      items: [
                        for (final rate in kRecitationRates)
                          DropdownMenuItem(value: rate, child: Text('$rate×')),
                      ],
                      onChanged: (rate) {
                        if (rate != null) {
                          ref.read(recitationProvider.notifier).setRate(rate);
                        }
                      },
                    ),
                  ],
                ),
                for (final hebrew in [true, false])
                  _VoiceChoice(hebrew: hebrew),
              ],
            ),
            isThreeLine: true,
          ),
          const Divider(),

          // Learning Section
          _buildSectionHeader(l10n.learningSectionTitle, colorScheme),
          SwitchListTile(
            secondary: const Icon(Icons.school_outlined),
            title: Text(l10n.learningMode),
            subtitle: Text(l10n.learningModeDesc),
            value: settings.learningModeEnabled,
            onChanged: (bool value) {
              notifier.setLearningMode(value);
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.auto_stories_outlined),
            title: Text(l10n.readerMode),
            subtitle: Text(l10n.readerModeDesc),
            value: settings.readerModeEnabled,
            onChanged: (bool value) {
              notifier.setReaderMode(value);
            },
          ),
          const _ReviewReminderTile(),
          // Only when this build has somewhere to send the counts: the proxy,
          // or PostHog (whose key always ships). Never a dead switch.
          if (UsageEvents.isConfigured)
            Consumer(
              builder: (context, ref, _) {
                final sharing = ref.watch(usageSharingProvider);
                return SwitchListTile(
                  secondary: const Icon(Icons.bar_chart_outlined),
                  title: Text(l10n.usageSharingTitle),
                  subtitle: Text(l10n.usageSharingSubtitle),
                  value: sharing.enabled,
                  onChanged: !sharing.loaded || sharing.busy
                      ? null
                      : (bool value) async {
                          final ok = await ref
                              .read(usageSharingProvider.notifier)
                              .set(value);
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.settingsSaveFailed)),
                            );
                          }
                        },
                );
              },
            ),
          SwitchListTile(
            secondary: const Icon(Icons.bug_report_outlined),
            title: Text(l10n.crashReportingTitle),
            subtitle: Text(l10n.crashReportingSubtitle),
            value: settings.crashReportingEnabled,
            onChanged: (bool value) async {
              final ok = await notifier.setCrashReportingEnabled(value);
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.settingsSaveFailed)),
                );
              }
            },
          ),
          // Only shown when a key was compiled into this build; otherwise the
          // feature does not exist and the setting would be a dead switch.
          if (ref.watch(explainConfiguredProvider)) ...[
            const Divider(),
            _buildSectionHeader(l10n.explainSettingTitle, colorScheme),
            // The daily allowance lives on the switch itself. It used to sit on
            // a separate "upgrade" row whose toggle unlocked the paid tier for
            // free — a control that either lies about a purchase or gives the
            // paid model away. `aiProUnlocked` stays in state, waiting on a
            // real StoreKit / Play Billing entitlement to set it.
            Builder(
              builder: (context) {
                final now = ref.watch(clockProvider)();
                final remaining = ref.watch(explainRemainingTodayProvider);
                final resetLabel = MaterialLocalizations.of(context)
                    .formatTimeOfDay(
                      TimeOfDay.fromDateTime(nextAiReset(now)),
                      alwaysUse24HourFormat:
                          MediaQuery.alwaysUse24HourFormatOf(context),
                    );
                final subtitle = settings.aiExplainEnabled && remaining != null
                    ? (remaining > 0
                          ? l10n.explainFreeRemaining(remaining)
                          : l10n.explainLimitReset(resetLabel))
                    : l10n.explainSettingDesc;

                return SwitchListTile(
                  secondary: const Icon(Icons.auto_awesome_outlined),
                  title: Text(l10n.explainSettingTitle),
                  subtitle: Text(subtitle),
                  value: settings.aiExplainEnabled,
                  onChanged: (bool value) async {
                    final ok = await notifier.setAiExplainEnabled(value);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.settingsSaveFailed)),
                      );
                    }
                  },
                );
              },
            ),
            if (settings.aiExplainEnabled) ...[
              ListTile(
                leading: const Icon(Icons.monitor_heart_outlined),
                title: Text(l10n.explainDiagnosticsTitle),
                subtitle: Text(l10n.explainDiagnosticsDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/ai-diagnostics'),
              ),
            ],
          ],
          const Divider(),

          // Translation Section
          _buildSectionHeader(l10n.translation, colorScheme),
          translationsAsync.when(
            loading: () => ListTile(
              leading: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text(l10n.loading),
            ),
            error: (err, stack) => ListTile(
              leading: Icon(Icons.error_outline, color: colorScheme.error),
              title: Text(l10n.error),
              subtitle: Text(l10n.contentLoadError),
              trailing: IconButton(
                tooltip: l10n.tryAgain,
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.invalidate(translationsProvider),
              ),
            ),
            data: (translations) {
              final enabledTranslations = translations
                  .where((t) => t.enabled)
                  .toList();
              if (enabledTranslations.isEmpty) {
                return ListTile(
                  leading: const Icon(Icons.warning, color: Colors.orange),
                  title: Text(l10n.translationNotAvailable),
                );
              }
              final selectedTranslation = enabledTranslations
                  .where(
                    (t) =>
                        t.id.toLowerCase() ==
                        settings.translation.toLowerCase(),
                  )
                  .firstOrNull;
              return ListTile(
                leading: const Icon(Icons.translate),
                title: Text(l10n.translation),
                subtitle: Text(
                  selectedTranslation?.name ?? settings.translation,
                ),
                trailing: DropdownButton<String>(
                  value:
                      selectedTranslation?.id ?? enabledTranslations.first.id,
                  onChanged: (String? newValue) {
                    if (newValue != null) {
                      notifier.setTranslation(newValue);
                    }
                  },
                  items: enabledTranslations.map<DropdownMenuItem<String>>((t) {
                    return DropdownMenuItem<String>(
                      value: t.id,
                      child: Text(t.abbreviation),
                    );
                  }).toList(),
                ),
              );
            },
          ),
          const Divider(),

          // Support Section. The one place money can be given, and it
          // unlocks nothing: it is a tip jar, not a paywall.
          if (showTipJar) ...[
            _buildSectionHeader(l10n.supportTitle, colorScheme),
            ListTile(
              leading: const Icon(Icons.favorite_outline),
              title: Text(l10n.supportTitle),
              subtitle: Text(l10n.supportNote),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showSupportSheet(context),
            ),
            const Divider(),
          ],
          const Divider(),
          _buildSectionHeader(l10n.readerDataSectionTitle, colorScheme),
          const _ExportReaderDataTile(),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: colorScheme.error),
            title: Text(
              l10n.readerDataDeleteTitle,
              style: TextStyle(color: colorScheme.error),
            ),
            subtitle: Text(l10n.readerDataDeleteSubtitle),
            onTap: () => _confirmDeleteAll(context, ref),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(MaterialLocalizations.of(context).licensesPageTitle),
            onTap: () => showLicensePage(
              context: context,
              applicationName: AppIdentity.publicAppName,
            ),
          ),

          // Responsible Entity Section
          _buildSectionHeader(l10n.appResponsible, colorScheme),
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: Text(l10n.tradeNameLabel),
            subtitle: const Text(AppIdentity.responsibleTradeName),
          ),
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(l10n.cnpjLabel),
            subtitle: const Text(AppIdentity.responsibleCnpj),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteAll(BuildContext context, WidgetRef ref) async {
    final deleted = await showDialog<bool>(
      context: context,
      builder: (context) => const _DeleteAllReaderDataDialog(),
    );
    if (deleted != true || !context.mounted) return;
    await ref.read(settingsProvider.notifier).reload();
    ref.invalidate(firstRunProvider);
    ref.invalidate(streakProvider);
    ref.invalidate(usageSharingProvider);
    ref.invalidate(reviewReminderProvider);
    ref.invalidate(activePathProvider);
    ref.invalidate(bookmarksProvider);
    ref.invalidate(bookmarkedVerseIdsProvider);
    ref.invalidate(bookmarkCountProvider);
    ref.invalidate(readingProvider);
    ref.invalidate(dueVocabularyProvider);
    if (context.mounted) context.go('/language');
  }

  Widget _buildSectionHeader(String title, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
  }

  String _themeName(ThemeMode mode, AppLocalizations l10n) {
    switch (mode) {
      case ThemeMode.system:
        return l10n.themeSystem;
      case ThemeMode.light:
        return l10n.themeLight;
      case ThemeMode.dark:
        return l10n.themeDark;
    }
  }
}


class _ExportReaderDataTile extends ConsumerStatefulWidget {
  const _ExportReaderDataTile();

  @override
  ConsumerState<_ExportReaderDataTile> createState() =>
      _ExportReaderDataTileState();
}

class _ExportReaderDataTileState extends ConsumerState<_ExportReaderDataTile> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(readerDataServiceProvider);
      final file = await service.export();
      await service.share(file);
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.readerDataExportFailed)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      leading: const Icon(Icons.file_upload_outlined),
      title: Text(l10n.readerDataExportTitle),
      subtitle: Text(l10n.readerDataExportSubtitle),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: _busy ? null : _export,
    );
  }
}

class _DeleteAllReaderDataDialog extends ConsumerStatefulWidget {
  const _DeleteAllReaderDataDialog();

  @override
  ConsumerState<_DeleteAllReaderDataDialog> createState() =>
      _DeleteAllReaderDataDialogState();
}

class _DeleteAllReaderDataDialogState
    extends ConsumerState<_DeleteAllReaderDataDialog> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _delete() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final result = await ref.read(readerDataServiceProvider).deleteAll();
    if (!mounted) return;
    if (result.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.readerDataDeleteConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.readerDataDeleteConfirmBody),
          if (_failed) ...[
            const SizedBox(height: 12),
            Text(
              l10n.readerDataDeleteFailed,
              style: TextStyle(color: colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: _busy ? null : _delete,
          child: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onError,
                  ),
                )
              : Text(l10n.readerDataDeleteConfirmAction),
        ),
      ],
    );
  }
}


class _ReviewReminderTile extends ConsumerStatefulWidget {
  const _ReviewReminderTile();

  @override
  ConsumerState<_ReviewReminderTile> createState() =>
      _ReviewReminderTileState();
}

class _ReviewReminderTileState extends ConsumerState<_ReviewReminderTile> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) {
          ref.read(reviewReminderProvider.notifier).refresh();
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  String? _reasonText(AppLocalizations l10n, ReviewReminderReason? reason) {
    return switch (reason) {
      ReviewReminderReason.permissionDenied =>
        l10n.reviewReminderPermissionDenied,
      ReviewReminderReason.unavailable => l10n.reviewReminderUnavailable,
      ReviewReminderReason.scheduleFailed => l10n.reviewReminderScheduleFailed,
      ReviewReminderReason.saveFailed => l10n.settingsSaveFailed,
      null => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(reviewReminderProvider);
    final reason = _reasonText(l10n, state.reason);
    final colorScheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      secondary: const Icon(Icons.notifications_outlined),
      title: Text(l10n.reviewReminderSetting),
      subtitle: Text(
        reason ?? l10n.reviewReminderSettingSubtitle,
        style: reason == null ? null : TextStyle(color: colorScheme.error),
      ),
      value: state.enabled,
      onChanged: state.busy
          ? null
          : (bool value) {
              ref.read(reviewReminderProvider.notifier).set(value);
            },
    );
  }
}
