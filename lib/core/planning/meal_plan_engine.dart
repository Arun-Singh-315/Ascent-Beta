import 'planner_models.dart';

/// Builds the default 4-slot meal structure respecting user's enabled anchors
/// and preferred default clock times from [PlannerPrefs].
List<MealSlotPlan> defaultMealSlotsFor(PlannerPrefs prefs) => [
  for (final kind in MealSlotKind.values)
    MealSlotPlan(
      kind: kind,
      minuteOfDay: prefs.mealMinuteFor(kind),
      durationMinutes: kind.defaultMinutes,
      enabled: prefs.enabledMeals.contains(kind),
    ),
];

/// Deduplicated, clean grocery checklist extracted from planned meals'
/// comma/semicolon/`and`-separated ingredients. Preserves existing checked
/// items when rebuilding.
List<GroceryChecklistItem> buildGroceryChecklist({
  required List<MealSlotPlan> meals,
  List<GroceryChecklistItem> existing = const [],
}) {
  final checkedByKey = <String, bool>{
    for (final item in existing) item.name.trim().toLowerCase(): item.checked,
  };
  final seen = <String>{};
  final out = <GroceryChecklistItem>[];

  // Keep manual items (no linked meal).
  for (final item in existing) {
    final key = item.name.trim().toLowerCase();
    if (key.isEmpty || seen.contains(key)) continue;
    if (item.fromMeal == null) {
      seen.add(key);
      out.add(item);
    }
  }

  for (final meal in meals) {
    if (!meal.enabled || meal.ingredients.trim().isEmpty) continue;
    final parts = meal.ingredients
        .split(RegExp(r'[,;\n]+|\s+and\s+', caseSensitive: false))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    for (final raw in parts) {
      final key = raw.toLowerCase();
      if (seen.contains(key)) continue;
      seen.add(key);
      final label = raw[0].toUpperCase() + raw.substring(1);
      out.add(
        GroceryChecklistItem(
          name: label,
          checked: checkedByKey[key] ?? false,
          fromMeal: meal.kind.label,
        ),
      );
    }
  }
  return out;
}

/// Guesses the matching `NourishCategory.name` for a planned meal title.
/// Strictly wellness-only (meals, fruits, juices, nuts, greens, drinks).
String guessNourishCategory(String title) {
  final lower = title.toLowerCase();
  if (RegExp(
    r'juice|smoothie|shake|coconut water|nimbu|lemonade',
  ).hasMatch(lower)) {
    return 'juice';
  }
  if (RegExp(
    r'tea|chai|coffee|matcha|infusion|kadha|warm water|herbal|milk',
  ).hasMatch(lower)) {
    return 'drink';
  }
  if (RegExp(
    r'fruit|apple|banana|mango|papaya|berry|berries|orange|melon|grapes|pomegranate',
  ).hasMatch(lower)) {
    return 'fruit';
  }
  if (RegExp(
    r'almond|walnut|nut|seed|chia|flax|cashew|pistachio|peanut|trail',
  ).hasMatch(lower)) {
    return 'nuts';
  }
  if (RegExp(r'salad|spinach|green|sprout|cucumber|veg bowl').hasMatch(lower)) {
    return 'greens';
  }
  return 'meal';
}

/// Clones another day's planned meal slots onto today, resetting done/logId.
List<MealSlotPlan> cloneMealsForNewDay(List<MealSlotPlan> source) => [
  for (final m in source) m.copyWith(isDone: false, clearNourishLogId: true),
];
