import 'package:flutter_test/flutter_test.dart';
import 'package:w3converter/util/page_ranges.dart';

void main() {
  group('parsePageRanges', () {
    test('single pages and ranges, in typed order', () {
      expect(parsePageRanges('1-3, 5', 10), [0, 1, 2, 4]);
      expect(parsePageRanges('5,1', 10), [4, 0]);
    });

    test('open ranges run to the start or end', () {
      expect(parsePageRanges('8-', 10), [7, 8, 9]);
      expect(parsePageRanges('-2', 10), [0, 1]);
    });

    test('a backwards range is reversed', () {
      expect(parsePageRanges('3-1', 5), [2, 1, 0]);
    });

    test('dashes and spaces people type are accepted', () {
      expect(parsePageRanges(' 1 – 2 ,, 4 ', 5), [0, 1, 3]);
    });

    test('mistakes give a message to show', () {
      expect(() => parsePageRanges('', 5), throwsFormatException);
      expect(() => parsePageRanges('0', 5), throwsFormatException);
      expect(() => parsePageRanges('6', 5), throwsA(predicate((e) => e is FormatException && e.message.contains('5 pages'))));
      expect(() => parsePageRanges('a-b', 5), throwsFormatException);
      expect(() => parsePageRanges('-', 5), throwsFormatException);
    });
  });

  test('splitEvery makes parts of the given size', () {
    expect(splitEvery(10, 4), [
      [0, 1, 2, 3],
      [4, 5, 6, 7],
      [8, 9],
    ]);
    expect(splitEvery(3, 1), [
      [0],
      [1],
      [2],
    ]);
  });

  test('describePages writes indexes back as ranges', () {
    expect(describePages([0, 1, 2, 4]), '1-3, 5');
    expect(describePages([6]), '7');
    expect(describePages([]), '');
  });
}
