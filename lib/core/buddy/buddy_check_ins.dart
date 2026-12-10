import 'package:intl/intl.dart';

import '../database/app_database.dart';

/// One notification the buddy sends by itself.
class BuddyNotice {
  const BuddyNotice(
    this.at,
    this.title,
    this.body,
    this.payload, {
    this.followUpId,
  });
  final DateTime at;
  final String title, body, payload;

  /// Set for "did you get to it?": the notification gets Done / Not yet.
  final String? followUpId;
}

String _short(String s, [int max = 64]) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > max ? '${t.substring(0, max - 1)}…' : t;
}

/// "Did you get to it?" at the time each open follow-up is due, within
/// [horizon]; at most [cap], soonest first. [redact] hides the words on
/// the lock screen (app lock).
List<BuddyNotice> followUpNotices(
  List<BuddyFollowUpRow> open,
  DateTime now, {
  Duration horizon = const Duration(days: 7),
  int cap = 20,
  bool redact = false,
}) => [
  for (final f
      in open
          .where(
            (f) => f.dueAt.isAfter(now) && f.dueAt.isBefore(now.add(horizon)),
          )
          .take(cap))
    BuddyNotice(
      f.dueAt,
      'Did you get to it?',
      redact
          ? 'Something you said you’d do. Tap to tell me how it went.'
          : 'You said you’d: ${_short(f.what)}. How did it go?',
      '/buddy?followUp=${f.id}',
      followUpId: f.id,
    ),
];

/// The morning plan at 8:30 for [day]: what's on, and the first timed thing.
/// After a sick day ([afterSick]) it asks how they are before anything else.
/// [tasks] are that day's open to-dos (hidden dose to-dos already left out).
BuddyNotice? morningNotice(
  DateTime day,
  List<Task> tasks,
  DateTime now, {
  bool redact = false,
  bool afterSick = false,
}) {
  final at = DateTime(day.year, day.month, day.day, 8, 30);
  if (!at.isAfter(now)) return null;
  bool timed(Task t) =>
      t.plannedDate != null &&
      (t.plannedDate!.hour != 0 || t.plannedDate!.minute != 0);
  final open = [
    for (final t in tasks)
      if (t.actualCompletedDate == null && !t.isArchived) t,
  ];
  final first = ([
    for (final t in open)
      if (timed(t)) t,
  ]..sort((a, b) => a.plannedDate!.compareTo(b.plannedDate!))).firstOrNull;
  final String body;
  if (open.isEmpty) {
    body = 'Your day is open. Want to plan it together?';
  } else if (redact) {
    body =
        '${open.length} ${open.length == 1 ? 'thing' : 'things'} today. '
        'Tap to go over them.';
  } else {
    final n = '${open.length} ${open.length == 1 ? 'thing' : 'things'} today';
    body = first == null
        ? '$n. Start with “${_short(open.first.title, 48)}”?'
        : '$n. First up: ${_short(first.title, 48)} at '
              '${DateFormat('h:mm a').format(first.plannedDate!)}.';
  }
  return afterSick
      ? BuddyNotice(
          at,
          'Feeling better today?',
          open.isEmpty
              ? 'Nothing is waiting. Take it slow.'
              : 'Take it slow. ${open.length} '
                    '${open.length == 1 ? 'thing is' : 'things are'} on '
                    'today, and any of it can wait.',
          '/home',
        )
      : BuddyNotice(at, 'Good morning', body, '/buddy?checkin=morning');
}
