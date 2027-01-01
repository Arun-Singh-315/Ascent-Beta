import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import 'day_balance.dart';
import 'day_scheduler.dart';
import 'day_scheduler_provider.dart';
import 'meal_plan_engine.dart';
import 'planner_models.dart';

const _prefsKey = 'ascent_planner_prefs_v1';
const _mealDayPrefix = 'ascent_meal_day_v1:';
const _groceryPrefix = 'ascent_meal_grocery_v1:';

String plannerDateKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

DateTime normalizePlannerDay(DateTime raw) =>
    DateTime(raw.year, raw.month, raw.day);

/// Persisted planning preferences controlled by *Shape your day* (`⚙`).
class PlannerPrefsNotifier extends Notifier<PlannerPrefs> {
  @override
  PlannerPrefs build() => PlannerPrefs.decode(
    ref.watch(sharedPreferencesProvider).getString(_prefsKey),
  );

  Future<void> save(PlannerPrefs next) async {
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_prefsKey, next.encode());
  }
}

final plannerPrefsProvider =
    NotifierProvider<PlannerPrefsNotifier, PlannerPrefs>(
      PlannerPrefsNotifier.new,
    );

/// Persisted meal slots & grocery list for one calendar day (`yyyy-MM-dd`).
class MealPlanDayNotifier extends Notifier<List<MealSlotPlan>> {
  MealPlanDayNotifier(this.dateKey);
  final String dateKey;

  @override
  List<MealSlotPlan> build() {
    final prefs = ref.watch(plannerPrefsProvider);
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString('$_mealDayPrefix$dateKey');
    if (raw == null || raw.trim().isEmpty) return defaultMealSlotsFor(prefs);
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((m) => MealSlotPlan.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final byKind = {for (final m in list) m.kind: m};
      return [
        for (final kind in MealSlotKind.values)
          (byKind[kind] ??
                  MealSlotPlan(
                    kind: kind,
                    minuteOfDay: prefs.mealMinuteFor(kind),
                    durationMinutes: kind.defaultMinutes,
                  ))
              .copyWith(enabled: prefs.enabledMeals.contains(kind)),
      ];
    } catch (_) {
      return defaultMealSlotsFor(prefs);
    }
  }

  Future<void> _persist(List<MealSlotPlan> next) async {
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          '$_mealDayPrefix$dateKey',
          jsonEncode([for (final m in next) m.toJson()]),
        );
  }

  Future<void> updateSlot(MealSlotPlan updated) async {
    final next = [for (final m in state) m.kind == updated.kind ? updated : m];
    await _persist(next);
  }

  Future<void> clearSlot(MealSlotKind kind) async {
    final prefs = ref.read(plannerPrefsProvider);
    final next = [
      for (final m in state)
        m.kind == kind
            ? MealSlotPlan(
                kind: kind,
                minuteOfDay: prefs.mealMinuteFor(kind),
                durationMinutes: kind.defaultMinutes,
                enabled: prefs.enabledMeals.contains(kind),
              )
            : m,
    ];
    await _persist(next);
  }

  Future<bool> repeatFromDate(DateTime otherDay) async {
    final otherKey = plannerDateKey(otherDay);
    final raw = ref
        .read(sharedPreferencesProvider)
        .getString('$_mealDayPrefix$otherKey');
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((m) => MealSlotPlan.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      if (!list.any((m) => m.isPlanned)) return false;
      final cloned = cloneMealsForNewDay(list);
      final prefs = ref.read(plannerPrefsProvider);
      final byKind = {for (final m in cloned) m.kind: m};
      await _persist([
        for (final k in MealSlotKind.values)
          (byKind[k] ??
                  MealSlotPlan(
                    kind: k,
                    minuteOfDay: prefs.mealMinuteFor(k),
                    durationMinutes: k.defaultMinutes,
                  ))
              .copyWith(enabled: prefs.enabledMeals.contains(k)),
      ]);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final mealPlanDayProvider =
    NotifierProvider.family<MealPlanDayNotifier, List<MealSlotPlan>, String>(
      MealPlanDayNotifier.new,
    );

/// Auto-extracted + manually added grocery checklist for one day.
class GroceryChecklistNotifier extends Notifier<List<GroceryChecklistItem>> {
  GroceryChecklistNotifier(this.dateKey);
  final String dateKey;

  @override
  List<GroceryChecklistItem> build() {
    final sp = ref.watch(sharedPreferencesProvider);
    final raw = sp.getString('$_groceryPrefix$dateKey');
    final existing = <GroceryChecklistItem>[];
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        existing.addAll(
          (jsonDecode(raw) as List).whereType<Map>().map(
            (m) => GroceryChecklistItem.fromJson(Map<String, dynamic>.from(m)),
          ),
        );
      } catch (_) {}
    }
    final meals = ref.watch(mealPlanDayProvider(dateKey));
    return buildGroceryChecklist(meals: meals, existing: existing);
  }

  Future<void> _persist(List<GroceryChecklistItem> next) async {
    state = next;
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          '$_groceryPrefix$dateKey',
          jsonEncode([for (final i in next) i.toJson()]),
        );
  }

  Future<void> toggle(int index) async {
    if (index < 0 || index >= state.length) return;
    final next = [
      for (var i = 0; i < state.length; i++)
        i == index ? state[i].copyWith(checked: !state[i].checked) : state[i],
    ];
    await _persist(next);
  }

  Future<void> addManual(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (state.any((i) => i.name.toLowerCase() == clean.toLowerCase())) return;
    await _persist([...state, GroceryChecklistItem(name: clean)]);
  }

  Future<void> removeAt(int index) async {
    if (index < 0 || index >= state.length) return;
    final next = [...state]..removeAt(index);
    await _persist(next);
  }
}

final groceryChecklistProvider =
    NotifierProvider.family<
      GroceryChecklistNotifier,
      List<GroceryChecklistItem>,
      String
    >(GroceryChecklistNotifier.new);

/// One bar inside the interactive 7-day `WeekLoadStrip` sparkline.
@immutable
class WeekDayLoadBar {
  const WeekDayLoadBar({
    required this.day,
    required this.bookedMinutes,
    required this.targetMinutes,
    required this.loadState,
  });

  final DateTime day;
  final int bookedMinutes;
  final int targetMinutes;
  final DayLoadState loadState;

  double get fraction => targetMinutes <= 0
      ? 0.0
      : (bookedMinutes / targetMinutes).clamp(0.0, 1.0);
}

/// Computes live 7-day committed load bars for the week containing [anchorDay].
final weekLoadProvider = FutureProvider.autoDispose
    .family<List<WeekDayLoadBar>, DateTime>((ref, rawAnchor) async {
      final db = ref.watch(databaseProvider);
      final prefs = ref.watch(plannerPrefsProvider);
      final anchor = normalizePlannerDay(rawAnchor);
      // Monday-start week containing anchorDay.
      final startOfWeek = anchor.subtract(Duration(days: anchor.weekday - 1));
      final endOfWeek = startOfWeek.add(const Duration(days: 7));

      final tasks =
          await (db.select(db.taskTable)..where(
                (t) =>
                    t.isArchived.equals(false) &
                    t.actualCompletedDate.isNull() &
                    t.plannedDate.isNotNull(),
              ))
              .get();

      final target = prefs.dayStyle.targetBookedMinutes;
      final out = <WeekDayLoadBar>[];
      for (var i = 0; i < 7; i++) {
        final d = startOfWeek.add(Duration(days: i));
        final next = d.add(const Duration(days: 1));
        var mins = 0;
        for (final t in tasks) {
          final pd = t.plannedDate;
          if (pd == null || pd.isBefore(d) || !pd.isBefore(next)) continue;
          mins += (t.estimatedMinutes ?? 0) > 0 ? t.estimatedMinutes! : 30;
        }
        final dateKey = plannerDateKey(d);
        final mealRaw = ref
            .read(sharedPreferencesProvider)
            .getString('$_mealDayPrefix$dateKey');
        if (mealRaw != null && mealRaw.isNotEmpty) {
          try {
            final ml = (jsonDecode(mealRaw) as List)
                .whereType<Map>()
                .map((m) => MealSlotPlan.fromJson(Map<String, dynamic>.from(m)))
                .where((m) => m.isPlanned && m.enabled);
            for (final m in ml) {
              mins += m.effectiveDuration;
            }
          } catch (_) {}
        }
        final DayLoadState state;
        if (mins > target + 45) {
          state = DayLoadState.overloaded;
        } else if (mins > (target * 0.85).round()) {
          state = DayLoadState.busy;
        } else if (mins >= (target * 0.30).round()) {
          state = DayLoadState.balanced;
        } else {
          state = DayLoadState.light;
        }
        // Only query bounds sanity check.
        assert(d.isBefore(endOfWeek));
        out.add(
          WeekDayLoadBar(
            day: d,
            bookedMinutes: mins,
            targetMinutes: target,
            loadState: state,
          ),
        );
      }
      return out;
    });

/// Open unfinished tasks from before [day] offered in the Carry-Over strip.
final carryOverTasksProvider = FutureProvider.autoDispose
    .family<List<Task>, DateTime>((ref, rawDay) async {
      final db = ref.watch(databaseProvider);
      final day = normalizePlannerDay(rawDay);
      final startWindow = day.subtract(const Duration(days: 7));
      final rows =
          await (db.select(db.taskTable)..where(
                (t) =>
                    t.isArchived.equals(false) &
                    t.actualCompletedDate.isNull() &
                    t.parentTaskId.isNull() &
                    t.plannedDate.isNotNull() &
                    t.plannedDate.isSmallerThanValue(day) &
                    t.plannedDate.isBiggerOrEqualValue(startWindow),
              ))
              .get();
      rows.sort((a, b) => b.plannedDate!.compareTo(a.plannedDate!));
      return rows.take(8).toList();
    });

/// Unified read model powering the Harbor Navy Hero, graphs, timeline, and
/// Buddy inline preview card.
@immutable
class DayPlannerSnapshot {
  const DayPlannerSnapshot({
    required this.day,
    required this.prefs,
    required this.schedule,
    required this.meals,
    required this.balance,
    required this.waterMl,
    required this.waterGoalMl,
    required this.carryOver,
  });

  final DateTime day;
  final PlannerPrefs prefs;
  final DayScheduleAnalysis schedule;
  final List<MealSlotPlan> meals;
  final DayBalanceSummary balance;
  final int waterMl;
  final int waterGoalMl;
  final List<Task> carryOver;
}

final dayPlannerSnapshotProvider = FutureProvider.autoDispose
    .family<DayPlannerSnapshot, DateTime>((ref, rawDay) async {
      final day = normalizePlannerDay(rawDay);
      final prefs = ref.watch(plannerPrefsProvider);
      final schedule = await ref.watch(dayScheduleProvider(day).future);
      final meals = ref.watch(mealPlanDayProvider(plannerDateKey(day)));
      final carryOver = await ref.watch(carryOverTasksProvider(day).future);
      final waterMl = ref.watch(todayWaterMlStreamProvider).value ?? 0;
      final waterGoal =
          ref.watch(dailyWaterGoalStreamProvider).value ?? prefs.waterGoalMl;

      final balance = DayBalanceSummary.compute(
        day: day,
        blocks: schedule.busyBlocks,
        meals: meals,
        prefs: prefs,
      );

      return DayPlannerSnapshot(
        day: day,
        prefs: prefs,
        schedule: schedule,
        meals: meals,
        balance: balance,
        waterMl: waterMl,
        waterGoalMl: waterGoal > 0 ? waterGoal : prefs.waterGoalMl,
        carryOver: carryOver,
      );
    });
