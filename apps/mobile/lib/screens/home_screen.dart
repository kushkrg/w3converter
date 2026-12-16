import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../tools/tools.dart';
import '../widgets/common.dart';
import '../widgets/file_actions.dart';
import '../widgets/update_card.dart';
import 'result_screen.dart';
import 'tool_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSeeAllFiles});

  final VoidCallback onSeeAllFiles;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final recent = state.files.take(4).toList();
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900 ? 4 : (width >= 600 ? 3 : 2);
    // Taller tiles when the phone uses bigger text.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverList.list(
                children: [
                  Row(
                    children: [
                      Image.asset('assets/images/logo.png', width: 36, height: 36),
                      const SizedBox(width: 12),
                      Text('W3Converter', style: theme.textTheme.headlineSmall),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.offline_bolt_outlined, size: 18, color: W3Colors.of(context).success),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('Works offline. Your files never leave this phone.', style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
                  if (state.showUpdateBanner) ...[const SizedBox(height: 16), const UpdateCard()],
                  const SizedBox(height: 20),
                  const _ScanCard(),
                  const SectionLabel('Tools'),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 64 + 76 * textScale,
                ),
                itemCount: Tool.values.length,
                itemBuilder: (context, i) => _ToolTile(tool: Tool.values[i]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              sliver: SliverList.list(
                children: [
                  SectionLabel(
                    'Recent',
                    trailing: recent.isEmpty ? null : TextButton(onPressed: onSeeAllFiles, child: const Text('See all')),
                  ),
                  if (recent.isEmpty)
                    Text('Files you make will show up here.', style: theme.textTheme.bodyMedium)
                  else
                    for (final f in recent) FileRow(file: f),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.tool});

  final Tool tool;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ToolScreen(tool: tool))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(tool.icon, size: 40),
              const SizedBox(height: 10),
              Text(
                tool.title,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(tool.subtitle, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanCard extends StatefulWidget {
  const _ScanCard();

  @override
  State<_ScanCard> createState() => _ScanCardState();
}

class _ScanCardState extends State<_ScanCard> {
  bool _busy = false;

  Future<void> _scan() async {
    final state = context.read<AppState>();
    setState(() => _busy = true);
    try {
      final scan = await state.engine.scan();
      if (scan == null || !mounted) return;
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final target = await state.library.newPath('Scan ${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}');
      final saved = await File(scan.path).copy(target);
      final bytes = await saved.length();
      await state.refreshFiles();
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ResultScreen(
          title: 'Scan saved',
          results: [JobResult(path: saved.path, pages: scan.pages ?? 0, bytes: bytes)],
        ),
      ));
    } on EngineException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Material(
      color: scheme.primary,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _busy ? null : _scan,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: scheme.onPrimary.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
                child: _busy
                    ? Padding(padding: const EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.onPrimary))
                    : Icon(Icons.document_scanner_outlined, color: scheme.onPrimary, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Scan a document', style: theme.textTheme.titleMedium?.copyWith(color: scheme.onPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      'Use the camera. Edges and shadows are fixed for you.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onPrimary.withValues(alpha: 0.9)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onPrimary),
            ],
          ),
        ),
      ),
    );
  }
}
