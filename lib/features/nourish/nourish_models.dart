import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../core/database/app_database.dart';
import '../../shared/icons/app_icons.dart';

/// Clean wellness categories for Ascent Nourish (strictly non-medical;
/// prescriptions, supplements & clinical items stay inside Ascent Care).
enum NourishCategory {
  fruit('Fruit', AppIcons.eco),
  juice('Juice', AppIcons.waterDrop),
  nuts('Nuts & Seeds', AppIcons.grain),
  greens('Salad & Greens', AppIcons.spa),
  meal('Home Meal', AppIcons.restaurant),
  drink('Herbal / Warm Drink', AppIcons.coffee);

  const NourishCategory(this.label, this.icon);
  final String label;
  final IconData icon;

  static NourishCategory from(String raw) => NourishCategory.values.firstWhere(
    (c) => c.name == raw,
    orElse: () => NourishCategory.fruit,
  );

  /// Calm Ascent token tint per category (zero hardcoded hex colors).
  Color tint(AscentTokens t) => switch (this) {
    NourishCategory.fruit => t.success,
    NourishCategory.juice => t.water,
    NourishCategory.nuts => t.warning,
    NourishCategory.greens => t.think,
    NourishCategory.meal => t.action,
    NourishCategory.drink => t.water,
  };

  /// Default fluid contribution in mL when the user logs a drink/juice.
  int? get defaultFluidMl => switch (this) {
    NourishCategory.juice => 250,
    NourishCategory.drink => 200,
    _ => null,
  };
}

/// One-tap instant log preset for the Today tab.
class NourishPreset {
  const NourishPreset({
    required this.title,
    required this.category,
    this.servingNote = '',
    this.fluidMl,
    this.timeSlot = '11:00',
  });
  final String title;
  final NourishCategory category;
  final String servingNote;
  final int? fluidMl;
  final String timeSlot;
}

const nourishQuickLogs = <NourishPreset>[
  NourishPreset(
    title: 'Seasonal fruit',
    category: NourishCategory.fruit,
    servingNote: '1 bowl',
  ),
  NourishPreset(
    title: 'Fresh juice',
    category: NourishCategory.juice,
    servingNote: 'No added sugar',
    fluidMl: 250,
  ),
  NourishPreset(
    title: 'Coconut water',
    category: NourishCategory.drink,
    servingNote: '1 glass fresh',
    fluidMl: 250,
  ),
  NourishPreset(
    title: 'Soaked nuts',
    category: NourishCategory.nuts,
    servingNote: 'Almonds & walnuts',
  ),
  NourishPreset(
    title: 'Green salad',
    category: NourishCategory.greens,
    servingNote: 'Before lunch',
  ),
  NourishPreset(
    title: 'Warm water',
    category: NourishCategory.drink,
    servingNote: 'With lemon',
    fluidMl: 250,
  ),
  NourishPreset(
    title: 'Herbal tea',
    category: NourishCategory.drink,
    servingNote: 'Unsweetened',
    fluidMl: 200,
  ),
  NourishPreset(
    title: 'Home meal',
    category: NourishCategory.meal,
    servingNote: 'Balanced plate',
  ),
];

const nourishTemplates = <NourishPreset>[
  NourishPreset(
    title: 'Warm water + lemon',
    category: NourishCategory.drink,
    servingNote: 'Empty stomach',
    fluidMl: 250,
    timeSlot: '07:00',
  ),
  NourishPreset(
    title: 'Soaked almonds & walnuts',
    category: NourishCategory.nuts,
    servingNote: '5–6 almonds, 2 walnuts',
    timeSlot: '07:30',
  ),
  NourishPreset(
    title: 'Seasonal fruit bowl',
    category: NourishCategory.fruit,
    servingNote: 'Apple, papaya or pomegranate',
    timeSlot: '11:00',
  ),
  NourishPreset(
    title: 'Green salad with lunch',
    category: NourishCategory.greens,
    servingNote: 'Cucumber, carrot & greens',
    timeSlot: '13:30',
  ),
  NourishPreset(
    title: 'Coconut water or chaas',
    category: NourishCategory.drink,
    servingNote: 'Afternoon cool-down',
    fluidMl: 250,
    timeSlot: '15:00',
  ),
  NourishPreset(
    title: 'Fresh juice (ABC / Orange)',
    category: NourishCategory.juice,
    servingNote: 'Fresh, no sugar',
    fluidMl: 250,
    timeSlot: '16:30',
  ),
  NourishPreset(
    title: 'Early light dinner',
    category: NourishCategory.meal,
    servingNote: 'Home-cooked, 2h before sleep',
    timeSlot: '20:00',
  ),
];

bool isHabitScheduledOn(NourishHabit habit, int weekday) {
  final parts = habit.daysOfWeek
      .split(',')
      .map((s) => int.tryParse(s.trim()))
      .whereType<int>()
      .toSet();
  return parts.isEmpty || parts.contains(weekday);
}

String formatNourishSlot(String slot) {
  final parts = slot.split(':');
  final h = int.tryParse(parts.first) ?? 0;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return DateFormat('h:mm a').format(DateTime(2000, 1, 1, h, m)).toLowerCase();
}

String nourishDaysLabel(String daysOfWeek) {
  final set = daysOfWeek
      .split(',')
      .map((s) => int.tryParse(s.trim()))
      .whereType<int>()
      .toSet();
  if (set.isEmpty || set.length == 7) return 'Daily';
  if (set.length == 5 && set.containsAll(const {1, 2, 3, 4, 5})) {
    return 'Weekdays';
  }
  if (set.length == 2 && set.containsAll(const {6, 7})) return 'Weekends';
  const names = {
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };
  final sorted = set.toList()..sort();
  return sorted
      .map((d) => names[d] ?? '')
      .where((s) => s.isNotEmpty)
      .join(' · ');
}

DateTime habitTimeToday(String slot, DateTime now) {
  final parts = slot.split(':');
  final h = int.tryParse(parts.first) ?? 11;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return DateTime(now.year, now.month, now.day, h, m);
}

String nourishGreeting(
  DateTime now, {
  String? firstName,
  required bool allDone,
  required int doneCount,
}) {
  final who = (firstName == null || firstName.isEmpty) ? '' : ', $firstName';
  if (allDone) return 'Well nourished today$who';
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Good morning$who';
  if (h >= 12 && h < 17) return 'Afternoon fuel$who';
  if (h >= 17 && h < 21) return 'Evening nourishment$who';
  return 'Night wind-down$who';
}
