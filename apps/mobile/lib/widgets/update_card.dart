import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// "A new version is ready" on the home screen, with the button that updates the app
/// through Google Play.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);

    final (title, body) = switch (state.updateStage) {
      UpdateStage.downloaded => ('Update ready to install', 'Restart W3Converter to finish. It takes a few seconds.'),
      UpdateStage.downloading => ('Downloading update…', 'Keep using the app. We will tell you when it is ready.'),
      _ => (
          state.update.priority >= 4 ? 'Important update' : 'New version available',
          'Get the latest fixes and improvements from Google Play.',
        ),
    };

    return Card(
      key: const Key('update-card'),
      color: colors.tint,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(Icons.system_update_outlined, size: 40, background: theme.colorScheme.surface),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(body, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
            if (state.updateStage == UpdateStage.downloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: state.updateProgress > 0 ? state.updateProgress : null, minHeight: 6, borderRadius: BorderRadius.circular(3)),
              const SizedBox(height: 4),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (state.updateStage == UpdateStage.available)
                      TextButton(onPressed: state.hideUpdateBanner, child: const Text('Later')),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
                      onPressed: state.updateStage == UpdateStage.downloaded ? state.installUpdate : state.startUpdate,
                      child: Text(state.updateStage == UpdateStage.downloaded ? 'Restart' : 'Update the app'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
