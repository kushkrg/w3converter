/// Reads page lists the way people type them: "1-3, 5, 8-" (1-based, inclusive).
/// "8-" means page 8 to the end. Returns 0-based page indexes in the order typed.
///
/// Throws [FormatException] with a message fit to show the user.
List<int> parsePageRanges(String text, int pageCount) {
  final cleaned = text.replaceAll(RegExp(r'\s+'), '').replaceAll('–', '-').replaceAll('—', '-');
  if (cleaned.isEmpty) throw const FormatException('Type the pages you want, for example 1-3, 5.');
  final pages = <int>[];
  for (final part in cleaned.split(',')) {
    if (part.isEmpty) continue;
    final match = RegExp(r'^(\d*)-(\d*)$').firstMatch(part);
    int start;
    int end;
    if (match != null) {
      final a = match.group(1)!;
      final b = match.group(2)!;
      if (a.isEmpty && b.isEmpty) throw FormatException('"$part" is not a page range.');
      start = a.isEmpty ? 1 : int.parse(a);
      end = b.isEmpty ? pageCount : int.parse(b);
    } else if (RegExp(r'^\d+$').hasMatch(part)) {
      start = end = int.parse(part);
    } else {
      throw FormatException('"$part" is not a page number or range.');
    }
    if (start < 1 || end < 1) throw const FormatException('Pages start at 1.');
    if (start > pageCount || end > pageCount) {
      throw FormatException('This file has $pageCount ${pageCount == 1 ? 'page' : 'pages'}.');
    }
    if (start <= end) {
      for (var i = start; i <= end; i++) {
        pages.add(i - 1);
      }
    } else {
      for (var i = start; i >= end; i--) {
        pages.add(i - 1);
      }
    }
  }
  if (pages.isEmpty) throw const FormatException('Type the pages you want, for example 1-3, 5.');
  return pages;
}

/// Groups pages into parts of [size] pages: 10 pages in parts of 4 → [0-3], [4-7], [8-9].
List<List<int>> splitEvery(int pageCount, int size) {
  if (size < 1) throw ArgumentError.value(size, 'size');
  return [
    for (var start = 0; start < pageCount; start += size)
      [for (var i = start; i < start + size && i < pageCount; i++) i],
  ];
}

/// Writes indexes back as a short 1-based label: [0,1,2,4] → "1-3, 5".
String describePages(List<int> indexes) {
  if (indexes.isEmpty) return '';
  final parts = <String>[];
  var start = indexes.first;
  var prev = start;
  void flush() => parts.add(start == prev ? '${start + 1}' : '${start + 1}-${prev + 1}');
  for (final i in indexes.skip(1)) {
    if (i == prev + 1) {
      prev = i;
    } else {
      flush();
      start = prev = i;
    }
  }
  flush();
  return parts.join(', ');
}
