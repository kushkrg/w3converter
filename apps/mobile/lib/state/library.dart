import 'dart:io';

import '../util/format.dart';

/// A finished file in the app's own folder.
class SavedFile {
  const SavedFile({required this.path, required this.bytes, required this.modified});

  final String path;
  final int bytes;
  final DateTime modified;

  String get name => path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);
}

/// The folder where W3Converter keeps what it makes. It lives inside the app's private
/// files (the FileProvider shares it only when the user taps Share or Open).
class Library {
  Library(this.folder);

  final Directory folder;

  Future<List<SavedFile>> list() async {
    if (!await folder.exists()) return [];
    final files = <SavedFile>[];
    await for (final e in folder.list()) {
      if (e is File && e.path.toLowerCase().endsWith('.pdf')) {
        final stat = await e.stat();
        files.add(SavedFile(path: e.path, bytes: stat.size, modified: stat.modified));
      }
    }
    files.sort((a, b) => b.modified.compareTo(a.modified));
    return files;
  }

  /// A path for a new file called [name] that does not overwrite anything:
  /// "Report.pdf", then "Report 2.pdf", "Report 3.pdf"…
  Future<String> newPath(String name) async {
    await folder.create(recursive: true);
    final base = safeFileName(name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), ''));
    var candidate = File('${folder.path}${Platform.pathSeparator}$base.pdf');
    var n = 2;
    while (await candidate.exists()) {
      candidate = File('${folder.path}${Platform.pathSeparator}$base $n.pdf');
      n++;
    }
    return candidate.path;
  }

  Future<String> rename(String path, String newName) async {
    final target = await newPath(newName);
    final renamed = await File(path).rename(target);
    return renamed.path;
  }

  Future<void> delete(String path) async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }
}
