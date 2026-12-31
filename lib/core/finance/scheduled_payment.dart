import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../notifications/reminder_alert_sync.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/uuid.dart';
import 'fin_merchants.dart';

/// Real-life scheduled financial commitment kind.
enum ScheduledPaymentKind {
  sip('SIP', 'Investment', FinCategory.investments),
  creditCard('Credit card', 'Card bill', FinCategory.bills),
  paySomeone('Pay someone', 'Person', FinCategory.people),
  bill('Bill', 'Utility / bill', FinCategory.bills),
  emi('EMI', 'Loan / EMI', FinCategory.bills);

  const ScheduledPaymentKind(this.label, this.shortLabel, this.finCategory);
  final String label;
  final String shortLabel;
  final String finCategory;

  static ScheduledPaymentKind fromName(String? raw) => values.firstWhere(
    (k) => k.name == raw,
    orElse: () => ScheduledPaymentKind.bill,
  );
}

/// How a scheduled payment repeats after being marked paid or skipped.
enum ScheduledRepeat {
  once('Once'),
  monthly('Monthly'),
  quarterly('Quarterly'),
  yearly('Yearly');

  const ScheduledRepeat(this.label);
  final String label;

  static ScheduledRepeat fromName(String? raw) => values.firstWhere(
    (r) => r.name == raw,
    orElse: () => ScheduledRepeat.monthly,
  );
}

/// A user-managed recurring or one-time financial commitment (SIP, credit card
/// bill, paying someone on a date, EMI, or utility bill).
///
/// Persisted locally in `SharedPreferences` (zero destructive Drift migration)
/// with UUID key, timestamps, and linked Ascent reminders for reliable alerts.
@immutable
class ScheduledPayment {
  const ScheduledPayment({
    required this.id,
    required this.title,
    required this.kind,
    required this.amountMinor,
    required this.dueDate,
    this.repeat = ScheduledRepeat.monthly,
    this.remindDaysBefore = 1,
    this.note = '',
    this.settled = false,
    this.lastPaidAt,
    this.linkedReminderId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final ScheduledPaymentKind kind;
  final int amountMinor;
  final DateTime dueDate;
  final ScheduledRepeat repeat;
  final int remindDaysBefore;
  final String note;
  final bool settled;
  final DateTime? lastPaidAt;
  final int? linkedReminderId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Pure date without time-of-day.
  DateTime get dueDay => DateTime(dueDate.year, dueDate.month, dueDate.day);

  ScheduledPayment copyWith({
    String? title,
    ScheduledPaymentKind? kind,
    int? amountMinor,
    DateTime? dueDate,
    ScheduledRepeat? repeat,
    int? remindDaysBefore,
    String? note,
    bool? settled,
    DateTime? lastPaidAt,
    int? linkedReminderId,
    bool clearReminderId = false,
    DateTime? updatedAt,
  }) => ScheduledPayment(
    id: id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    amountMinor: amountMinor ?? this.amountMinor,
    dueDate: dueDate ?? this.dueDate,
    repeat: repeat ?? this.repeat,
    remindDaysBefore: remindDaysBefore ?? this.remindDaysBefore,
    note: note ?? this.note,
    settled: settled ?? this.settled,
    lastPaidAt: lastPaidAt ?? this.lastPaidAt,
    linkedReminderId: clearReminderId
        ? null
        : (linkedReminderId ?? this.linkedReminderId),
    createdAt: createdAt,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'amountMinor': amountMinor,
    'dueDate': dueDay.toIso8601String(),
    'repeat': repeat.name,
    'remindDaysBefore': remindDaysBefore,
    'note': note,
    'settled': settled,
    if (lastPaidAt != null) 'lastPaidAt': lastPaidAt!.toIso8601String(),
    if (linkedReminderId != null) 'linkedReminderId': linkedReminderId,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  static ScheduledPayment? fromJson(Map<String, dynamic> m) {
    final id = m['id'] as String?;
    final title = (m['title'] as String? ?? '').trim();
    final rawDate = m['dueDate'] as String?;
    final due = rawDate == null ? null : DateTime.tryParse(rawDate);
    if (id == null || title.isEmpty || due == null) return null;
    final now = DateTime.now();
    return ScheduledPayment(
      id: id,
      title: title,
      kind: ScheduledPaymentKind.fromName(m['kind'] as String?),
      amountMinor: (m['amountMinor'] as num?)?.round() ?? 0,
      dueDate: DateTime(due.year, due.month, due.day),
      repeat: ScheduledRepeat.fromName(m['repeat'] as String?),
      remindDaysBefore:
          (m['remindDaysBefore'] as num?)?.round().clamp(0, 14) ?? 1,
      note: (m['note'] as String? ?? '').trim(),
      settled: m['settled'] == true,
      lastPaidAt: m['lastPaidAt'] is String
          ? DateTime.tryParse(m['lastPaidAt'] as String)
          : null,
      linkedReminderId: (m['linkedReminderId'] as num?)?.round(),
      createdAt: m['createdAt'] is String
          ? (DateTime.tryParse(m['createdAt'] as String) ?? now)
          : now,
      updatedAt: m['updatedAt'] is String
          ? (DateTime.tryParse(m['updatedAt'] as String) ?? now)
          : now,
    );
  }
}

/// Advances [date] by one [repeat] cycle with safe month-end clamping
/// (e.g. Jan 31 → Feb 28/29 instead of overflowing into March).
DateTime advanceScheduledDate(DateTime date, ScheduledRepeat repeat) {
  int daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;
  switch (repeat) {
    case ScheduledRepeat.once:
      return DateTime(date.year, date.month, date.day);
    case ScheduledRepeat.monthly:
      final nextMonth = date.month == 12 ? 1 : date.month + 1;
      final nextYear = date.month == 12 ? date.year + 1 : date.year;
      final clampedDay = date.day.clamp(1, daysInMonth(nextYear, nextMonth));
      return DateTime(nextYear, nextMonth, clampedDay);
    case ScheduledRepeat.quarterly:
      final totalM = date.month + 3;
      final nextYear = date.year + (totalM - 1) ~/ 12;
      final nextMonth = ((totalM - 1) % 12) + 1;
      final clampedDay = date.day.clamp(1, daysInMonth(nextYear, nextMonth));
      return DateTime(nextYear, nextMonth, clampedDay);
    case ScheduledRepeat.yearly:
      final nextYear = date.year + 1;
      final clampedDay = date.day.clamp(1, daysInMonth(nextYear, date.month));
      return DateTime(nextYear, date.month, clampedDay);
  }
}

/// Days between today and [item.dueDay] (negative when overdue).
int daysUntilPayment(ScheduledPayment item, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return item.dueDay.difference(today).inDays;
}

/// Normalized monthly committed totals split into SIPs, Bills/Cards/EMIs,
/// and Pay-someone obligations.
({int sipMinor, int billsMinor, int peopleMinor, int totalMinor})
scheduledMonthlyTotals(List<ScheduledPayment> items) {
  int monthlyShare(ScheduledPayment p) => switch (p.repeat) {
    ScheduledRepeat.monthly => p.amountMinor,
    ScheduledRepeat.quarterly => p.amountMinor ~/ 3,
    ScheduledRepeat.yearly => p.amountMinor ~/ 12,
    ScheduledRepeat.once => p.amountMinor,
  };
  var sip = 0;
  var bills = 0;
  var people = 0;
  for (final p in items) {
    if (p.settled) continue;
    final m = monthlyShare(p);
    switch (p.kind) {
      case ScheduledPaymentKind.sip:
        sip += m;
      case ScheduledPaymentKind.paySomeone:
        people += m;
      case ScheduledPaymentKind.creditCard:
      case ScheduledPaymentKind.bill:
      case ScheduledPaymentKind.emi:
        bills += m;
    }
  }
  return (
    sipMinor: sip,
    billsMinor: bills,
    peopleMinor: people,
    totalMinor: sip + bills + people,
  );
}

/// Human-friendly due label ("Overdue 2d", "Due today", "Tomorrow", "In 4d", "10 Jan").
String formatDueShort(ScheduledPayment item, DateTime now) {
  if (item.settled) return 'Paid';
  final d = daysUntilPayment(item, now);
  if (d < 0) return 'Overdue ${d.abs()}d';
  if (d == 0) return 'Due today';
  if (d == 1) return 'Tomorrow';
  if (d <= 7) return 'In ${d}d';
  return DateFormat('d MMM').format(item.dueDay);
}

const _prefsKey = 'money_scheduled_payments_v1';

/// Synchronizes one deduplicated Ascent reminder for [item] at 9:30 am on
/// `dueDate - remindDaysBefore` (cancels if settled). Returns the new
/// `reminderId` (or `null`).
Future<int?> syncScheduledPaymentReminder(
  AppDatabase db,
  ScheduledPayment item,
) async {
  try {
    if (item.linkedReminderId != null) {
      await db.reminderDao.deleteReminder(item.linkedReminderId!);
    }
    if (item.settled) return null;

    final fireDay = item.dueDay.subtract(
      Duration(days: item.remindDaysBefore.clamp(0, 14)),
    );
    final at = DateTime(fireDay.year, fireDay.month, fireDay.day, 9, 30);
    if (!at.isAfter(DateTime.now())) {
      return null;
    }

    final rupeesText = item.amountMinor > 0
        ? ' · ₹${NumberFormat('#,##,##0', 'en_IN').format(item.amountMinor / 100)}'
        : '';
    final whenLabel = item.remindDaysBefore == 0
        ? 'due today'
        : item.remindDaysBefore == 1
        ? 'due tomorrow'
        : 'due ${DateFormat('d MMM').format(item.dueDay)}';
    final prefix = switch (item.kind) {
      ScheduledPaymentKind.sip => 'SIP',
      ScheduledPaymentKind.creditCard => 'Card bill',
      ScheduledPaymentKind.paySomeone => 'Pay',
      ScheduledPaymentKind.emi => 'EMI',
      ScheduledPaymentKind.bill => 'Bill',
    };
    final id = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: '$prefix: ${item.title}$rupeesText ($whenLabel)',
        scheduledAt: at,
        isActive: const Value(true),
        alertSyncPending: const Value(true),
      ),
    );
    final r = await db.reminderDao.getReminderById(id);
    if (r != null) await scheduleReminderOnDevice(db, r);
    return id;
  } catch (_) {
    // Non-fatal: payment remains saved locally even if alarm scheduling fails.
    return null;
  }
}

Future<void> removeScheduledPaymentReminder(
  AppDatabase db,
  int? reminderId,
) async {
  if (reminderId == null) return;
  try {
    await db.reminderDao.deleteReminder(reminderId);
  } catch (_) {}
}

class ScheduledPaymentsNotifier extends Notifier<List<ScheduledPayment>> {
  @override
  List<ScheduledPayment> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return _read(prefs.getString(_prefsKey));
  }

  List<ScheduledPayment> _read(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final e in list)
          if (e is Map) ?ScheduledPayment.fromJson(e.cast<String, dynamic>()),
      ]..sort((a, b) {
        if (a.settled != b.settled) return a.settled ? 1 : -1;
        return a.dueDay.compareTo(b.dueDay);
      });
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save(List<ScheduledPayment> next) async {
    final sorted = [...next]
      ..sort((a, b) {
        if (a.settled != b.settled) return a.settled ? 1 : -1;
        return a.dueDay.compareTo(b.dueDay);
      });
    state = sorted;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_prefsKey, jsonEncode([for (final x in sorted) x.toJson()]));
  }

  Future<ScheduledPayment> add({
    required String title,
    required ScheduledPaymentKind kind,
    required int amountMinor,
    required DateTime dueDate,
    ScheduledRepeat repeat = ScheduledRepeat.monthly,
    int remindDaysBefore = 1,
    String note = '',
  }) async {
    final now = DateTime.now();
    final item = ScheduledPayment(
      id: newUuid(),
      title: title.trim(),
      kind: kind,
      amountMinor: amountMinor,
      dueDate: DateTime(dueDate.year, dueDate.month, dueDate.day),
      repeat: repeat,
      remindDaysBefore: remindDaysBefore,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await _save([...state, item]);
    final remId = await syncScheduledPaymentReminder(
      ref.read(databaseProvider),
      item,
    );
    if (remId != null) {
      final withRem = item.copyWith(linkedReminderId: remId);
      await _save([
        for (final x in state)
          if (x.id == withRem.id) withRem else x,
      ]);
      return withRem;
    }
    return item;
  }

  Future<void> updateItem(ScheduledPayment updated) async {
    final remId = await syncScheduledPaymentReminder(
      ref.read(databaseProvider),
      updated,
    );
    final saved = remId == null
        ? updated.copyWith(clearReminderId: true, updatedAt: DateTime.now())
        : updated.copyWith(linkedReminderId: remId, updatedAt: DateTime.now());
    final next = [
      for (final x in state)
        if (x.id == saved.id) saved else x,
    ];
    await _save(next);
  }

  Future<ScheduledPayment?> deleteItem(String id) async {
    final target = state.where((x) => x.id == id).firstOrNull;
    if (target == null) return null;
    await _save(state.where((x) => x.id != id).toList());
    await removeScheduledPaymentReminder(
      ref.read(databaseProvider),
      target.linkedReminderId,
    );
    return target;
  }

  Future<void> restore(ScheduledPayment item) async {
    final filtered = state.where((x) => x.id != item.id).toList();
    final remId = await syncScheduledPaymentReminder(
      ref.read(databaseProvider),
      item.copyWith(clearReminderId: true),
    );
    final restored = remId == null
        ? item.copyWith(clearReminderId: true)
        : item.copyWith(linkedReminderId: remId);
    await _save([...filtered, restored]);
  }

  /// Marks [item] paid, logs a real expense transaction to Money (if amount > 0),
  /// and advances recurring commitments to the next cycle (or settles `once`).
  /// Returns `(previousItem, insertedTxnId)` for clean Undo.
  Future<(ScheduledPayment, int?)> markPaid(
    ScheduledPayment item, {
    bool logToMoney = true,
  }) async {
    final db = ref.read(databaseProvider);
    int? txId;
    if (logToMoney && item.amountMinor > 0) {
      txId = await db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: item.title,
          amount: item.amountMinor / 100.0,
          type: const Value('expense'),
          category: Value(item.kind.finCategory),
          date: DateTime.now(),
          notes: Value(
            item.note.isEmpty
                ? '${item.kind.label} payment'
                : '${item.kind.label} · ${item.note}',
          ),
        ),
      );
    }
    final nextItem = item.repeat == ScheduledRepeat.once
        ? item.copyWith(settled: true, lastPaidAt: DateTime.now())
        : item.copyWith(
            dueDate: advanceScheduledDate(item.dueDay, item.repeat),
            lastPaidAt: DateTime.now(),
          );
    await updateItem(nextItem);
    return (item, txId);
  }

  Future<void> undoPaid(ScheduledPayment previous, int? txId) async {
    if (txId != null) {
      await ref.read(databaseProvider).financeDao.deleteTransaction(txId);
    }
    await restore(previous);
  }

  Future<ScheduledPayment> skipCycle(ScheduledPayment item) async {
    final nextItem = item.repeat == ScheduledRepeat.once
        ? item.copyWith(settled: true)
        : item.copyWith(
            dueDate: advanceScheduledDate(item.dueDay, item.repeat),
          );
    await updateItem(nextItem);
    return item;
  }
}

final scheduledPaymentsProvider =
    NotifierProvider<ScheduledPaymentsNotifier, List<ScheduledPayment>>(
      ScheduledPaymentsNotifier.new,
    );
