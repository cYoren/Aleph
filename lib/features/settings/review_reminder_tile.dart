import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/review_reminder.dart';
import '../../l10n/generated/app_localizations.dart';

/// The daily review reminder switch, shared by Settings and Vocabulary.
///
/// It refreshes permission and scheduling state when the app resumes and
/// shows the reason when the switch cannot turn on, instead of showing a
/// generic subtitle or an optimistic on state.
class ReviewReminderTile extends ConsumerStatefulWidget {
  const ReviewReminderTile({super.key});

  @override
  ConsumerState<ReviewReminderTile> createState() => _ReviewReminderTileState();
}

class _ReviewReminderTileState extends ConsumerState<ReviewReminderTile> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(reviewReminderProvider.notifier).refresh();
    });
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
      onChanged: state.busy || !state.loaded
          ? null
          : (bool value) {
              ref.read(reviewReminderProvider.notifier).set(value);
            },
    );
  }
}
