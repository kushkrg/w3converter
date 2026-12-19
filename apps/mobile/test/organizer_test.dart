import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:w3converter/state/organizer.dart';

void main() {
  late Directory dir;
  late Organizer org;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('w3c');
    org = Organizer(File('${dir.path}/organizer.json'));
  });

  tearDown(() => dir.delete(recursive: true));

  test('folders: names are cleaned, unique, renamed and deleted without losing files', () {
    expect(org.addFolder('  Bills   2026 '), 'Bills 2026');
    expect(org.addFolder('bills 2026'), 'Bills 2026');
    expect(org.addFolder('   '), isNull);
    expect(org.addFolder('Work'), 'Work');
    expect(org.folders, ['Bills 2026', 'Work']);

    org.moveTo('a.pdf', 'Work');
    org.moveTo('b.pdf', 'Nope');
    expect(org.of('a.pdf').folder, 'Work');
    expect(org.of('b.pdf').folder, isNull);

    expect(org.renameFolder('Work', 'bills 2026'), isFalse);
    expect(org.renameFolder('Work', 'Office'), isTrue);
    expect(org.of('a.pdf').folder, 'Office');

    org.deleteFolder('Office');
    expect(org.folders, ['Bills 2026']);
    expect(org.of('a.pdf').folder, isNull);
  });

  test('tags reuse the spelling already in use', () {
    org.setTags('a.pdf', ['Work', '#ID ']);
    org.setTags('b.pdf', ['work', '', 'id']);
    expect(org.of('b.pdf').tags, {'Work', 'ID'});
    expect(org.tags, ['ID', 'Work']);
  });

  test('saves and loads, follows renames, forgets deleted files', () async {
    org.addFolder('Bills');
    org.moveTo('a.pdf', 'Bills');
    org.setFavourite('a.pdf', true);
    org.setTags('a.pdf', ['Tax']);
    org.markOpened('b.pdf', DateTime(2026, 12, 1, 9));
    org.renamed('a.pdf', 'c.pdf');
    await org.save();

    final again = Organizer(org.file);
    await again.load();
    expect(again.folders, ['Bills']);
    final c = again.of('c.pdf');
    expect((c.folder, c.favourite), ('Bills', true));
    expect(c.tags, {'Tax'});
    expect(again.of('a.pdf').isEmpty, isTrue);
    expect(again.of('b.pdf').opened, DateTime(2026, 12, 1, 9));

    expect(again.prune({'c.pdf'}), isTrue);
    expect(again.of('b.pdf').isEmpty, isTrue);
    expect(again.prune({'c.pdf'}), isFalse);
  });

  test('a damaged file starts fresh instead of failing', () async {
    await org.file.writeAsString('{not json');
    await org.load();
    expect(org.folders, isEmpty);
  });
}
