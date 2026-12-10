import 'package:drift/drift.dart' show Value;

import '../database/app_database.dart';
import '../notifications/reminder_alert_sync.dart';
import '../services/habit_patterns.dart';
import '../services/routine_from_habit.dart';
import 'buddy_plan.dart';
import 'buddy_plans.dart';

/// Puts a Buddy plan into the day, and takes it back out (Undo). Shared by
/// the AI chat and the planner that runs on the phone, so a plan is added
/// the same way whichever made it.
class BuddyPlanWriter {
  BuddyPlanWriter(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() clock;

  /// How many things a receipt from [add] stands for.
  static int count(Map receipt) => [
    'tasks',
    'reminders',
    'routines',
  ].fold(0, (n, k) => n + ((receipt[k] as List?)?.length ?? 0));

  /// Adds [plan]'s items: to-dos to Things, reminders (scheduled on the
  /// phone), and repeating items as routines. Returns what was made, for
  /// [remove].
  Future<Map<String, dynamic>> add(Map<String, dynamic> plan) async {
    final taskIds = <int>[], reminderIds = <int>[];
    final routines = <String>[];
    final reminders = <Reminder>[];
    // Repeating items become routines (their own plan, renewable).
    final oneOffs = <Map<String, dynamic>>[];
    for (final raw in (plan['items'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final days = repeatDays(item);
      final title = (item['title'] as String? ?? '').trim();
      if (days.isEmpty || title.isEmpty || item['kind'] == 'reminder') {
        oneOffs.add(item);
        continue;
      }
      final (h, m) = parseHm(item['time'] as String?) ?? (9, 0);
      final receipt = await RoutineFromHabit(db, clock: clock).create(
        RoutineSuggestion(title: title, weekdays: days, hour: h, minute: m),
      );
      routines.add(receipt.collectionId);
    }
    await db.transaction(() async {
      for (final item in oneOffs) {
        final title = (item['title'] as String? ?? '').trim();
        final day = DateTime.tryParse(item['date'] as String? ?? '');
        if (title.isEmpty || day == null) continue;
        final hm = RegExp(
          r'^(\d{1,2}):(\d{2})$',
        ).firstMatch((item['time'] as String? ?? '').trim());
        final at = hm == null
            ? DateTime(day.year, day.month, day.day)
            : DateTime(
                day.year,
                day.month,
                day.day,
                int.parse(hm.group(1)!).clamp(0, 23),
                int.parse(hm.group(2)!).clamp(0, 59),
              );
        if (item['kind'] == 'reminder') {
          final when = hm == null ? at.add(const Duration(hours: 9)) : at;
          final id = await db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: title.length > 300 ? title.substring(0, 300) : title,
              scheduledAt: when,
              alertSyncPending: const Value(true),
            ),
          );
          reminderIds.add(id);
          final r = await db.reminderDao.getReminderById(id);
          if (r != null) reminders.add(r);
        } else {
          final minutes = (item['minutes'] as num?)?.toInt();
          taskIds.add(
            await db.taskDao.insertTask(
              TaskTableCompanion.insert(
                title: title.length > 300 ? title.substring(0, 300) : title,
                plannedDate: Value(at),
                estimatedMinutes: Value(
                  minutes != null && minutes > 0 ? minutes : null,
                ),
              ),
            ),
          );
        }
      }
    });
    for (final r in reminders) {
      try {
        await scheduleReminderOnDevice(db, r);
      } catch (_) {
        // Saved; it will be scheduled on the next sync.
      }
    }
    final receipt = <String, dynamic>{
      'tasks': taskIds,
      'reminders': reminderIds,
      'routines': routines,
    };
    // Kept as a plan too, so Home can follow it and Things can mark it.
    if (plan['replan'] != true) {
      final id = await BuddyPlans(db, clock: clock).save(plan, receipt);
      if (id != null) receipt['plan'] = id;
    }
    return receipt;
  }

  /// Removes everything [receipt] made.
  Future<void> remove(Map receipt) async {
    final plan = receipt['plan'];
    if (plan is String) await BuddyPlans(db, clock: clock).remove(plan);
    for (final id in (receipt['tasks'] as List? ?? const [])) {
      await db.taskDao.deleteTask(id as int);
    }
    for (final id in (receipt['reminders'] as List? ?? const [])) {
      await db.reminderDao.deleteReminder(id as int);
    }
    for (final id in (receipt['routines'] as List? ?? const [])) {
      await RoutineFromHabit(
        db,
        clock: clock,
      ).undo((collectionId: id as String, reminderIds: const <int>[]));
    }
  }
}
