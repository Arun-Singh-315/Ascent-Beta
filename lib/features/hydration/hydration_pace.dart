/// How far behind a steady pace someone is, in ml, or null when on track.
///
/// Waking hours run 8:00–22:00; by each hour the goal is expected in equal
/// parts. Less than 250 ml behind counts as on track, so the nudge only shows
/// when it is worth a glass. Replaces the Home "Hydration check" pop-up: the
/// Water tile shows this quietly instead (docs/PRODUCT.md §1.8).
int? hydrationBehindMl({
  required DateTime now,
  required int drankMl,
  required int goalMl,
}) {
  if (goalMl <= 0 || now.hour < 9 || now.hour >= 22) return null;
  final minutesAwake = (now.hour - 8) * 60 + now.minute;
  final expected = goalMl * minutesAwake / (14 * 60);
  final behind = expected - drankMl;
  if (behind < 250) return null;
  return (behind / 50).round() * 50;
}

/// What a steady pace would have you at by [now]: nothing before 8:00, the
/// whole goal by 22:00, evenly in between.
int steadyPaceMl(DateTime now, int goalMl) {
  final minutes = (now.hour - 8) * 60 + now.minute;
  if (goalMl <= 0 || minutes <= 0) return 0;
  if (minutes >= 14 * 60) return goalMl;
  return (goalMl * minutes / (14 * 60)).round();
}

/// One line on how today is going: "Goal reached", "On track",
/// "250 ml behind" or "Ahead by 300 ml".
String waterStatus(DateTime now, int drankMl, int goalMl) {
  if (goalMl > 0 && drankMl >= goalMl) return 'Goal reached';
  final gap = drankMl - steadyPaceMl(now, goalMl);
  final rounded = (gap.abs() / 50).round() * 50;
  if (rounded < 250) return 'On track';
  return gap > 0 ? 'Ahead by $rounded ml' : '$rounded ml behind';
}

/// Water as read: "1.3 L" from 1300, "750 ml" under a litre, "–" for nothing.
String waterAmount(int ml) => ml <= 0
    ? '–'
    : ml >= 1000
    ? '${(ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 1)} L'
    : '$ml ml';

/// The day's drinks as running totals: (hour of the day as a fraction,
/// total so far), in time order.
List<(double, int)> waterSteps(Iterable<(DateTime, int)> drinks) {
  final sorted = [...drinks]..sort((a, b) => a.$1.compareTo(b.$1));
  var sum = 0;
  return [for (final (at, ml) in sorted) (at.hour + at.minute / 60, sum += ml)];
}

/// Steady expected completion fraction (0..1) across waking hours 8:00–22:00.
double expectedWaterFraction(DateTime now) {
  final minutes = (now.hour - 8) * 60 + now.minute;
  if (minutes <= 0) return 0.0;
  if (minutes >= 14 * 60) return 1.0;
  return minutes / (14 * 60);
}

/// Remaining milliliters to reach [goalMl] today (never negative).
int waterRemainingMl(int drankMl, int goalMl) =>
    goalMl <= 0 ? 0 : (goalMl - drankMl).clamp(0, goalMl);

/// Steady ml/hour needed from [now] until 22:00 to reach [goalMl], rounded to
/// the nearest 50 ml. Returns null once the goal is met or after 21:30.
int? waterMlPerHourNeeded({
  required DateTime now,
  required int drankMl,
  required int goalMl,
}) {
  final remaining = waterRemainingMl(drankMl, goalMl);
  if (remaining <= 0) return null;
  final endMinutes = 22 * 60;
  final nowMinutes = now.hour * 60 + now.minute;
  final leftMinutes = endMinutes - nowMinutes;
  if (leftMinutes < 30) return null;
  final perHour = remaining / (leftMinutes / 60.0);
  return ((perHour / 50).round() * 50).clamp(50, 2000);
}
