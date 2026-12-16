import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../state/app_state.dart';
import '../tools/tools.dart';
import '../widgets/common.dart';
import '../widgets/file_actions.dart';
import '../widgets/page_image.dart';
import 'tool_screen.dart';

/// Reads a PDF page by page, with Share and a "Use in a tool" button.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.file, this.saved = false});

  final InputFile file;

  /// True for files in W3Converter's own folder (they can be renamed and deleted).
  final bool saved;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late InputFile _file = widget.file;
  PdfInfo? _info;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await context.read<AppState>().engine.info(_file.path);
      if (mounted) setState(() => _info = info);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _useInTool() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final t in Tool.forOnePdf)
              ListTile(
                leading: IconBadge(t.icon, size: 40),
                title: Text(t.title),
                subtitle: Text(t.subtitle),
                onTap: () {
                  Navigator.pop(sheet);
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => ToolScreen(tool: t, initial: [_file])));
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _info;
    return Scaffold(
      appBar: AppBar(
        title: Text(_file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        actions: [
          IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share), onPressed: () => shareFiles(context, [_file.path])),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) async {
              switch (v) {
                case 'save':
                  await saveToPhone(context, _file.path);
                case 'open':
                  await openWithOtherApp(context, _file.path);
                case 'rename':
                  final p = await renameSaved(context, _file.path);
                  if (p != null && mounted) {
                    setState(() => _file = InputFile(path: p, name: p.substring(p.lastIndexOf('/') + 1), bytes: _file.bytes, mime: 'application/pdf'));
                  }
                case 'delete':
                  final nav = Navigator.of(context);
                  if (await deleteSaved(context, _file.path)) nav.pop();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'save', child: Text('Save to phone')),
              const PopupMenuItem(value: 'open', child: Text('Open in another app')),
              if (widget.saved) const PopupMenuItem(value: 'rename', child: Text('Rename')),
              if (widget.saved) const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: switch ((info, _error)) {
          (_, final Object _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: NoticeCard(icon: Icons.error_outline, text: _error is EngineException ? (_error as EngineException).message : 'This file could not be opened.'),
              ),
            ),
          (null, _) => const Center(child: CircularProgressIndicator()),
          (final PdfInfo i, _) when i.encrypted => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: NoticeCard(
                  icon: Icons.lock_outline,
                  text: 'This PDF is locked with a password. Unlock a copy to read or change it here.',
                  action: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ToolScreen(tool: Tool.unlock, initial: [_file])),
                    ),
                    child: const Text('Unlock'),
                  ),
                ),
              ),
            ),
          (final PdfInfo i, _) => LayoutBuilder(
              builder: (context, box) {
                final width = math.min(box.maxWidth - 32, 900.0);
                final px = math.min(1600, (width * MediaQuery.devicePixelRatioOf(context)).round());
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: i.pages,
                  itemBuilder: (context, p) => Center(
                    child: SizedBox(
                      width: width,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          children: [
                            PageImage(path: _file.path, page: p, width: px),
                            const SizedBox(height: 4),
                            Text('${p + 1} / ${i.pages}', style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        },
      ),
      floatingActionButton: info != null && !info.encrypted
          ? FloatingActionButton.extended(
              onPressed: _useInTool,
              icon: const Icon(Icons.handyman_outlined),
              label: const Text('Use in a tool'),
            )
          : null,
    );
  }
}
