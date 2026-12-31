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

/// Whether money is owed to the user or owed by the user.
enum LedgerDirection {
  lent('Owed to me', 'They owe you'),
  borrowed('I owe', 'You owe them');

  const LedgerDirection(this.label, this.subtitle);
  final String label;
  final String subtitle;

  static LedgerDirection fromName(String? raw) => values.firstWhere(
    (d) => d.name == raw,
    orElse: () => LedgerDirection.lent,
  );
}

/// Real-life lent/borrowed entry for tracking informal splits & IOUs cleanly.
///
/// Persisted in `SharedPreferences` (zero migration) with UUID key, partial
/// settlements, optional due-date reminder sync, and full Undo support.
@immutable
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.person,
    required this.direction,
    required this.amountMinor,
    this.settledMinor = 0,
    this.note = '',
    this.dueDate,
    this.remindDaysBefore = 1,
    this.linkedReminderId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String person;
  final LedgerDirection direction;
  final int amountMinor;
  final int settledMinor;
  final String note;
  final DateTime? dueDate;
  final int remindDaysBefore;
  final int? linkedReminderId;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get remainingMinor => (amountMinor - settledMinor).clamp(0, amountMinor);
  bool get isSettled => remainingMinor <= 0;

  DateTime? get dueDay => dueDate == null
      ? null
      : DateTime(dueDate!.year, dueDate!.month, dueDate!.day);

  LedgerEntry copyWith({
    String? person,
    LedgerDirection? direction,
    int? amountMinor,
    int? settledMinor,
    String? note,
    DateTime? dueDate,
    bool clearDueDate = false,
    int? remindDaysBefore,
    int? linkedReminderId,
    bool clearReminderId = false,
    DateTime? updatedAt,
  }) => LedgerEntry(
    id: id,
    person: person ?? this.person,
    direction: direction ?? this.direction,
    amountMinor: amountMinor ?? this.amountMinor,
    settledMinor: settledMinor ?? this.settledMinor,
    note: note ?? this.note,
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
    remindDaysBefore: remindDaysBefore ?? this.remindDaysBefore,
    linkedReminderId: clearReminderId
        ? null
        : (linkedReminderId ?? this.linkedReminderId),
    createdAt: createdAt,
    updatedAt: updatedAt ?? DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'person': person,
    'direction': direction.name,
    'amountMinor': amountMinor,
    'settledMinor': settledMinor,
    'note': note,
    if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
    'remindDaysBefore': remindDaysBefore,
    if (linkedReminderId != null) 'linkedReminderId': linkedReminderId,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
    id: j['id'] as String,
    person: j['person'] as String,
    direction: LedgerDirection.fromName(j['direction'] as String?),
    amountMinor: (j['amountMinor'] as num).toInt(),
    settledMinor: (j['settledMinor'] as num?)?.toInt() ?? 0,
    note: (j['note'] as String?) ?? '',
    dueDate: j['dueDate'] != null
        ? DateTime.tryParse(j['dueDate'] as String)
        : null,
    remindDaysBefore: (j['remindDaysBefore'] as num?)?.toInt() ?? 1,
    linkedReminderId: (j['linkedReminderId'] as num?)?.toInt(),
    createdAt: DateTime.parse(j['createdAt'] as String),
    updatedAt:
        DateTime.tryParse((j['updatedAt'] as String?) ?? '') ?? DateTime.now(),
  );
}

/// Net balance summary across open entries.
({int owedToMeMinor, int iOweMinor, int netMinor}) peopleNetSummary(
  List<LedgerEntry> entries,
) {
  var owedToMe = 0;
  var iOwe = 0;
  for (final e in entries) {
    if (e.isSettled) continue;
    if (e.direction == LedgerDirection.lent) {
      owedToMe += e.remainingMinor;
    } else {
      iOwe += e.remainingMinor;
    }
  }
  return (owedToMeMinor: owedToMe, iOweMinor: iOwe, netMinor: owedToMe - iOwe);
}

/// Distinct known person names for live typeahead-while-typing suggestions.
List<String> knownLedgerPeople(List<LedgerEntry> entries) {
  final seen = <String>{};
  final out = <String>[];
  for (final e in entries) {
    final name = e.person.trim();
    if (name.isEmpty) continue;
    if (seen.add(name.toLowerCase())) out.add(name);
  }
  return out;
}

String formatLedgerDueShort(DateTime due, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(due.year, due.month, due.day);
  final diff = target.difference(today).inDays;
  if (diff < 0) return diff == -1 ? '1 day overdue' : '${-diff} days overdue';
  if (diff == 0) return 'Due today';
  if (diff == 1) return 'Due tomorrow';
  if (diff <= 7) return 'In $diff days';
  return 'Due ${DateFormat('d MMM').format(due)}';
}

Future<int?> _syncLedgerReminder(AppDatabase db, LedgerEntry entry) async {
  try {
    if (entry.linkedReminderId != null) {
      await db.reminderDao.deleteReminder(entry.linkedReminderId!);
    }
    if (entry.isSettled || entry.dueDate == null) return null;
    final fireDate = entry.dueDay!.subtract(
      Duration(days: entry.remindDaysBefore.clamp(0, 14)),
    );
    final fireAt = DateTime(fireDate.year, fireDate.month, fireDate.day, 10, 0);
    if (!fireAt.isAfter(DateTime.now())) return null;
    final rupees = (entry.remainingMinor / 100).round();
    final title = entry.direction == LedgerDirection.lent
        ? 'Follow up: ${entry.person} · ₹$rupees'
        : 'Pay ${entry.person} · ₹$rupees';
    final id = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: title,
        scheduledAt: fireAt,
        alarmEnabled: const Value(true),
        alertSyncPending: const Value(true),
        isActive: const Value(true),
      ),
    );
    final r = await db.reminderDao.getReminderById(id);
    if (r != null) await scheduleReminderOnDevice(db, r);
    return id;
  } catch (_) {
    return null;
  }
}

Future<void> _removeLedgerReminder(AppDatabase db, int? id) async {
  if (id == null) return;
  try {
    await db.reminderDao.deleteReminder(id);
  } catch (_) {}
}

const peopleLedgerPrefKey = 'money_people_ledger_v1';

class PeopleLedgerNotifier extends Notifier<List<LedgerEntry>> {
  @override
  List<LedgerEntry> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(peopleLedgerPrefKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(LedgerEntry.fromJson)
          .toList();
      _sort(parsed);
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  void _sort(List<LedgerEntry> list) {
    list.sort((a, b) {
      if (a.isSettled != b.isSettled) return a.isSettled ? 1 : -1;
      if (a.dueDay != null && b.dueDay != null) {
        return a.dueDay!.compareTo(b.dueDay!);
      }
      if (a.dueDay != null) return -1;
      if (b.dueDay != null) return 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  Future<void> _persist(List<LedgerEntry> next) async {
    final copy = [...next];
    _sort(copy);
    state = copy;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(
      peopleLedgerPrefKey,
      jsonEncode([for (final e in copy) e.toJson()]),
    );
  }

  Future<LedgerEntry> add({
    required String person,
    required LedgerDirection direction,
    required int amountMinor,
    String note = '',
    DateTime? dueDate,
    int remindDaysBefore = 1,
  }) async {
    final now = DateTime.now();
    var entry = LedgerEntry(
      id: newUuid(),
      person: person.trim(),
      direction: direction,
      amountMinor: amountMinor,
      note: note.trim(),
      dueDate: dueDate,
      remindDaysBefore: remindDaysBefore,
      createdAt: now,
      updatedAt: now,
    );
    if (entry.dueDate != null) {
      try {
        final db = ref.read(databaseProvider);
        final rid = await _syncLedgerReminder(db, entry);
        if (rid != null) entry = entry.copyWith(linkedReminderId: rid);
      } catch (_) {}
    }
    await _persist([entry, ...state]);
    return entry;
  }

  Future<void> update(LedgerEntry updated) async {
    var entry = updated.copyWith(updatedAt: DateTime.now());
    if (entry.dueDate != null || entry.linkedReminderId != null) {
      try {
        final db = ref.read(databaseProvider);
        final rid = await _syncLedgerReminder(db, entry);
        entry = rid == null
            ? entry.copyWith(clearReminderId: true)
            : entry.copyWith(linkedReminderId: rid);
      } catch (_) {}
    }
    final next = [
      for (final e in state)
        if (e.id == entry.id) entry else e,
    ];
    await _persist(next);
  }

  /// Records a partial or full settlement and returns the previous snapshot for Undo.
  Future<LedgerEntry?> settle(String id, {int? amountMinor}) async {
    final idx = state.indexWhere((e) => e.id == id);
    if (idx < 0) return null;
    final before = state[idx];
    final add = (amountMinor ?? before.remainingMinor).clamp(
      0,
      before.remainingMinor,
    );
    final after = before.copyWith(
      settledMinor: before.settledMinor + add,
      updatedAt: DateTime.now(),
    );
    await update(after);
    return before;
  }

  Future<LedgerEntry?> delete(String id) async {
    LedgerEntry? removed;
    final next = <LedgerEntry>[];
    for (final e in state) {
      if (e.id == id) {
        removed = e;
      } else {
        next.add(e);
      }
    }
    if (removed == null) return null;
    if (removed.linkedReminderId != null) {
      try {
        await _removeLedgerReminder(
          ref.read(databaseProvider),
          removed.linkedReminderId,
        );
      } catch (_) {}
    }
    await _persist(next);
    return removed;
  }

  Future<void> restore(LedgerEntry entry) async {
    var restored = entry;
    if (entry.dueDate != null || entry.linkedReminderId != null) {
      try {
        final rid = await _syncLedgerReminder(
          ref.read(databaseProvider),
          entry,
        );
        restored = rid == null
            ? entry.copyWith(clearReminderId: true)
            : entry.copyWith(linkedReminderId: rid);
      } catch (_) {}
    }
    final exists = state.any((e) => e.id == restored.id);
    if (exists) {
      await _persist([
        for (final e in state)
          if (e.id == restored.id) restored else e,
      ]);
    } else {
      await _persist([restored, ...state]);
    }
  }
}

final peopleLedgerProvider =
    NotifierProvider<PeopleLedgerNotifier, List<LedgerEntry>>(
      PeopleLedgerNotifier.new,
    );
