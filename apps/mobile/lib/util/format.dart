/// "1.4 MB", "820 KB", "512 bytes".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes bytes';
  const units = ['KB', 'MB', 'GB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value >= 100 || unit == 0 ? value.round().toString() : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

/// How much smaller a file got, as a whole percent (never negative).
int savedPercent(int before, int after) {
  if (before <= 0 || after >= before) return 0;
  return ((before - after) * 100 / before).round();
}

String pagesLabel(int pages) => pages == 1 ? '1 page' : '$pages pages';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today 14:05", "Yesterday", "3 Dec", "3 Dec 2025".
String formatWhen(DateTime when, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(when.year, when.month, when.day);
  final diff = today.difference(day).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  if (diff == 0) return 'Today ${two(when.hour)}:${two(when.minute)}';
  if (diff == 1) return 'Yesterday';
  if (when.year == n.year) return '${when.day} ${_months[when.month - 1]}';
  return '${when.day} ${_months[when.month - 1]} ${when.year}';
}

/// A file name without its folder or ".pdf".
String baseName(String name) {
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  var base = slash >= 0 ? name.substring(slash + 1) : name;
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  return base;
}

/// Removes characters Android or other phones' file systems refuse in a name.
String safeFileName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final short = cleaned.length > 80 ? cleaned.substring(0, 80).trim() : cleaned;
  return short.isEmpty ? 'Document' : short;
}
