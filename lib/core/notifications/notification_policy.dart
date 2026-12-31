import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Things due this close together come as one notification.
const notifyMoment = Duration(minutes: 10);

/// [items] grouped into moments: each starts at the earliest item not yet
/// in one and takes everything within [window] of it.
List<List<T>> byMoment<T>(
  Iterable<T> items,
  DateTime Function(T) at, {
  Duration window = notifyMoment,
}) {
  final sorted = [...items]..sort((a, b) => at(a).compareTo(at(b)));
  final out = <List<T>>[];
  for (final item in sorted) {
    if (out.isNotEmpty && at(item).difference(at(out.last.first)) <= window) {
      out.last.add(item);
    } else {
      out.add([item]);
    }
  }
  return out;
}

/// The night, when only medicine and alarms ring. Anything else with its
/// own time still arrives, silently; water waits for the morning.
class QuietHours {
  const QuietHours({
    this.on = true,
    this.from = 22 * 60 + 30,
    this.to = 7 * 60,
  });
  final bool on;

  /// Minutes after midnight; [from] may be later than [to].
  final int from, to;

  static const onKey = 'quiet_hours_on_v1';
  static const fromKey = 'quiet_hours_from_v1';
  static const toKey = 'quiet_hours_to_v1';

  static QuietHours read(SharedPreferences p) => QuietHours(
    on: p.getBool(onKey) ?? true,
    from: (p.getInt(fromKey) ?? 22 * 60 + 30).clamp(0, 1439),
    to: (p.getInt(toKey) ?? 7 * 60).clamp(0, 1439),
  );

  Future<void> save(SharedPreferences p) async {
    await p.setBool(onKey, on);
    await p.setInt(fromKey, from);
    await p.setInt(toKey, to);
  }

  QuietHours copyWith({bool? on, int? from, int? to}) =>
      QuietHours(on: on ?? this.on, from: from ?? this.from, to: to ?? this.to);

  bool covers(DateTime t) {
    if (!on || from == to) return false;
    final m = t.hour * 60 + t.minute;
    return from < to ? m >= from && m < to : m >= from || m < to;
  }
}

/// At most [perDay] notifications a day that aren't medicine, alarms,
/// promises or reminders Arun set. Each source (the brief, plans,
/// follow-ups, water) says what it plans; what already came today stays
/// counted, so a resync can't start the count again.
class NotifyBudget {
  NotifyBudget(this._prefs, this.now);

  final SharedPreferences _prefs;
  final DateTime now;

  static const perDay = 8;
  static const _key = 'notify_budget_v1';

  /// Reads the count fresh: a button tapped with Ascent closed may have
  /// changed it from another isolate.
  static Future<NotifyBudget> open(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return NotifyBudget(prefs, now);
  }

  Map<String, List<DateTime>> _read() {
    try {
      final raw = jsonDecode(_prefs.getString(_key) ?? '{}') as Map;
      return {
        for (final e in raw.entries)
          e.key as String: [
            for (final ms in e.value as List)
              DateTime.fromMillisecondsSinceEpoch(ms as int),
          ],
      };
    } catch (_) {
      return {};
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// When [source] already came today, oldest first.
  List<DateTime> sent(String source) => [
    for (final t in _read()[source] ?? const <DateTime>[])
      if (!t.isAfter(now) && _sameDay(t, now)) t,
  ]..sort();

  /// Everything the other sources have planned.
  List<DateTime> others(String source) => [
    for (final e in _read().entries)
      if (e.key != source) ...e.value,
  ];

  /// First come, first served: a source only gives way to those before it,
  /// so travel, nourish and water take what the rest leaves and never push a
  /// plan step out — all nudges share the same hard [perDay] ceiling.
  static const _order = [
    'brief',
    'plans',
    'followUps',
    'travel',
    'nourish',
    'water',
  ];

  /// How many more [source] may plan on [day].
  int left(String source, DateTime day) {
    final rank = _order.indexOf(source);
    assert(rank >= 0);
    var used = 0;
    for (final e in _read().entries) {
      final ahead = _order.indexOf(e.key) < rank;
      used += e.value
          .where((t) => _sameDay(t, day) && (ahead || !t.isAfter(now)))
          .length;
    }
    return (perDay - used).clamp(0, perDay);
  }

  /// The earliest of [items] that still fit each day, on top of what
  /// [source] has already [taken] in this pass.
  List<T> fit<T>(
    String source,
    List<T> items,
    DateTime Function(T) at, {
    List<DateTime> taken = const [],
  }) {
    final room = <DateTime, int>{};
    final out = <T>[];
    for (final item in [...items]..sort((a, b) => at(a).compareTo(at(b)))) {
      final t = at(item);
      final day = DateTime(t.year, t.month, t.day);
      final left = room[day] ??=
          this.left(source, day) - taken.where((x) => _sameDay(x, day)).length;
      if (left <= 0) continue;
      room[day] = left - 1;
      out.add(item);
    }
    return out;
  }

  /// Replaces what [source] has planned from now on.
  Future<void> plan(String source, Iterable<DateTime> times) async {
    final all = _read();
    all[source] = [...sent(source), ...times.where((t) => t.isAfter(now))];
    final today = DateTime(now.year, now.month, now.day);
    await _prefs.setString(
      _key,
      jsonEncode({
        for (final e in all.entries)
          e.key: [
            for (final t in e.value)
              if (!t.isBefore(today)) t.millisecondsSinceEpoch,
          ],
      }),
    );
  }
}
