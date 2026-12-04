import 'package:flutter/foundation.dart';

import '../../../core/providers/database_provider.dart';
import '../../today/models/things_sections.dart';

/// What Home's Things section shows for today: overdue items from earlier
/// days (as one red line), and today's things (pending and done) split by
/// part of the day.
@immutable
class HomeThingsToday {
  const HomeThingsToday({
    required this.overdue,
    required this.parts,
    required this.done,
    required this.total,
  });

  final List<TodayActivityItem> overdue;

  /// What is left today, by part of the day.
  final List<(DayPart, List<TodayActivityItem>)> parts;

  final int done, total;

  /// What is left today, in order: by part of the day, then by time.
  List<TodayActivityItem> get left => [for (final p in parts) ...p.$2];

  /// Overdue tasks that "Move to today" can move.
  List<int> get movableOverdue => [
    for (final a in overdue)
      if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
  ];
}

bool _done(TodayActivityItem a) => a.status == TodayActivityStatus.done;

/// Builds [HomeThingsToday] from today's activities. Medicine doses live in
/// Life, and undated to-dos in Anytime, so neither shows here. Pure.
HomeThingsToday buildHomeThingsToday(List<TodayActivityItem> items) {
  final view = groupToday(
    items.where((a) => a.sourceType != 'medicine').toList(),
  );
  final todays = [
    ...view.today,
    ...view.completed.where((a) => !isAnytimeThing(a)),
  ];
  // In each part: what is left first, by time; done ones after.
  todays.sort((a, b) {
    final da = _done(a), db = _done(b);
    if (da != db) return da ? 1 : -1;
    final at = a.scheduledTime, bt = b.scheduledTime;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return at.compareTo(bt);
  });
  return HomeThingsToday(
    overdue: view.overdue,
    parts: groupByDayPart(todays.where((a) => !_done(a))),
    done: todays.where(_done).length,
    total: todays.length,
  );
}
