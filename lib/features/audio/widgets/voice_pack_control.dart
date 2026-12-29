import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../recitation_provider.dart';
import '../voice_pack.dart';

/// Also available from the chapter player if the device lacks Greek speech.
class VoicePackControl extends ConsumerWidget {
  const VoicePackControl({super.key, this.downloadOnly = false});

  final bool downloadOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(recitationServiceProvider);
    final pack = service.voicePack;
    final l10n = AppLocalizations.of(context)!;
    final numbers = NumberFormat.decimalPattern(l10n.localeName);
    pack.inspect();
    return ListenableBuilder(
      listenable: pack,
      builder: (context, _) {
        final installed = pack.status == PackStatus.installed;
        if (downloadOnly && installed) return Text(l10n.voicePackReady);
        final progress = pack.received / pack.totalBytes;
        final size = numbers.format(
          installed ? pack.installedBytes : pack.totalBytes,
        );
        final error = switch (pack.error) {
          PackError.connection => l10n.voicePackNetwork,
          PackError.integrity => l10n.voicePackIntegrity,
          PackError.storage => l10n.voicePackStorage,
          null => null,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.voicePackTitle(size)),
            if (error != null) Text(error),
            switch (pack.status) {
              PackStatus.checking ||
              PackStatus.deleting => const LinearProgressIndicator(),
              PackStatus.downloading || PackStatus.verifying => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: pack.status == PackStatus.verifying
                        ? null
                        : progress,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.close),
                    onPressed: pack.cancel,
                    label: Text(
                      pack.status == PackStatus.verifying
                          ? l10n.voicePackVerifying
                          : l10n.voicePackCancel((progress * 100).floor()),
                    ),
                  ),
                ],
              ),
              PackStatus.installed => TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(l10n.voicePackDelete),
                onPressed: () async {
                  await ref.read(recitationProvider.notifier).stop();
                  await pack.delete();
                },
              ),
              PackStatus.absent || PackStatus.failed => TextButton.icon(
                icon: const Icon(Icons.download_outlined),
                onPressed: pack.download,
                label: Text(
                  pack.status == PackStatus.failed
                      ? l10n.voicePackRetry
                      : l10n.voicePackDownload,
                ),
              ),
            },
          ],
        );
      },
    );
  }
}
