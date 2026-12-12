/// A plan written once and lived on many days: its steps, which days it
/// runs, and how its day is laid out. Only today's steps ever become real
/// to-dos (see `PlanDays`), so a plan for 3 days or 3 months is the same
/// size. Pure, so it is cheap to check.
library;

import 'package:flutter/foundation.dart';

String ymdOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

(int, int)? _hm(String? s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch((s ?? '').trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  return h > 23 || min > 59 ? null : (h, min);
}

/// One step of a recipe. [fixed] pins it to a clock time ("Call mom at
/// 7"); otherwise it flows after the one before. [nice] steps are the first
/// to go when time runs short.
@immutable
class RecipeStep {
  const RecipeStep(
    this.title, {
    this.minutes,
    this.fixed,
    this.nice = false,
    this.notes,
  });
  final String title;
  final int? minutes;

  /// "HH:MM" when it happens at a set time.
  final String? fixed;
  final bool nice;

  /// Its parts as tick lines (micro steps), copied into each day's to-do.
  final String? notes;

  int get length => (minutes ?? 0) > 0 ? minutes! : 30;
  bool get isFixed => _hm(fixed) != null;

  RecipeStep copyWith({
    String? title,
    int? minutes,
    String? fixed,
    bool? nice,
    String? notes,
    bool clearFixed = false,
  }) => RecipeStep(
    title ?? this.title,
    minutes: minutes ?? this.minutes,
    fixed: clearFixed ? null : (fixed ?? this.fixed),
    nice: nice ?? this.nice,
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    'minutes': ?minutes,
    'fixed': ?fixed,
    if (nice) 'nice': true,
    'notes': ?notes,
  };

  static RecipeStep fromJson(Map m) => RecipeStep(
    (m['title'] as String? ?? '').trim(),
    minutes: (m['minutes'] as num?)?.toInt(),
    fixed: m['fixed'] as String?,
    nice: m['nice'] == true,
    notes: m['notes'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is RecipeStep &&
      other.title == title &&
      other.minutes == minutes &&
      other.fixed == fixed &&
      other.nice == nice &&
      other.notes == notes;

  @override
  int get hashCode => Object.hash(title, minutes, fixed, nice, notes);
}

/// How a plan repeats and lays out its day.
@immutable
class PlanRecipe {
  const PlanRecipe({
    required this.steps,
    required this.from,
    this.days = 1,
    this.weekdays = const {},
    this.start = '09:00',
    this.breakMinutes = 0,
    this.skip = const {},
  });

  final List<RecipeStep> steps;

  /// The first day it runs.
  final DateTime from;

  /// How many calendar days from [from] it covers (1 = just that day).
  final int days;

  /// Weekdays (1–7) it runs on; empty means every day.
  final Set<int> weekdays;

  /// When its flowing steps usually start ("HH:MM").
  final String start;

  /// Pause between flowing steps.
  final int breakMinutes;

  /// Days ("yyyy-MM-dd") marked "Not today".
  final Set<String> skip;

  DateTime get lastDay => _day(from).add(Duration(days: days - 1));

  /// Whether it is meant to run on [day] (not skipped).
  bool runsOn(DateTime day) {
    final d = _day(day);
    if (d.isBefore(_day(from)) || d.isAfter(lastDay)) return false;
    if (weekdays.isNotEmpty && !weekdays.contains(d.weekday)) return false;
    return !skip.contains(ymdOf(d));
  }

  /// Running days from the first up to [day] ("Day 6"), skipped days
  /// included so the count doesn't jump back.
  int dayNumber(DateTime day) {
    var n = 0;
    for (var d = _day(from); !d.isAfter(_day(day)); d = _next(d)) {
      if (weekdays.isEmpty || weekdays.contains(d.weekday)) n++;
    }
    return n;
  }

  /// All its running days (skipped ones included).
  int get totalDays => dayNumber(lastDay);

  /// The next day it runs on or after [day], or null when it is over.
  DateTime? nextDay(DateTime day) {
    for (var d = _day(day); !d.isAfter(lastDay); d = _next(d)) {
      if (runsOn(d)) return d;
    }
    return null;
  }

  static DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);

  PlanRecipe copyWith({
    List<RecipeStep>? steps,
    DateTime? from,
    int? days,
    Set<int>? weekdays,
    String? start,
    int? breakMinutes,
    Set<String>? skip,
  }) => PlanRecipe(
    steps: steps ?? this.steps,
    from: from ?? this.from,
    days: days ?? this.days,
    weekdays: weekdays ?? this.weekdays,
    start: start ?? this.start,
    breakMinutes: breakMinutes ?? this.breakMinutes,
    skip: skip ?? this.skip,
  );

  /// [day] marked "Not today" (or back on).
  PlanRecipe skipping(DateTime day, {bool on = true}) {
    final s = {...skip};
    on ? s.add(ymdOf(day)) : s.remove(ymdOf(day));
    return copyWith(skip: s);
  }

  Map<String, dynamic> toJson() => {
    'steps': [for (final s in steps) s.toJson()],
    'from': ymdOf(from),
    'days': days,
    if (weekdays.isNotEmpty) 'weekdays': weekdays.toList()..sort(),
    'start': start,
    if (breakMinutes > 0) 'break': breakMinutes,
    if (skip.isNotEmpty) 'skip': skip.toList()..sort(),
  };

  static PlanRecipe? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final from = DateTime.tryParse(raw['from'] as String? ?? '');
    if (from == null) return null;
    return PlanRecipe(
      steps: [
        for (final s in (raw['steps'] as List? ?? const []))
          if (s is Map) RecipeStep.fromJson(s),
      ],
      from: from,
      days: ((raw['days'] as num?)?.toInt() ?? 1).clamp(1, 3660),
      weekdays: {
        for (final w in (raw['weekdays'] as List? ?? const []))
          if (w is num && w >= 1 && w <= 7) w.toInt(),
      },
      start: _hm(raw['start'] as String?) == null
          ? '09:00'
          : raw['start'] as String,
      breakMinutes: ((raw['break'] as num?)?.toInt() ?? 0).clamp(0, 240),
      skip: {
        for (final s in (raw['skip'] as List? ?? const []))
          if (s is String) s,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlanRecipe &&
      listEquals(other.steps, steps) &&
      other.from == from &&
      other.days == days &&
      setEquals(other.weekdays, weekdays) &&
      other.start == start &&
      other.breakMinutes == breakMinutes &&
      setEquals(other.skip, skip);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(steps),
    from,
    days,
    Object.hashAll(weekdays.toList()..sort()),
    start,
    breakMinutes,
    Object.hashAll(skip.toList()..sort()),
  );
}

/// One step placed in a day.
@immutable
class PlacedStep {
  const PlacedStep(this.index, this.at, this.minutes);

  /// Its position in the recipe.
  final int index;
  final DateTime at;
  final int minutes;
  DateTime get end => at.add(Duration(minutes: minutes));

  @override
  bool operator ==(Object other) =>
      other is PlacedStep &&
      other.index == index &&
      other.at == at &&
      other.minutes == minutes;

  @override
  int get hashCode => Object.hash(index, at, minutes);

  @override
  String toString() => 'PlacedStep($index, $at, $minutes)';
}

/// A block of time something else already holds.
typedef Busy = ({DateTime from, DateTime to});

/// Lays out [items] (length in minutes, or a fixed start) from [start]:
/// fixed ones at their time, the rest one after another in order with
/// [gap] between them (a step listed after a fixed one comes after it),
/// never on top of a fixed one or anything in [busy].
/// Returns the start of each item, in the order given.
List<DateTime> packDay(
  List<({int minutes, DateTime? fixed})> items,
  DateTime start, {
  int gap = 0,
  List<Busy> busy = const [],
}) {
  final taken = <Busy>[
    ...busy,
    for (final i in items)
      if (i.fixed != null)
        (from: i.fixed!, to: i.fixed!.add(Duration(minutes: i.minutes))),
  ]..sort((a, b) => a.from.compareTo(b.from));
  final out = <DateTime>[];
  var cursor = start;
  for (final i in items) {
    if (i.fixed != null) {
      out.add(i.fixed!);
      // What comes after a fixed step flows after it, in order.
      final end = i.fixed!.add(Duration(minutes: i.minutes + gap));
      if (end.isAfter(cursor)) cursor = end;
      continue;
    }
    var at = cursor;
    // Step past anything it would run into.
    var moved = true;
    while (moved) {
      moved = false;
      for (final b in taken) {
        final end = at.add(Duration(minutes: i.minutes));
        if (at.isBefore(b.to) && end.isAfter(b.from)) {
          at = b.to;
          moved = true;
        }
      }
    }
    out.add(at);
    cursor = at.add(Duration(minutes: i.minutes + gap));
  }
  return out;
}

/// [recipe]'s steps placed on [day], flowing steps starting at [anchor]
/// (when you said "I'm up" or started) or else at the recipe's start.
/// Empty when it doesn't run that day. Sorted by time.
List<PlacedStep> layDay(
  PlanRecipe recipe,
  DateTime day, {
  DateTime? anchor,
  List<Busy> busy = const [],
}) {
  if (!recipe.runsOn(day)) return const [];
  final d = _day(day);
  final (sh, sm) = _hm(recipe.start) ?? (9, 0);
  final start = anchor ?? DateTime(d.year, d.month, d.day, sh, sm);
  final items = [
    for (final s in recipe.steps)
      (
        minutes: s.length,
        fixed: switch (_hm(s.fixed)) {
          (final h, final m) => DateTime(d.year, d.month, d.day, h, m),
          null => null,
        },
      ),
  ];
  final times = packDay(items, start, gap: recipe.breakMinutes, busy: busy);
  return [
    for (var i = 0; i < items.length; i++)
      PlacedStep(i, times[i], items[i].minutes),
  ]..sort((a, b) => a.at.compareTo(b.at));
}

/// A step of today as it stands, for moving the rest along.
typedef TodayStep = ({
  int id,
  DateTime? at,
  int minutes,
  bool fixed,
  bool done,
});

/// New start times for today's open, flowing steps when the first of them
/// starts at [anchor] instead: they all move by the same amount, keeping
/// the gaps you left, at least [gap] apart, and never on top of a fixed
/// step (they wait for it to end). Done and fixed steps stay. Steps that
/// don't move are left out.
Map<int, DateTime> reflow(
  List<TodayStep> steps,
  DateTime anchor, {
  int gap = 0,
}) {
  final open = [
    for (final s in steps)
      if (!s.done && !s.fixed && s.at != null) s,
  ]..sort((a, b) => a.at!.compareTo(b.at!));
  if (open.isEmpty) return const {};
  final busy = <Busy>[
    for (final s in steps)
      if (s.at != null && s.fixed && !s.done)
        (from: s.at!, to: s.at!.add(Duration(minutes: s.minutes))),
  ];
  final delta = anchor.difference(open.first.at!);
  final out = <int, DateTime>{};
  DateTime? cursor;
  for (final s in open) {
    var at = s.at!.add(delta);
    if (cursor != null && at.isBefore(cursor)) at = cursor;
    var moved = true;
    while (moved) {
      moved = false;
      for (final b in busy) {
        final end = at.add(Duration(minutes: s.minutes));
        if (at.isBefore(b.to) && end.isAfter(b.from)) {
          at = b.to;
          moved = true;
        }
      }
    }
    if (at != s.at) out[s.id] = at;
    cursor = at.add(Duration(minutes: s.minutes + gap));
  }
  return out;
}

/// Every open flowing step moved by [minutes] (the ◀ ▶ knob). Fixed and
/// done ones stay.
Map<int, DateTime> shiftOpen(List<TodayStep> steps, int minutes) => {
  for (final s in steps)
    if (!s.done && !s.fixed && s.at != null)
      s.id: s.at!.add(Duration(minutes: minutes)),
};
