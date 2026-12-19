import 'dart:convert';
import 'dart:io';

/// What the user added to one file: its folder, tags, star and when it was last opened.
class FileMeta {
  FileMeta({this.folder, Set<String>? tags, this.favourite = false, this.opened}) : tags = tags ?? <String>{};

  String? folder;
  Set<String> tags;
  bool favourite;
  DateTime? opened;

  bool get isEmpty => folder == null && tags.isEmpty && !favourite && opened == null;

  Map<String, Object?> toJson() => {
    if (folder != null) 'folder': folder,
    if (tags.isNotEmpty) 'tags': tags.toList(),
    if (favourite) 'fav': true,
    if (opened != null) 'opened': opened!.toIso8601String(),
  };

  static FileMeta fromJson(Map<String, Object?> j) => FileMeta(
    folder: j['folder'] as String?,
    tags: {for (final t in (j['tags'] as List?) ?? const []) t as String},
    favourite: j['fav'] == true,
    opened: DateTime.tryParse(j['opened'] as String? ?? ''),
  );
}

/// Folders, tags, favourites and "recently opened" for the files in the library.
///
/// The PDFs themselves stay where they are; this is a small JSON file next to the library
/// folder, keyed by file name. Nothing here ever leaves the phone.
class Organizer {
  Organizer(this.file);

  final File file;

  final List<String> _folders = [];
  final Map<String, FileMeta> _meta = {};

  static const maxFolderName = 40;
  static const maxTag = 30;

  /// Folder names, in the order they were made.
  List<String> get folders => List.unmodifiable(_folders);

  /// Every tag in use, A to Z.
  List<String> get tags {
    final all = <String>{for (final m in _meta.values) ...m.tags}.toList();
    all.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return all;
  }

  FileMeta of(String name) => _meta[name] ?? FileMeta();

  Future<void> load() async => loadSync();

  void loadSync() {
    _folders.clear();
    _meta.clear();
    try {
      if (!file.existsSync()) return;
      final j = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      for (final f in (j['folders'] as List?) ?? const []) {
        if (f is String && f.isNotEmpty && !_folders.contains(f)) _folders.add(f);
      }
      final files = (j['files'] as Map?) ?? const {};
      for (final e in files.entries) {
        final m = FileMeta.fromJson((e.value as Map).cast<String, Object?>());
        if (m.folder != null && !_folders.contains(m.folder)) m.folder = null;
        if (!m.isEmpty) _meta[e.key as String] = m;
      }
    } catch (_) {
      // A damaged file only loses the organisation, never the PDFs: start fresh.
      _folders.clear();
      _meta.clear();
    }
  }

  Future<void> save() async {
    await file.parent.create(recursive: true);
    final j = {
      'version': 1,
      'folders': _folders,
      'files': {for (final e in _meta.entries) e.key: e.value.toJson()},
    };
    // Write a copy first, then swap it in, so a crash never leaves half a file.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(j), flush: true);
    await tmp.rename(file.path);
  }

  FileMeta _edit(String name) => _meta.putIfAbsent(name, FileMeta.new);

  void _tidy(String name) {
    if (_meta[name]?.isEmpty ?? false) _meta.remove(name);
  }

  // ------------------------------------------------------------------ folders

  /// The cleaned name, or null when it is empty.
  static String? cleanFolderName(String name) {
    var n = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (n.length > maxFolderName) n = n.substring(0, maxFolderName).trim();
    return n.isEmpty ? null : n;
  }

  /// The existing folder with this name, whatever its case.
  String? findFolder(String name) {
    final low = name.toLowerCase();
    for (final f in _folders) {
      if (f.toLowerCase() == low) return f;
    }
    return null;
  }

  /// Makes a folder and returns its name, or returns the folder that already has this name.
  String? addFolder(String name) {
    final n = cleanFolderName(name);
    if (n == null) return null;
    final existing = findFolder(n);
    if (existing != null) return existing;
    _folders.add(n);
    return n;
  }

  /// False when the name is empty or another folder has it.
  bool renameFolder(String from, String to) {
    final n = cleanFolderName(to);
    if (n == null || !_folders.contains(from)) return false;
    final clash = findFolder(n);
    if (clash != null && clash != from) return false;
    _folders[_folders.indexOf(from)] = n;
    for (final m in _meta.values) {
      if (m.folder == from) m.folder = n;
    }
    return true;
  }

  /// Removes the folder. Its files are kept and go back to "no folder".
  void deleteFolder(String name) {
    _folders.remove(name);
    for (final key in _meta.keys.toList()) {
      if (_meta[key]!.folder == name) {
        _meta[key]!.folder = null;
        _tidy(key);
      }
    }
  }

  void moveTo(String file, String? folder) {
    if (folder != null && !_folders.contains(folder)) return;
    _edit(file).folder = folder;
    _tidy(file);
  }

  // ------------------------------------------------------------------ tags, stars, opened

  static String? cleanTag(String tag) {
    var t = tag.replaceAll('#', '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > maxTag) t = t.substring(0, maxTag).trim();
    return t.isEmpty ? null : t;
  }

  void setTags(String file, Iterable<String> tags) {
    final known = this.tags;
    final out = <String>{};
    for (final raw in tags) {
      final t = cleanTag(raw);
      if (t == null) continue;
      // Reuse the spelling of a tag that already exists ("work" joins "Work").
      final same = [...known, ...out].where((k) => k.toLowerCase() == t.toLowerCase());
      out.add(same.isEmpty ? t : same.first);
    }
    _edit(file).tags = out;
    _tidy(file);
  }

  void setFavourite(String file, bool value) {
    _edit(file).favourite = value;
    _tidy(file);
  }

  void markOpened(String file, DateTime when) => _edit(file).opened = when;

  // ------------------------------------------------------------------ file changes

  void renamed(String from, String to) {
    final m = _meta.remove(from);
    if (m != null) _meta[to] = m;
  }

  void forget(String file) => _meta.remove(file);

  /// Drops what is kept for files that no longer exist. True when something changed.
  bool prune(Set<String> existing) {
    final gone = _meta.keys.where((k) => !existing.contains(k)).toList();
    for (final k in gone) {
      _meta.remove(k);
    }
    return gone.isNotEmpty;
  }
}
