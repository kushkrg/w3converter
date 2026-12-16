import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:w3converter/util/format.dart';
import 'package:w3converter/version.dart';

void main() {
  test('formatBytes', () {
    expect(formatBytes(512), '512 bytes');
    expect(formatBytes(2048), '2 KB');
    expect(formatBytes(1536 * 1024), '1.5 MB');
    expect(formatBytes(250 * 1024 * 1024), '250 MB');
  });

  test('savedPercent never goes negative', () {
    expect(savedPercent(1000, 600), 40);
    expect(savedPercent(1000, 1200), 0);
    expect(savedPercent(0, 10), 0);
  });

  test('formatWhen', () {
    final now = DateTime(2026, 12, 16, 18);
    expect(formatWhen(DateTime(2026, 12, 16, 9, 5), now: now), 'Today 09:05');
    expect(formatWhen(DateTime(2026, 12, 15, 9), now: now), 'Yesterday');
    expect(formatWhen(DateTime(2026, 3, 3), now: now), '3 Mar');
    expect(formatWhen(DateTime(2025, 3, 3), now: now), '3 Mar 2025');
  });

  test('file names', () {
    expect(baseName('/a/b/Report final.pdf'), 'Report final');
    expect(safeFileName('a/b:c?'), 'a b c');
    expect(safeFileName('   '), 'Document');
  });

  test('version shown in Settings matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });
}
