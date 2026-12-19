import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../screens/reader_screen.dart';
import '../state/app_state.dart';
import '../state/library.dart';
import '../state/organizer.dart';
import '../util/format.dart';
import 'common.dart';
import 'page_image.dart';

InputFile inputFromSaved(SavedFile f) => InputFile(path: f.path, name: f.name, bytes: f.bytes, mime: 'application/pdf');

Future<void> openReader(BuildContext context, SavedFile file) {
  context.read<AppState>().markOpened(file);
  return Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => ReaderScreen(file: inputFromSaved(file), saved: true)));
}

/// Asks for a folder name and makes it. Returns the folder's name.
Future<String?> newFolder(BuildContext context) async {
  final state = context.read<AppState>();
  final name = await askText(context, title: 'New folder', initial: '', yes: 'Create', label: 'Folder name');
  if (name == null || name.isEmpty) return null;
  return state.createFolder(name);
}

/// Lets the user pick a folder for [file], or make a new one.
Future<void> moveToFolder(BuildContext context, SavedFile file) async {
  final state = context.read<AppState>();
  final current = state.metaOf(file).folder;
  const newOne = '\u0000new';
  const none = '\u0000none';
  final picked = await showDialog<String>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('Move to folder'),
      children: [
        _choice(dialog, none, Icons.inbox_outlined, 'No folder', current == null),
        for (final f in state.organizer.folders) _choice(dialog, f, Icons.folder_outlined, f, current == f),
        _choice(dialog, newOne, Icons.create_new_folder_outlined, 'New folder…', false),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  var folder = picked == none ? null : picked;
  if (picked == newOne) {
    folder = await newFolder(context);
    if (folder == null) return;
  }
  await state.moveToFolder(file, folder);
  if (context.mounted) showMessage(context, folder == null ? 'Removed from folder' : 'Moved to $folder');
}

Widget _choice(BuildContext dialog, String value, IconData icon, String label, bool selected) => SimpleDialogOption(
  onPressed: () => Navigator.pop(dialog, value),
  child: Row(
    children: [
      Icon(icon),
      const SizedBox(width: 16),
      Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (selected) const Icon(Icons.check),
    ],
  ),
);

/// Lets the user choose tags for [file]: tick ones already in use or type a new one.
Future<void> editTags(BuildContext context, SavedFile file) async {
  final state = context.read<AppState>();
  final chosen = {...state.metaOf(file).tags};
  final all = {...state.organizer.tags, ...chosen}.toList();
  final controller = TextEditingController();
  final result = await showDialog<Set<String>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setInner) {
        void add() {
          final t = Organizer.cleanTag(controller.text);
          if (t == null) return;
          final same = all.where((a) => a.toLowerCase() == t.toLowerCase());
          final tag = same.isEmpty ? t : same.first;
          setInner(() {
            if (same.isEmpty) all.add(tag);
            chosen.add(tag);
            controller.clear();
          });
        }

        return AlertDialog(
          title: const Text('Tags'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('tag-input'),
                  controller: controller,
                  autofocus: all.isEmpty,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'New tag',
                    hintText: 'Bills, Work, ID…',
                    suffixIcon: IconButton(tooltip: 'Add tag', icon: const Icon(Icons.add), onPressed: add),
                  ),
                  onSubmitted: (_) => add(),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final t in all)
                      FilterChip(
                        label: Text(t),
                        selected: chosen.contains(t),
                        onSelected: (on) => setInner(() => on ? chosen.add(t) : chosen.remove(t)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                // A tag typed but not added yet still counts.
                add();
                Navigator.pop(dialog, chosen);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
  if (result != null) await state.setTags(file, result);
}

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
    body:
        '${path.substring(path.lastIndexOf('/') + 1)} will be removed from W3Converter. '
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
  final state = context.read<AppState>();
  final meta = state.metaOf(file);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      void act(Future<void> Function() f) {
        Navigator.pop(sheet);
        f();
      }

      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                file.name,
                style: Theme.of(sheet).textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('View'),
              onTap: () => act(() => openReader(context, file)),
            ),
            ListTile(
              leading: Icon(meta.favourite ? Icons.star : Icons.star_outline),
              title: Text(meta.favourite ? 'Remove from favourites' : 'Add to favourites'),
              onTap: () => act(() => state.setFavourite(file, !meta.favourite)),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Move to folder'),
              subtitle: meta.folder == null ? null : Text('Now in ${meta.folder}'),
              onTap: () => act(() => moveToFolder(context, file)),
            ),
            ListTile(
              leading: const Icon(Icons.sell_outlined),
              title: const Text('Tags'),
              subtitle: meta.tags.isEmpty
                  ? null
                  : Text(meta.tags.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => act(() => editTags(context, file)),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Share'),
              onTap: () => act(() => shareFiles(context, [file.path])),
            ),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Save to phone'),
              subtitle: const Text('Choose a folder such as Downloads'),
              onTap: () => act(() => saveToPhone(context, file.path)),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open in another app'),
              onTap: () => act(() => openWithOtherApp(context, file.path)),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => act(() async => renameSaved(context, file.path)),
            ),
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
    final state = context.watch<AppState>();
    final meta = state.metaOf(file);
    final details = [
      formatBytes(file.bytes),
      formatWhen(file.modified),
      ?meta.folder,
      for (final t in meta.tags) '#$t',
    ].join(' · ');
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
              child: PageImage(
                key: ValueKey('${file.path}${file.modified}'),
                path: file.path,
                page: 0,
                width: 120,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(file.name, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(details, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            IconButton(
              tooltip: meta.favourite ? 'Remove from favourites' : 'Add to favourites',
              icon: Icon(
                meta.favourite ? Icons.star : Icons.star_outline,
                color: meta.favourite ? Colors.amber.shade700 : theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: () => state.setFavourite(file, !meta.favourite),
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
