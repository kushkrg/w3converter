import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../screens/reader_screen.dart';
import '../state/app_state.dart';
import '../state/library.dart';
import '../util/format.dart';
import 'common.dart';
import 'page_image.dart';

InputFile inputFromSaved(SavedFile f) =>
    InputFile(path: f.path, name: f.name, bytes: f.bytes, mime: 'application/pdf');

Future<void> openReader(BuildContext context, SavedFile file) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReaderScreen(file: inputFromSaved(file), saved: true)),
    );

Future<void> saveToPhone(BuildContext context, String path) async {
  final engine = context.read<AppState>().engine;
  final name = path.substring(path.lastIndexOf('/') + 1);
  try {
    final ok = await engine.saveAs(path, name);
    if (ok && context.mounted) showMessage(context, 'Saved');
  } on EngineException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  }
}

Future<void> shareFiles(BuildContext context, List<String> paths) async {
  final ok = await context.read<AppState>().engine.share(paths);
  if (!ok && context.mounted) showMessage(context, 'No app on this phone can receive this file.');
}

Future<void> openWithOtherApp(BuildContext context, String path) async {
  final ok = await context.read<AppState>().engine.openWith(path);
  if (!ok && context.mounted) showMessage(context, 'No other app on this phone can open PDFs.');
}

Future<String?> renameSaved(BuildContext context, String path) async {
  final state = context.read<AppState>();
  final current = baseName(path);
  final name = await askText(context, title: 'Rename', initial: current, yes: 'Rename', label: 'File name');
  if (name == null || name.isEmpty || name == current) return null;
  PageCache.forget(path);
  return state.renameFile(path, name);
}

Future<bool> deleteSaved(BuildContext context, String path) async {
  final state = context.read<AppState>();
  final ok = await confirm(
    context,
    title: 'Delete this file?',
    body: '${path.substring(path.lastIndexOf('/') + 1)} will be removed from W3Converter. '
        'Copies you saved or shared elsewhere stay where they are.',
    yes: 'Delete',
    destructive: true,
  );
  if (!ok) return false;
  PageCache.forget(path);
  await state.deleteFile(path);
  return true;
}

/// The menu for a finished file.
Future<void> showFileActions(BuildContext context, SavedFile file) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) {
      void act(Future<void> Function() f) {
        Navigator.pop(sheet);
        f();
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(file.name, style: Theme.of(sheet).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            ListTile(leading: const Icon(Icons.visibility_outlined), title: const Text('View'), onTap: () => act(() => openReader(context, file))),
            ListTile(leading: const Icon(Icons.ios_share), title: const Text('Share'), onTap: () => act(() => shareFiles(context, [file.path]))),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Save to phone'),
              subtitle: const Text('Choose a folder such as Downloads'),
              onTap: () => act(() => saveToPhone(context, file.path)),
            ),
            ListTile(leading: const Icon(Icons.open_in_new), title: const Text('Open in another app'), onTap: () => act(() => openWithOtherApp(context, file.path))),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'), onTap: () => act(() async => renameSaved(context, file.path))),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(sheet).colorScheme.error),
              title: Text('Delete', style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              onTap: () => act(() async => deleteSaved(context, file.path)),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// One finished file in a list: a small first-page picture, name, size and date.
class FileRow extends StatelessWidget {
  const FileRow({super.key, required this.file});

  final SavedFile file;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => openReader(context, file),
      onLongPress: () => showFileActions(context, file),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              height: 56,
              child: PageImage(key: ValueKey('${file.path}${file.modified}'), path: file.path, page: 0, width: 120, fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(file.name, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text('${formatBytes(file.bytes)} · ${formatWhen(file.modified)}', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            IconButton(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onPressed: () => showFileActions(context, file),
            ),
          ],
        ),
      ),
    );
  }
}
