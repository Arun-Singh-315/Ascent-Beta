import '../../../core/medicine/medicine_service.dart';
import 'package:flutter/foundation.dart';
import '../../../core/database/app_database.dart';
import '../../../core/providers/database_provider.dart';
import '../../today/models/things_sections.dart';

/// What the Now card is showing (docs/PRODUCT.md §5.1).
enum NowFocusKind { session, overdueReminder, activity, allDone, empty }

/// The single answer to "what should I do now?".
@immutable
class NowFocus {
  const NowFocus._(
    this.kind, {
    this.activity,
    this.reminder,
    this.next,
    this.isLater = false,
    this.group = const [],
  });

  const NowFocus.session() : this._(NowFocusKind.session);
  const NowFocus.reminder(Reminder r, {TodayActivityItem? next})
    : this._(NowFocusKind.overdueReminder, reminder: r, next: next);
  const NowFocus.activity(
    TodayActivityItem a, {
    TodayActivityItem? next,
    bool isLater = false,
    List<TodayActivityItem> group = const [],
  }) : this._(
         NowFocusKind.activity,
         activity: a,
         next: next,
         isLater: isLater,
         group: group,
       );
  const NowFocus.allDone() : this._(NowFocusKind.allDone);
  const NowFocus.empty() : this._(NowFocusKind.empty);

  final NowFocusKind kind;
  final TodayActivityItem? activity;
  final Reminder? reminder;

  /// The item after this one, shown as a quiet "Then" line.
  final TodayActivityItem? next;

  /// True when nothing is due yet and [activity] is the next scheduled item.
  final bool isLater;

  /// Medicine doses due at the same time as [activity] (itself included),
  /// shown together as "3 medicines · Take all". Empty for anything else.
  final List<TodayActivityItem> group;
}

/// Picks the Now card's focus. Pure, so it can be unit tested.
///
/// Priority: running/paused session → overdue activity → overdue reminder →
/// due medicine → due/unscheduled activity (earliest first) → next scheduled
/// activity → all done → empty.
NowFocus resolveNowFocus({
  required List<TodayActivityItem> activities,
  required List<Reminder> reminders,
  required bool hasLiveSession,
  required DateTime now,
}) {
  if (hasLiveSession) return const NowFocus.session();

  final pending = activities
      .where((a) => a.status != TodayActivityStatus.done && isOnTodayList(a))
      .toList();

  bool isFuture(TodayActivityItem a) =>
      a.scheduledTime != null && a.scheduledTime!.isAfter(now);

  int byTime(TodayActivityItem a, TodayActivityItem b) {
    final at = a.scheduledTime, bt = b.scheduledTime;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return at.compareTo(bt);
  }

  final overdue = pending.where((a) => a.isOverdue).toList()..sort(byTime);
  final due = pending.where((a) => !a.isOverdue && !isFuture(a)).toList()
    ..sort((a, b) {
      final am = a.sourceType == 'medicine', bm = b.sourceType == 'medicine';
      if (am != bm) return am ? -1 : 1;
      return byTime(a, b);
    });
  final later = pending.where((a) => !a.isOverdue && isFuture(a)).toList()
    ..sort(byTime);
  final ordered = [...overdue, ...due, ...later];

  // Doses at the same minute are one moment ("3 medicines at 8:00 AM").
  List<TodayActivityItem> slotOf(TodayActivityItem a) {
    final at = a.scheduledTime;
    if (a.sourceType != 'medicine' || at == null) return [a];
    return [
      for (final x in ordered)
        if (x.sourceType == 'medicine' &&
            x.scheduledTime != null &&
            x.scheduledTime!.difference(at).inMinutes == 0)
          x,
    ];
  }

  // "Then" is the next different thing, never another dose of this slot.
  TodayActivityItem? after(List<TodayActivityItem> current) {
    for (final a in ordered) {
      if (!current.any((c) => identical(c, a))) return a;
    }
    return null;
  }

  NowFocus focusOn(TodayActivityItem a, {bool isLater = false}) {
    final slot = slotOf(a);
    return NowFocus.activity(
      a,
      next: after(slot),
      isLater: isLater,
      group: slot.length > 1 ? slot : const [],
    );
  }

  if (overdue.isNotEmpty) return focusOn(overdue.first);

  final linkedTaskIds = {
    for (final a in activities)
      if (a.linkedTaskId != null) a.linkedTaskId!,
  };
  final overdueReminders =
      reminders
          .where(
            (r) =>
                r.isActive &&
                r.scheduledAt.isBefore(now) &&
                !MedicineService.isDoseReminder(r.title, r.linkedTaskId) &&
                (r.linkedTaskId == null ||
                    !linkedTaskIds.contains(r.linkedTaskId)),
          )
          .toList()
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  if (overdueReminders.isNotEmpty) {
    return NowFocus.reminder(
      overdueReminders.first,
      next: ordered.isEmpty ? null : ordered.first,
    );
  }

  if (due.isNotEmpty) return focusOn(due.first);
  if (later.isNotEmpty) return focusOn(later.first, isLater: true);
  if (activities.any(isOnTodayList)) return const NowFocus.allDone();
  return const NowFocus.empty();
}

/// How far through its time block [a] is at [now]: the share done (0–1)
/// and whole minutes left, or null outside a block (no time, no duration,
/// not started yet or already over).
({double progress, int minutesLeft})? nowBlockProgress(
  TodayActivityItem a,
  DateTime now,
) {
  final at = a.scheduledTime, length = a.targetMinutes ?? 0;
  if (at == null || length <= 0 || now.isBefore(at)) return null;
  final end = at.add(Duration(minutes: length));
  if (!now.isBefore(end)) return null;
  final done = now.difference(at).inSeconds / (length * 60);
  final left = (end.difference(now).inSeconds / 60).ceil();
  return (progress: done.clamp(0.0, 1.0), minutesLeft: left);
}

/// The quiet "Then …" line: "Then Gym · in 12 min" when it starts within
/// three hours, else "Then Gym, 6:30 PM", or just "Then Gym" with no time.
String thenLabel(
  TodayActivityItem next,
  DateTime now,
  String Function(DateTime) clock,
) {
  final at = next.scheduledTime;
  if (at == null) return 'Then ${next.title}';
  final mins = (at.difference(now).inSeconds / 60).ceil();
  if (mins <= 0 || mins > 180) return 'Then ${next.title}, ${clock(at)}';
  if (mins < 60) return 'Then ${next.title} · in $mins min';
  final h = mins ~/ 60, m = mins % 60;
  return 'Then ${next.title} · in ${m == 0 ? '$h h' : '$h h $m min'}';
}
