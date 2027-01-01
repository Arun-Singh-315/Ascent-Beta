import 'package:flutter/foundation.dart';

/// Visual mood for calendar-based Home decoration.
enum OccasionTheme {
  newYear,
  birthday,
  diwali,
  holi,
  christmas,
  patriotic,
  festive,
  freshMonth,
}

/// One calendar-based occasion detected locally on the phone (zero network,
/// zero private references).
@immutable
class SpecialOccasion {
  const SpecialOccasion({
    required this.id,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.actionRoute,
    required this.theme,
  });

  /// Stable ID used for persisting dismissal per day.
  final String id;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String actionLabel;
  final String actionRoute;
  final OccasionTheme theme;
}

/// Accurate dates for major variable lunar/solar festivals (2025–2030).
const Map<
  String,
  ({String title, String subtitle, String eyebrow, OccasionTheme theme})
>
_variableFestivals = {
  // 2025
  '2025-03-14': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2025-03-31': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2025-08-09': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2025-08-16': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2025-08-27': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2025-10-02': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2025-10-20': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
  // 2026
  '2026-03-04': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2026-03-20': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2026-08-28': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2026-09-04': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2026-09-14': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2026-10-20': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2026-11-08': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
  // 2027
  '2027-03-10': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2027-03-22': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2027-08-17': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2027-08-25': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2027-09-04': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2027-10-09': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2027-10-29': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
  // 2028
  '2028-02-27': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2028-03-11': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2028-08-05': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2028-08-13': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2028-08-23': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2028-09-27': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2028-10-17': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
  // 2029
  '2029-02-14': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2029-03-01': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2029-08-23': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2029-09-01': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2029-09-11': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2029-10-17': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2029-11-05': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
  // 2030
  '2030-02-05': (
    title: 'Eid Mubarak',
    subtitle: 'Peace, warmth and gratitude today.',
    eyebrow: 'EID AL-FITR',
    theme: OccasionTheme.festive,
  ),
  '2030-03-20': (
    title: 'Happy Holi',
    subtitle: 'Wishing you a bright, joyful day.',
    eyebrow: 'FESTIVAL OF COLOURS',
    theme: OccasionTheme.holi,
  ),
  '2030-08-13': (
    title: 'Happy Raksha Bandhan',
    subtitle: 'Celebrating bonds that matter.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2030-08-21': (
    title: 'Happy Janmashtami',
    subtitle: 'Wishing you calm and joy today.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2030-09-01': (
    title: 'Happy Ganesh Chaturthi',
    subtitle: 'New beginnings and steady steps.',
    eyebrow: 'FESTIVAL',
    theme: OccasionTheme.festive,
  ),
  '2030-10-06': (
    title: 'Happy Dussehra',
    subtitle: 'May clarity win over clutter today.',
    eyebrow: 'VIJAYADASHAMI',
    theme: OccasionTheme.diwali,
  ),
  '2030-10-26': (
    title: 'Happy Diwali',
    subtitle: 'Light, warmth and a bright year ahead.',
    eyebrow: 'FESTIVAL OF LIGHTS',
    theme: OccasionTheme.diwali,
  ),
};

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Resolves the top special occasion for [date], optionally personalized with
/// the user's [firstName] and [dateOfBirth].
SpecialOccasion? specialOccasionFor(
  DateTime date, {
  DateTime? dateOfBirth,
  String? firstName,
}) {
  final name = (firstName ?? '').trim();
  final cleanName = name.isEmpty
      ? ''
      : '${name[0].toUpperCase()}${name.substring(1)}';
  final key = _ymd(date);

  // 1. User's own birthday always wins.
  if (dateOfBirth != null &&
      dateOfBirth.month == date.month &&
      dateOfBirth.day == date.day) {
    return SpecialOccasion(
      id: 'birthday:$key',
      eyebrow: 'YOUR BIRTHDAY',
      title: cleanName.isEmpty
          ? 'Happy Birthday'
          : 'Happy Birthday, $cleanName',
      subtitle: 'Hope today brings warmth, ease and good moments.',
      actionLabel: 'Save a wish',
      actionRoute: '/thought-wall',
      theme: OccasionTheme.birthday,
    );
  }

  // 2. Fixed major calendar occasions.
  if (date.month == 1 && date.day == 1) {
    return SpecialOccasion(
      id: 'new_year:$key',
      eyebrow: 'NEW YEAR · ${date.year}',
      title: cleanName.isEmpty
          ? 'Happy New Year ${date.year}'
          : 'Happy New Year, $cleanName',
      subtitle: 'A fresh chapter starts today. Set one gentle intention.',
      actionLabel: 'Set intention',
      actionRoute: '/morning-checkin',
      theme: OccasionTheme.newYear,
    );
  }
  if (date.month == 12 && date.day == 31) {
    return SpecialOccasion(
      id: 'new_years_eve:$key',
      eyebrow: 'NEW YEAR’S EVE',
      title: 'Closing ${date.year} gently',
      subtitle: 'Take a calm moment to notice one win from this year.',
      actionLabel: 'Reflect',
      actionRoute: '/thought-wall',
      theme: OccasionTheme.newYear,
    );
  }
  if (date.month == 1 && (date.day == 14 || date.day == 15)) {
    return SpecialOccasion(
      id: 'sankranti:$key',
      eyebrow: 'HARVEST SEASON',
      title: 'Happy Sankranti & Pongal',
      subtitle: 'Brighter days and steady warmth ahead.',
      actionLabel: 'Plan today',
      actionRoute: '/things',
      theme: OccasionTheme.festive,
    );
  }
  if (date.month == 1 && date.day == 26) {
    return SpecialOccasion(
      id: 'republic_day:$key',
      eyebrow: 'REPUBLIC DAY · 26 JAN',
      title: 'Happy Republic Day',
      subtitle: 'Take pride in quiet progress and good work.',
      actionLabel: 'Open calendar',
      actionRoute: '/calendar',
      theme: OccasionTheme.patriotic,
    );
  }
  if (date.month == 8 && date.day == 15) {
    return SpecialOccasion(
      id: 'independence_day:$key',
      eyebrow: 'INDEPENDENCE DAY · 15 AUG',
      title: 'Happy Independence Day',
      subtitle: 'Wishing you a calm, proud and bright day.',
      actionLabel: 'Open calendar',
      actionRoute: '/calendar',
      theme: OccasionTheme.patriotic,
    );
  }
  if (date.month == 12 && date.day == 25) {
    return SpecialOccasion(
      id: 'christmas:$key',
      eyebrow: 'CHRISTMAS DAY',
      title: cleanName.isEmpty
          ? 'Merry Christmas'
          : 'Merry Christmas, $cleanName',
      subtitle: 'Rest well and enjoy the moments that matter.',
      actionLabel: 'Pause & enjoy',
      actionRoute: '/thought-wall',
      theme: OccasionTheme.christmas,
    );
  }
  if (date.month == 12 && date.day == 24) {
    return SpecialOccasion(
      id: 'christmas_eve:$key',
      eyebrow: 'CHRISTMAS EVE',
      title: 'Warm wishes tonight',
      subtitle: 'Keep things light and wrap up early.',
      actionLabel: 'Review day',
      actionRoute: '/things',
      theme: OccasionTheme.christmas,
    );
  }

  // 3. Variable major festivals.
  final fest = _variableFestivals[key];
  if (fest != null) {
    return SpecialOccasion(
      id: 'fest:$key',
      eyebrow: fest.eyebrow,
      title: fest.title,
      subtitle: fest.subtitle,
      actionLabel: 'Add a note',
      actionRoute: '/thought-wall',
      theme: fest.theme,
    );
  }

  // 4. First day of a new month (subtle fresh start).
  if (date.day == 1) {
    final month = _monthNames[date.month - 1];
    return SpecialOccasion(
      id: 'new_month:$key',
      eyebrow: 'FIRST OF ${month.toUpperCase()}',
      title: 'Welcome to $month',
      subtitle: 'A clean slate for your habits, plans and money.',
      actionLabel: 'Quick check-in',
      actionRoute: '/morning-checkin',
      theme: OccasionTheme.freshMonth,
    );
  }

  return null;
}
