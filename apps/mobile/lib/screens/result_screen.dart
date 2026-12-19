import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/pdf_engine.dart';
import '../state/library.dart';
import '../theme/app_theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/file_actions.dart';
import '../widgets/page_image.dart';

/// The last step of every tool: what was made, and Share / Open / Save.
class ResultScreen extends StatelessWidget {
  const ResultScreen({
    super.key,
    required this.title,
    required this.results,
    this.before,
    this.passwordNote = false,
    this.note,
  });

  final String title;
  final List<JobResult> results;

  /// The input size, for compress.
  final int? before;
  final bool passwordNote;

  /// A sentence about the result, shown under the summary.
  final String? note;

  String get _name => results.first.path.substring(results.first.path.lastIndexOf('/') + 1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);
    final single = results.length == 1;
    final r = results.first;
    final totalBytes = results.fold<int>(0, (s, r) => s + r.bytes);

    String summary;
    if (before != null) {
      summary = '${formatBytes(before!)} → ${formatBytes(r.bytes)}, ${savedPercent(before!, r.bytes)}% smaller';
    } else if (single) {
      summary = [if (r.pages > 0) pagesLabel(r.pages), formatBytes(r.bytes)].join(' · ');
    } else {
      summary = '${results.length} files · ${formatBytes(totalBytes)}';
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Done',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(color: colors.success.withValues(alpha: 0.14), shape: BoxShape.circle),
                      child: Icon(Icons.check_rounded, color: colors.success, size: 36),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    summary,
                    key: const Key('result-summary'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
                  ),
                  if (passwordNote) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Opening it now needs the password you chose.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  if (note != null) ...[
                    const SizedBox(height: 8),
                    Text(note!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                  ],
                  if (r.report.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Card(
                      key: const Key('result-report'),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final line in r.report)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.check, size: 18, color: colors.success),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(line, style: theme.textTheme.bodyMedium)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (r.text != null) ...[
                    const SizedBox(height: 16),
                    _TextCard(text: r.text!),
                  ],
                  const SizedBox(height: 24),
                  if (single)
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220, maxHeight: 300),
                        child: InkWell(
                          onTap: () => _open(context, r),
                          child: PageImage(path: r.path, page: 0, width: 520),
                        ),
                      ),
                    ),
                  if (single) ...[
                    const SizedBox(height: 12),
                    Text(_name, textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
                  ] else
                    for (final item in results)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: SizedBox(width: 40, height: 52, child: PageImage(path: item.path, page: 0, width: 120, fit: BoxFit.cover)),
                        title: Text(item.path.substring(item.path.lastIndexOf('/') + 1), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${pagesLabel(item.pages)} · ${formatBytes(item.bytes)}'),
                        trailing: IconButton(
                          tooltip: 'More',
                          icon: const Icon(Icons.more_vert),
                          onPressed: () => showFileActions(context, _saved(item)),
                        ),
                        onTap: () => _open(context, item),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    key: const Key('share'),
                    onPressed: () => shareFiles(context, [for (final r in results) r.path]),
                    icon: const Icon(Icons.ios_share),
                    label: Text(single ? 'Share' : 'Share all'),
                  ),
                  const SizedBox(height: 10),
                  if (single)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => saveToPhone(context, r.path),
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('Save to phone'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => openWithOtherApp(context, r.path),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('Open'),
                          ),
                        ),
                      ],
                    ),
                  TextButton(
                    onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  SavedFile _saved(JobResult r) => SavedFile(path: r.path, bytes: r.bytes, modified: DateTime.now());

  void _open(BuildContext context, JobResult r) => openReader(context, _saved(r));
}

/// The words read from a scan, with a button to copy them.
class _TextCard extends StatelessWidget {
  const _TextCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final empty = text.trim().isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              empty ? 'No words were found. Try a clearer scan.' : text,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
            if (!empty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('copy-text'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) showMessage(context, 'Text copied');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy all text'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
