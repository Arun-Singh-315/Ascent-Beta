import '../database/app_database.dart';
import 'package:intl/intl.dart';
import 'notification_copy.dart';

/// The two silent notes of the day: what's on at 8:00 am, what's still open
/// at 8:30 pm. Nothing rings for either.
class DayNote {
  const DayNote(this.at, this.copy, this.payload);
  final DateTime at;
  final NotificationCopy copy;
  final String payload;
}

/// The morning brief for [day]: its things and the first timed one,
/// medicine times, reminders, bills in the next days and what is left from
/// before. [tasks] are open to-dos (hidden dose to-dos left out), [doses]
/// that day's open dose times, [reminders] the active ones. After a sick day
/// ([afterSick]) it asks how they are first. Null once 8:00 am has passed.
DayNote? morningBrief(
  DateTime day, {
  required DateTime now,
  List<Task> tasks = const [],
  Set<DateTime> doses = const {},
  List<Reminder> reminders = const [],
  bool afterSick = false,
  bool redact = false,
}) {
  final start = DateTime(day.year, day.month, day.day);
  final end = DateTime(day.year, day.month, day.day + 1);
  final at = DateTime(day.year, day.month, day.day, 8);
  if (!at.isAfter(now)) return null;
  final open = [
    for (final t in tasks)
      if (t.actualCompletedDate == null && !t.isArchived) t,
  ];
  bool on(DateTime? t) => t != null && !t.isBefore(start) && t.isBefore(end);
  final today = [
    for (final t in open)
      if (on(t.plannedDate)) t,
  ];
  final timed = [
    for (final t in today)
      if (t.plannedDate!.isAfter(start)) t.plannedDate!,
  ]..sort();
  final before = open.where((t) => t.plannedDate?.isBefore(start) ?? false);
  final bills = [
    for (final r in reminders)
      if (r.isActive &&
          isMoneyTitle(r.title) &&
          !r.scheduledAt.isBefore(start) &&
          r.scheduledAt.isBefore(DateTime(day.year, day.month, day.day + 4)))
        r,
  ]..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  final others = reminders.where(
    (r) =>
        r.isActive &&
        r.linkedTaskId == null &&
        !isMoneyTitle(r.title) &&
        on(r.scheduledAt),
  );
  String n(int c, String one, String many) => '$c ${c == 1 ? one : many}';
  final lines = [
    if (today.isNotEmpty)
      '${n(today.length, 'thing', 'things')}'
          '${timed.isEmpty ? '' : ' · first at ${notifyClock(timed.first)}'}',
    if (doses.isNotEmpty) n(doses.length, 'medicine time', 'medicine times'),
    if (others.isNotEmpty) n(others.length, 'reminder', 'reminders'),
    if (redact && bills.isNotEmpty)
      n(bills.length, 'payment this week', 'payments this week')
    else
      for (final b in bills.take(2))
        '${b.title} · ${on(b.scheduledAt) ? 'today' : DateFormat('EEE').format(b.scheduledAt)}',
    if (before.isNotEmpty) '${before.length} still open from before',
  ];
  return DayNote(
    at,
    notificationCopyFor(NotifyKind.brief, [
      NotifyItem(
        afterSick
            ? 'Feeling better today?'
            : '${DateFormat('EEEE').format(day)} at a glance',
      ),
      if (lines.isEmpty)
        const NotifyItem('Nothing planned yet')
      else
        for (final l in lines) NotifyItem(l),
    ]),
    '/morning-checkin',
  );
}

/// The evening wrap for [day]: the things planned for it that are still
/// open. Null when nothing is, or 8:30 pm has passed.
DayNote? eveningWrap(
  DateTime day, {
  required DateTime now,
  List<Task> tasks = const [],
  bool redact = false,
}) {
  final at = DateTime(day.year, day.month, day.day, 20, 30);
  if (!at.isAfter(now)) return null;
  final end = DateTime(day.year, day.month, day.day + 1);
  final open = [
    for (final t in tasks)
      if (t.actualCompletedDate == null &&
          !t.isArchived &&
          t.parentTaskId == null &&
          (t.plannedDate?.isBefore(end) ?? false))
        t,
  ]..sort((a, b) => b.plannedDate!.compareTo(a.plannedDate!));
  if (open.isEmpty) return null;
  return DayNote(
    at,
    notificationCopyFor(NotifyKind.wrap, [
      for (final t in open) NotifyItem(t.title),
    ], redact: redact),
    '/things',
  );
}
