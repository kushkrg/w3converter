import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:w3converter/state/library.dart';

void main() {
  late Directory dir;
  late Library lib;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('w3c');
    lib = Library(Directory('${dir.path}/W3Converter'));
  });

  tearDown(() => dir.delete(recursive: true));

  test('new names never overwrite', () async {
    final a = await lib.newPath('Report.pdf');
    expect(a.endsWith('/Report.pdf'), isTrue);
    await File(a).writeAsString('x');
    final b = await lib.newPath('Report');
    expect(b.endsWith('/Report 2.pdf'), isTrue);
    // Only ".pdf" is an extension here; other dots are part of the name.
    expect((await lib.newPath('Scan 09.12')).endsWith('/Scan 09.12.pdf'), isTrue);
  });

  test('lists PDFs newest first, renames and deletes', () async {
    final a = await lib.newPath('A');
    await File(a).writeAsString('a');
    await File(a).setLastModified(DateTime(2026, 1, 1));
    final b = await lib.newPath('B');
    await File(b).writeAsString('bb');
    await File('${lib.folder.path}/notes.txt').writeAsString('ignored');

    var files = await lib.list();
    expect(files.map((f) => f.name), ['B.pdf', 'A.pdf']);
    expect(files.first.bytes, 2);

    final renamed = await lib.rename(a, 'Contract signed');
    expect(renamed.endsWith('/Contract signed.pdf'), isTrue);
    await lib.delete(b);
    files = await lib.list();
    expect(files.map((f) => f.name), ['Contract signed.pdf']);
  });
}
