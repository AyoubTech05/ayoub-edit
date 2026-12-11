import 'dart:io';

/// (total, available) system memory in MB from /proc/meminfo, or null when it
/// cannot be read. Reading it costs a few milliseconds and allocates nothing.
Future<(int, int)?> readMemMb() async {
  try {
    final List<String> lines = await File('/proc/meminfo').readAsLines();
    int? total, avail, free;
    for (final String l in lines) {
      final List<String> p = l.split(RegExp(r'\s+'));
      if (p.length < 2) continue;
      final int? kb = int.tryParse(p[1]);
      if (kb == null) continue;
      if (p[0] == 'MemTotal:') total = kb;
      if (p[0] == 'MemAvailable:') avail = kb;
      if (p[0] == 'MemFree:') free = kb;
    }
    if (total == null) return null;
    return (total ~/ 1024, (avail ?? free ?? total ~/ 4) ~/ 1024);
  } catch (_) {
    return null;
  }
}
