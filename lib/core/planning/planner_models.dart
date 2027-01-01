import 'dart:convert';

import 'package:flutter/foundation.dart';

/// How ambitious the day should feel. Adjusts the target load ceiling on the
/// Hero Horizon Bar so warnings match the user's real-life intent.
enum DayStyle {
  focus('Focus day', 'Deep blocks protected', 420),
  balanced('Balanced', 'Steady mix of work and rest', 360),
  light('Light & gentle', 'Room to breathe and recover', 240),
  weekend('Weekend', 'Relaxed pace, life first', 240),
  errands('Errand run', 'Grouped tasks and movement', 300);

  const DayStyle(this.label, this.subtitle, this.targetBookedMinutes);

  final String label;
  final String subtitle;

  /// Target ceiling in minutes used by the load/balance meters.
  final int targetBookedMinutes;

  static DayStyle fromName(String? raw) => DayStyle.values.firstWhere(
    (s) => s.name == raw,
    orElse: () => DayStyle.balanced,
  );
}

/// Baseline circadian energy rhythm picked in *Shape your day*.
enum EnergyPeak {
  morning('Morning', 'Sharpest before noon'),
  steady('Steady', 'Even energy across the day'),
  evening('Evening', 'Slow start, strong late afternoon');

  const EnergyPeak(this.label, this.subtitle);

  final String label;
  final String subtitle;

  static EnergyPeak fromName(String? raw) => EnergyPeak.values.firstWhere(
    (e) => e.name == raw,
    orElse: () => EnergyPeak.morning,
  );
}

/// Everyday meal slots anchored inside the planner and synced with Ascent Nourish.
enum MealSlotKind {
  breakfast('Breakfast', 8 * 60, 30),
  lunch('Lunch', 13 * 60, 40),
  snack('Snack', 16 * 60 + 30, 15),
  dinner('Dinner', 20 * 60, 40);

  const MealSlotKind(this.label, this.defaultMinuteOfDay, this.defaultMinutes);

  final String label;
  final int defaultMinuteOfDay;
  final int defaultMinutes;

  static MealSlotKind fromName(String? raw) => MealSlotKind.values.firstWhere(
    (m) => m.name == raw,
    orElse: () => MealSlotKind.lunch,
  );
}

/// One planned meal slot for a specific day.
@immutable
class MealSlotPlan {
  const MealSlotPlan({
    required this.kind,
    this.title = '',
    this.category = 'meal',
    this.minuteOfDay,
    this.durationMinutes,
    this.note = '',
    this.ingredients = '',
    this.fluidMl,
    this.isDone = false,
    this.nourishLogId,
    this.enabled = true,
  });

  final MealSlotKind kind;
  final String title;

  /// Matches `NourishCategory.name` (`fruit`, `juice`, `nuts`, `greens`, `meal`, `drink`).
  final String category;
  final int? minuteOfDay;
  final int? durationMinutes;
  final String note;

  /// Comma-separated ingredients used to auto-build the grocery checklist.
  final String ingredients;
  final int? fluidMl;
  final bool isDone;
  final int? nourishLogId;
  final bool enabled;

  int get effectiveMinute => minuteOfDay ?? kind.defaultMinuteOfDay;
  int get effectiveDuration => durationMinutes ?? kind.defaultMinutes;
  bool get isPlanned => title.trim().isNotEmpty;

  MealSlotPlan copyWith({
    String? title,
    String? category,
    int? minuteOfDay,
    int? durationMinutes,
    String? note,
    String? ingredients,
    int? fluidMl,
    bool clearFluidMl = false,
    bool? isDone,
    int? nourishLogId,
    bool clearNourishLogId = false,
    bool? enabled,
  }) => MealSlotPlan(
    kind: kind,
    title: title ?? this.title,
    category: category ?? this.category,
    minuteOfDay: minuteOfDay ?? this.minuteOfDay,
    durationMinutes: durationMinutes ?? this.durationMinutes,
    note: note ?? this.note,
    ingredients: ingredients ?? this.ingredients,
    fluidMl: clearFluidMl ? null : (fluidMl ?? this.fluidMl),
    isDone: isDone ?? this.isDone,
    nourishLogId: clearNourishLogId
        ? null
        : (nourishLogId ?? this.nourishLogId),
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'title': title,
    'category': category,
    if (minuteOfDay != null) 'min': minuteOfDay,
    if (durationMinutes != null) 'dur': durationMinutes,
    if (note.isNotEmpty) 'note': note,
    if (ingredients.isNotEmpty) 'ing': ingredients,
    if (fluidMl != null) 'ml': fluidMl,
    if (isDone) 'done': true,
    if (nourishLogId != null) 'logId': nourishLogId,
    if (!enabled) 'on': false,
  };

  static MealSlotPlan fromJson(Map<String, dynamic> j) => MealSlotPlan(
    kind: MealSlotKind.fromName(j['kind'] as String?),
    title: (j['title'] as String?) ?? '',
    category: (j['category'] as String?) ?? 'meal',
    minuteOfDay: (j['min'] as num?)?.toInt(),
    durationMinutes: (j['dur'] as num?)?.toInt(),
    note: (j['note'] as String?) ?? '',
    ingredients: (j['ing'] as String?) ?? '',
    fluidMl: (j['ml'] as num?)?.toInt(),
    isDone: (j['done'] as bool?) ?? false,
    nourishLogId: (j['logId'] as num?)?.toInt(),
    enabled: (j['on'] as bool?) ?? true,
  );
}

/// A checkable grocery item auto-extracted from planned meals or added manually.
@immutable
class GroceryChecklistItem {
  const GroceryChecklistItem({
    required this.name,
    this.checked = false,
    this.fromMeal,
  });

  final String name;
  final bool checked;
  final String? fromMeal;

  GroceryChecklistItem copyWith({String? name, bool? checked}) =>
      GroceryChecklistItem(
        name: name ?? this.name,
        checked: checked ?? this.checked,
        fromMeal: fromMeal,
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    if (checked) 'done': true,
    if (fromMeal != null) 'meal': fromMeal,
  };

  static GroceryChecklistItem fromJson(Map<String, dynamic> j) =>
      GroceryChecklistItem(
        name: (j['name'] as String?) ?? '',
        checked: (j['done'] as bool?) ?? false,
        fromMeal: j['meal'] as String?,
      );
}

/// User-customizable planning preferences controlled by *Shape your day* (`⚙`).
@immutable
class PlannerPrefs {
  const PlannerPrefs({
    this.dayStyle = DayStyle.balanced,
    this.energyPeak = EnergyPeak.morning,
    this.wakeMinute = 7 * 60,
    this.sleepMinute = 22 * 60 + 30,
    this.bufferMinutes = 10,
    this.reminderLeadMinutes = 10,
    this.enabledMeals = const {
      MealSlotKind.breakfast,
      MealSlotKind.lunch,
      MealSlotKind.snack,
      MealSlotKind.dinner,
    },
    this.mealTimes = const {
      MealSlotKind.breakfast: 8 * 60,
      MealSlotKind.lunch: 13 * 60,
      MealSlotKind.snack: 16 * 60 + 30,
      MealSlotKind.dinner: 20 * 60,
    },
    this.waterGoalMl = 2500,
  });

  final DayStyle dayStyle;
  final EnergyPeak energyPeak;
  final int wakeMinute;
  final int sleepMinute;
  final int bufferMinutes;

  /// `null` means reminders off by default; `0` means at start time.
  final int? reminderLeadMinutes;
  final Set<MealSlotKind> enabledMeals;
  final Map<MealSlotKind, int> mealTimes;
  final int waterGoalMl;

  int get windowMinutes {
    final diff = sleepMinute - wakeMinute;
    return diff < 240 ? 240 : diff;
  }

  int mealMinuteFor(MealSlotKind kind) =>
      mealTimes[kind] ?? kind.defaultMinuteOfDay;

  PlannerPrefs copyWith({
    DayStyle? dayStyle,
    EnergyPeak? energyPeak,
    int? wakeMinute,
    int? sleepMinute,
    int? bufferMinutes,
    int? reminderLeadMinutes,
    bool clearReminderLead = false,
    Set<MealSlotKind>? enabledMeals,
    Map<MealSlotKind, int>? mealTimes,
    int? waterGoalMl,
  }) => PlannerPrefs(
    dayStyle: dayStyle ?? this.dayStyle,
    energyPeak: energyPeak ?? this.energyPeak,
    wakeMinute: wakeMinute ?? this.wakeMinute,
    sleepMinute: sleepMinute ?? this.sleepMinute,
    bufferMinutes: bufferMinutes ?? this.bufferMinutes,
    reminderLeadMinutes: clearReminderLead
        ? null
        : (reminderLeadMinutes ?? this.reminderLeadMinutes),
    enabledMeals: enabledMeals ?? this.enabledMeals,
    mealTimes: mealTimes ?? this.mealTimes,
    waterGoalMl: waterGoalMl ?? this.waterGoalMl,
  );

  String encode() => jsonEncode({
    'style': dayStyle.name,
    'peak': energyPeak.name,
    'wake': wakeMinute,
    'sleep': sleepMinute,
    'buf': bufferMinutes,
    'rem': reminderLeadMinutes,
    'meals': [for (final m in enabledMeals) m.name],
    'mtimes': {for (final e in mealTimes.entries) e.key.name: e.value},
    'water': waterGoalMl,
  });

  static PlannerPrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const PlannerPrefs();
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final mealsRaw = m['meals'] as List?;
      final enabled = mealsRaw == null
          ? const {
              MealSlotKind.breakfast,
              MealSlotKind.lunch,
              MealSlotKind.snack,
              MealSlotKind.dinner,
            }
          : {for (final v in mealsRaw) MealSlotKind.fromName('$v')};
      final timesRaw = m['mtimes'] as Map?;
      final times = <MealSlotKind, int>{
        for (final k in MealSlotKind.values) k: k.defaultMinuteOfDay,
      };
      if (timesRaw != null) {
        for (final e in timesRaw.entries) {
          final v = (e.value as num?)?.toInt();
          if (v != null && v >= 0 && v < 24 * 60) {
            times[MealSlotKind.fromName('${e.key}')] = v;
          }
        }
      }
      final wake = ((m['wake'] as num?)?.toInt() ?? 7 * 60).clamp(
        4 * 60,
        12 * 60,
      );
      final sleep = ((m['sleep'] as num?)?.toInt() ?? 22 * 60 + 30).clamp(
        wake + 240,
        24 * 60 - 1,
      );
      return PlannerPrefs(
        dayStyle: DayStyle.fromName(m['style'] as String?),
        energyPeak: EnergyPeak.fromName(m['peak'] as String?),
        wakeMinute: wake,
        sleepMinute: sleep,
        bufferMinutes: ((m['buf'] as num?)?.toInt() ?? 10).clamp(0, 30),
        reminderLeadMinutes: m['rem'] == null
            ? null
            : ((m['rem'] as num).toInt()).clamp(0, 120),
        enabledMeals: enabled,
        mealTimes: times,
        waterGoalMl: ((m['water'] as num?)?.toInt() ?? 2500).clamp(1000, 6000),
      );
    } catch (_) {
      return const PlannerPrefs();
    }
  }
}

/// Formats minutes-from-midnight as compact human clock (e.g. `8:30 am`).
String formatMinuteOfDay(int minuteOfDay) {
  final clamped = minuteOfDay.clamp(0, 24 * 60 - 1);
  final h24 = clamped ~/ 60;
  final m = clamped % 60;
  final suffix = h24 >= 12 ? 'pm' : 'am';
  final h12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
  return m == 0
      ? '$h12 $suffix'
      : '$h12:${m.toString().padLeft(2, '0')} $suffix';
}

/// Formats minutes as concise duration (e.g. `45m`, `2h`, `2h 15m`).
String formatDurationCompact(int minutes) {
  if (minutes <= 0) return '0m';
  if (minutes < 60) return '${minutes}m';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
