import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../shared/utils/readable_width.dart';
import '../paths/book_path_screen.dart';

class LearningScreen extends StatelessWidget {
  const LearningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.learningSectionTitle),
        actions: [
          IconButton(
            tooltip: l10n.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            readableGutter(context),
            12,
            readableGutter(context),
            12 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const PathHomeCard(),
            const SizedBox(height: 12),
            for (final (label, icon, route) in [
              (
                l10n.guidedReading,
                Icons.menu_book_outlined,
                '/reading?practice=true',
              ),
              (l10n.vocabularyTitle, Icons.style_outlined, '/vocabulary'),
              (
                l10n.memorizationTitle,
                Icons.psychology_outlined,
                '/memorization',
              ),
              (l10n.readabilityTitle, Icons.insights_outlined, '/readability'),
              (l10n.alphabetTitle, Icons.abc_outlined, '/alphabet'),
              (l10n.firstStepsTitle, Icons.auto_stories_outlined, '/start'),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                subtitle: route.startsWith('/reading')
                    ? Text(l10n.guidedReadingHint)
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => route.startsWith('/reading')
                    ? context.go(route)
                    : context.push(route),
              ),
          ],
        ),
      ),
    );
  }
}
