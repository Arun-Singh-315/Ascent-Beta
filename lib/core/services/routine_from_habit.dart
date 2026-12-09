import '../database/app_database.dart';
import 'habit_patterns.dart';
import 'plan_collection_service.dart';

/// What making a routine created, so Undo can remove exactly that.
typedef RoutineReceipt = ({String collectionId, List<int> reminderIds});

/// Turns a [RoutineSuggestion] into a real routine: the next matching day
/// at its usual time, repeating on its weekdays for 30 days (renewable
/// like any plan), with a reminder at the start.
class RoutineFromHabit {
  RoutineFromHabit(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() clock;

  /// The first future moment on one of [s]'s weekdays at its time.
  static DateTime firstAt(RoutineSuggestion s, DateTime now) {
    for (var i = 0; i < 8; i++) {
      final d = DateTime(now.year, now.month, now.day + i, s.hour, s.minute);
      if (s.weekdays.contains(d.weekday) && d.isAfter(now)) return d;
    }
    throw StateError('No upcoming day for this routine');
  }

  Future<RoutineReceipt> create(RoutineSuggestion s) async {
    final now = clock();
    final at = firstAt(s, now);
    final before = {
      for (final r in await db.select(db.reminderTable).get()) r.id,
    };
    final id = await PlanCollectionService(db, clock: clock).save(
      title: s.title,
      items: [
        PlanItemDraft(
          title: s.title,
          at: at,
          recurrence: s.rule,
          customDays: s.rule == 'custom_days' ? s.weekdays : null,
          endDate: DateTime(at.year, at.month, at.day + 30),
        ),
      ],
      requestId: 'habit:${now.microsecondsSinceEpoch}',
    );
    final reminders = [
      for (final r in await db.select(db.reminderTable).get())
        if (!before.contains(r.id)) r.id,
    ];
    return (collectionId: id, reminderIds: reminders);
  }

  Future<void> undo(RoutineReceipt receipt) => PlanCollectionService(
    db,
    clock: clock,
  ).deleteCollection(receipt.collectionId);
}
