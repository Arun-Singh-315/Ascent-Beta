import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'radar_parser.dart';

/// Turns what Life Radar finds into reminders Arun already knows: they show
/// in Things, ring before the due date, and repeat with the payment. One
/// reminder per thing, never a copy: a later message about the same thing
/// leaves the existing reminder alone.
class RadarReminders {
  RadarReminders(this.db, {DateTime Function()? clock, this.alert})
    : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  /// Schedules the phone alarm for a new reminder (the device sync in the
  /// app; left out in tests).
  final Future<void> Function(int reminderId)? alert;

  /// The reminder's title: "Anthropic · ₹2,399", or "Payment failed: …".
  static String titleFor(RadarSignal s) => switch (s.kind) {
    RadarKind.failedPayment =>
      s.amountMinor == null
          ? 'Payment failed${s.cardLast4 == null ? '' : ' · card ${s.cardLast4}'}'
          : 'Payment failed: ${s.label}',
    RadarKind.cardStatement => 'Pay ${s.label}',
    _ => s.label,
  };

  /// When it rings: the morning before the due date (10 am), or the due
  /// day at 9 am when that is already tomorrow. A failed payment rings in
  /// ten minutes. Null when it is already past.
  DateTime? ringAt(RadarSignal s, DateTime due) {
    final now = _clock();
    if (s.kind == RadarKind.failedPayment) {
      return now.add(const Duration(minutes: 10));
    }
    final dayBefore = DateTime(due.year, due.month, due.day - 1, 10);
    if (dayBefore.isAfter(now)) return dayBefore;
    final onTheDay = DateTime(due.year, due.month, due.day, 9);
    if (onTheDay.isAfter(now)) return onTheDay;
    return null;
  }

  /// Files [s]; the new reminder's id, or null when nothing was added
  /// (already there, past, or a failed payment older than a day).
  Future<int?> take(RadarSignal s, {required DateTime receivedAt}) async {
    final now = _clock();
    if (s.kind == RadarKind.failedPayment &&
        now.difference(receivedAt) > const Duration(days: 1)) {
      return null;
    }
    var due = s.dueDate;
    if (due == null) return null;
    // A repeating payment found in an older message: its next date from now.
    if (s.cycle != null) {
      due = nextDue(due, s.cycle!, DateTime(now.year, now.month, now.day));
    }
    final at = ringAt(s, due);
    if (at == null) return null;
    final title = titleFor(s);
    final existing = await (db.select(
      db.reminderTable,
    )..where((r) => r.title.equals(title) & r.isActive.equals(true))).get();
    if (existing.isNotEmpty) return null;
    final rule = switch (s.cycle) {
      RadarCycle.monthly => 'monthly:${at.day}',
      RadarCycle.weekly => 'weekly:${at.weekday}',
      _ => null,
    };
    final id = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: title,
        scheduledAt: at,
        alarmEnabled: const Value(true),
        alertSyncPending: const Value(true),
        repeatRule: Value(rule),
      ),
    );
    try {
      await alert?.call(id);
    } catch (_) {
      // The alarm is picked up on the next reminder sync.
    }
    return id;
  }
}
