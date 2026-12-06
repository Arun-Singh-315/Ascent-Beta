/// Pure helpers for Home's Life list (see `life_rows_test.dart`).
library;

/// "1.8" litres, "2" when whole, "–" for none.
String litres(int ml) {
  if (ml <= 0) return '–';
  final l = ml / 1000;
  return l == l.roundToDouble() ? l.toStringAsFixed(0) : l.toStringAsFixed(1);
}

/// "₹350", "₹1.2k", "–" for nothing.
String rupees(num v) {
  if (v <= 0) return '–';
  if (v < 1000) return '₹${v.round()}';
  if (v < 100000) {
    final k = v / 1000;
    return '₹${k >= 10 ? k.round() : k.toStringAsFixed(1)}k'.replaceAll(
      '.0k',
      'k',
    );
  }
  String short(num x) =>
      (x >= 100 ? x.round().toString() : x.toStringAsFixed(1)).replaceAll(
        RegExp(r'\.0$'),
        '',
      );
  if (v < 10000000) return '₹${short(v / 100000)}L';
  return '₹${short(v / 10000000)}Cr';
}

/// Doses whose time has passed and are still not taken.
int missedDoses(Iterable<(String slot, bool taken)> doses, DateTime now) {
  var n = 0;
  for (final (slot, taken) in doses) {
    if (taken) continue;
    final p = slot.split(':');
    if (p.length != 2) continue;
    final at = DateTime(
      now.year,
      now.month,
      now.day,
      int.tryParse(p[0]) ?? 0,
      int.tryParse(p[1]) ?? 0,
    );
    if (at.add(const Duration(minutes: 30)).isBefore(now)) n++;
  }
  return n;
}

/// "All on track", "1 needs a look", or null with nothing to judge. Never
/// "0 of n".
String? onTrackLabel(List<bool> rows) {
  if (rows.isEmpty) return null;
  final off = rows.where((r) => !r).length;
  if (off == 0) return 'All on track';
  return '$off ${off == 1 ? 'needs' : 'need'} a look';
}
