import '../../../core/database/app_database.dart';
import '../../../core/providers/database_provider.dart';
import 'things_sections.dart';

/// One line of the day list.
sealed class DayEntry {
  const DayEntry(this.at);

  /// Time of day; null for "any time".
  final DateTime? at;
}

/// A to-do or timed activity.
class ThingEntry extends DayEntry {
  const ThingEntry(this.item, super.at);
  final TodayActivityItem item;
}

/// Every medicine dose due at one time, folded into a single line.
class MedicineEntry extends DayEntry {
  const MedicineEntry(this.doses, super.at);
  final List<TodayActivityItem> doses;
  int get taken =>
      doses.where((d) => d.status == TodayActivityStatus.done).length;
  String get slot => at == null
      ? 'any'
      : '${at!.hour.toString().padLeft(2, '0')}${at!.minute.toString().padLeft(2, '0')}';
}

/// A reminder that is not already shown with its to-do.
class ReminderEntry extends DayEntry {
  ReminderEntry(this.reminder) : super(reminder.scheduledAt);
  final Reminder reminder;
}

/// The red "Now" line between what's past and what's next.
class NowEntry extends DayEntry {
  const NowEntry(DateTime super.at);
}

/// The day as Things shows it: one list in time order (done items stay in
/// place, faded), "any time" items after it, and overdue ones on top.
class ThingsDay {
  const ThingsDay({
    required this.overdue,
    required this.timed,
    required this.anytime,
    required this.left,
    required this.done,
  });

  final List<TodayActivityItem> overdue;
  final List<DayEntry> timed;
  final List<DayEntry> anytime;
  final int left, done;

  bool get isEmpty => overdue.isEmpty && timed.isEmpty && anytime.isEmpty;

  /// Overdue to-dos that "Move all to today" can move.
  Iterable<int> get movableOverdueTaskIds => [
    for (final a in overdue)
      if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
  ];
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime? _timeOf(TodayActivityItem a) {
  final at = a.scheduledTime ?? a.plannedDate;
  if (at == null) return null;
  if (a.scheduledTime == null && at.hour == 0 && at.minute == 0) return null;
  return at;
}

/// Builds [day]'s list from its items and reminders. [now] places the Now
/// line (only when [day] is today). [query] filters by title.
ThingsDay buildThingsDay({
  required DateTime day,
  required DateTime now,
  required List<TodayActivityItem> items,
  required List<Reminder> reminders,
  String query = '',
}) {
  bool keep(TodayActivityItem a) => matchesThingsQuery(a, query);
  final isToday = _sameDay(day, now);
  final overdue = [
    for (final a in items)
      if (isToday &&
          a.isOverdue &&
          a.status != TodayActivityStatus.done &&
          keep(a))
        a,
  ];
  final rest = [
    for (final a in items)
      if (!overdue.contains(a) && !isAnytimeThing(a) && keep(a)) a,
  ];

  final timed = <DayEntry>[];
  final anytime = <DayEntry>[];
  // Medicine: one line per dose time.
  final medicine = <String, List<TodayActivityItem>>{};
  final medicineAt = <String, DateTime?>{};
  for (final a in rest) {
    final at = _timeOf(a);
    if (a.sourceType == 'medicine') {
      final k = at == null ? 'any' : '${at.hour}:${at.minute}';
      medicine.putIfAbsent(k, () => []).add(a);
      medicineAt[k] = at;
      continue;
    }
    (at == null ? anytime : timed).add(ThingEntry(a, at));
  }
  for (final e in medicine.entries) {
    final entry = MedicineEntry(e.value, medicineAt[e.key]);
    (entry.at == null ? anytime : timed).add(entry);
  }
  final taskIds = {for (final a in items) ?a.linkedTaskId};
  for (final r in reminders) {
    if (!r.isActive || !_sameDay(r.scheduledAt, day)) continue;
    if (r.linkedTaskId != null && taskIds.contains(r.linkedTaskId)) continue;
    if (query.isNotEmpty && !r.title.toLowerCase().contains(query)) continue;
    timed.add(ReminderEntry(r));
  }
  timed.sort((a, b) => a.at!.compareTo(b.at!));
  if (isToday && timed.isNotEmpty && query.isEmpty) {
    final i = timed.indexWhere((e) => e.at!.isAfter(now));
    timed.insert(i == -1 ? timed.length : i, NowEntry(now));
  }

  // "4 left · 7 done" counts things only; doses are counted in Medicine.
  final counted = [
    for (final a in [...overdue, ...rest])
      if (a.sourceType != 'medicine') a,
  ];
  final done = counted
      .where((a) => a.status == TodayActivityStatus.done)
      .length;
  return ThingsDay(
    overdue: overdue,
    timed: timed,
    anytime: anytime,
    left: counted.length - done,
    done: done,
  );
}
