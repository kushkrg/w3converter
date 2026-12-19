import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../state/library.dart';
import '../widgets/common.dart';
import '../widgets/file_actions.dart';

enum FileSort { newest, oldest, name, size }

extension on FileSort {
  String get label => switch (this) {
    FileSort.newest => 'Newest first',
    FileSort.oldest => 'Oldest first',
    FileSort.name => 'Name (A to Z)',
    FileSort.size => 'Largest first',
  };
}

/// Which files the list shows: everything, starred ones, recently opened ones or a folder.
sealed class FileView {
  const FileView();
}

class AllFiles extends FileView {
  const AllFiles();
}

class Favourites extends FileView {
  const Favourites();
}

class RecentlyOpened extends FileView {
  const RecentlyOpened();
}

class InFolder extends FileView {
  const InFolder(this.name);
  final String name;
}

/// Everything W3Converter has made, with folders, tags, favourites, search and recent files.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  FileView _view = const AllFiles();
  String? _tag;
  FileSort _sort = FileSort.newest;
  bool _searching = false;
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<SavedFile> _visible(AppState state) {
    final q = _query.text.trim().toLowerCase();
    final out = state.files.where((f) {
      final m = state.metaOf(f);
      final inView = switch (_view) {
        AllFiles() => true,
        Favourites() => m.favourite,
        RecentlyOpened() => m.opened != null,
        InFolder(:final name) => m.folder == name,
      };
      if (!inView) return false;
      if (_tag != null && !m.tags.contains(_tag)) return false;
      if (q.isEmpty) return true;
      return f.name.toLowerCase().contains(q) ||
          (m.folder?.toLowerCase().contains(q) ?? false) ||
          m.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();

    if (_view is RecentlyOpened) {
      out.sort((a, b) => state.metaOf(b).opened!.compareTo(state.metaOf(a).opened!));
      return out;
    }
    switch (_sort) {
      case FileSort.newest:
        out.sort((a, b) => b.modified.compareTo(a.modified));
      case FileSort.oldest:
        out.sort((a, b) => a.modified.compareTo(b.modified));
      case FileSort.name:
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case FileSort.size:
        out.sort((a, b) => b.bytes.compareTo(a.bytes));
    }
    return out;
  }

  Future<void> _newFolder() async {
    final name = await newFolder(context);
    if (name != null && mounted) setState(() => _view = InFolder(name));
  }

  Future<void> _folderActions(String folder) async {
    final state = context.read<AppState>();
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(folder, style: Theme.of(sheet).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename folder'),
              onTap: () => Navigator.pop(sheet, 'rename'),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(sheet).colorScheme.error),
              title: Text('Delete folder', style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              subtitle: const Text('The files inside are kept'),
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') {
      final name = await askText(context, title: 'Rename folder', initial: folder, yes: 'Rename', label: 'Folder name');
      if (name == null || name.isEmpty || name == folder || !mounted) return;
      if (await state.renameFolder(folder, name)) {
        if (mounted) setState(() => _view = InFolder(state.organizer.findFolder(name) ?? name));
      } else if (mounted) {
        showMessage(context, 'A folder called "$name" already exists.');
      }
    } else if (action == 'delete') {
      final ok = await confirm(
        context,
        title: 'Delete "$folder"?',
        body: 'Only the folder goes. The files inside stay in W3Converter, under All.',
        yes: 'Delete',
        destructive: true,
      );
      if (!ok) return;
      await state.deleteFolder(folder);
      if (mounted) setState(() => _view = const AllFiles());
    }
  }

  void _stopSearch() {
    setState(() {
      _searching = false;
      _query.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final folders = state.organizer.folders;
    final tags = state.organizer.tags;

    // A folder or tag that was renamed or removed elsewhere drops back to All.
    final view = _view;
    if (view is InFolder && !folders.contains(view.name)) _view = const AllFiles();
    if (_tag != null && !tags.contains(_tag)) _tag = null;

    final visible = _visible(state);
    int count(bool Function(SavedFile) test) => state.files.where(test).length;

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _stopSearch();
      },
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(
                  key: const Key('search'),
                  controller: _query,
                  autofocus: true,
                  decoration: const InputDecoration(hintText: 'Search names, folders, tags', border: InputBorder.none),
                  onChanged: (_) => setState(() {}),
                )
              : const Text('Files'),
          leading: _searching
              ? IconButton(tooltip: 'Close search', icon: const Icon(Icons.arrow_back), onPressed: _stopSearch)
              : null,
          actions: [
            if (!_searching)
              IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _searching = true),
              )
            else if (_query.text.isNotEmpty)
              IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_query.clear)),
            PopupMenuButton<FileSort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => [
                for (final s in FileSort.values)
                  CheckedPopupMenuItem(value: s, checked: s == _sort, child: Text(s.label)),
              ],
            ),
            IconButton(
              tooltip: 'New folder',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _newFolder,
            ),
          ],
        ),
        body: SafeArea(
          child: !state.filesLoaded
              ? const Center(child: CircularProgressIndicator())
              : state.files.isEmpty && folders.isEmpty
              ? const _Empty()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          _ViewChip(
                            label: 'All · ${state.files.length}',
                            icon: Icons.description_outlined,
                            selected: _view is AllFiles,
                            onTap: () => setState(() => _view = const AllFiles()),
                          ),
                          _ViewChip(
                            label: 'Favourites · ${count((f) => state.metaOf(f).favourite)}',
                            icon: Icons.star_outline,
                            selected: _view is Favourites,
                            onTap: () => setState(() => _view = const Favourites()),
                          ),
                          _ViewChip(
                            label: 'Recently opened',
                            icon: Icons.history,
                            selected: _view is RecentlyOpened,
                            onTap: () => setState(() => _view = const RecentlyOpened()),
                          ),
                          for (final f in folders)
                            _ViewChip(
                              key: ValueKey('folder-$f'),
                              label: '$f · ${count((s) => state.metaOf(s).folder == f)}',
                              icon: Icons.folder_outlined,
                              selected: _view is InFolder && (_view as InFolder).name == f,
                              onTap: () => setState(() => _view = InFolder(f)),
                              onLongPress: () => _folderActions(f),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: ActionChip(
                              avatar: const Icon(Icons.add, size: 18),
                              label: const Text('Folder'),
                              onPressed: _newFolder,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (tags.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            for (final t in tags)
                              Padding(
                                padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                                child: FilterChip(
                                  label: Text('#$t'),
                                  visualDensity: VisualDensity.compact,
                                  selected: _tag == t,
                                  onSelected: (on) => setState(() => _tag = on ? t : null),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (_view case InFolder(:final name))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
                        child: Row(
                          children: [
                            Icon(Icons.folder, color: theme.colorScheme.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                name,
                                style: theme.textTheme.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              key: const Key('folder-menu'),
                              tooltip: 'Folder options',
                              icon: const Icon(Icons.more_horiz),
                              onPressed: () => _folderActions(name),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: state.refreshFiles,
                        child: visible.isEmpty
                            ? ListView(
                                padding: const EdgeInsets.all(32),
                                children: [
                                  Text(_emptyText(), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                                ],
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                                itemCount: visible.length + 1,
                                itemBuilder: (context, i) {
                                  if (i == visible.length) {
                                    return Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                                      child: Text(
                                        'These files are inside W3Converter. Use "Save to phone" to put a copy in Downloads or another folder.',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    );
                                  }
                                  return FileRow(file: visible[i]);
                                },
                              ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  String _emptyText() {
    if (_query.text.trim().isNotEmpty) return 'Nothing matches "${_query.text.trim()}".';
    if (_tag != null) return 'No files here with the tag #$_tag.';
    return switch (_view) {
      AllFiles() => 'No files yet.',
      Favourites() => 'Tap the star on a file to keep it here.',
      RecentlyOpened() => 'Files you open will show up here.',
      InFolder() => 'This folder is empty. Use "Move to folder" in a file\'s menu to put files here.',
    };
  }
}

class _ViewChip extends StatelessWidget {
  const _ViewChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
      child: GestureDetector(
        onLongPress: onLongPress,
        child: ChoiceChip(
          avatar: Icon(icon, size: 18),
          showCheckmark: false,
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IconBadge(Icons.folder_open_outlined, size: 72),
            const SizedBox(height: 16),
            Text('No files yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'PDFs you scan, merge, compress or sign are kept here, on this phone only.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
