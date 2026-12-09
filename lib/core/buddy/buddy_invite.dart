import 'package:flutter/foundation.dart';

import 'buddy_pulse.dart';

/// What Buddy's Home card says right now: one line about the day, one
/// question, and two things to start planning with a tap.
@immutable
class BuddyInvite {
  const BuddyInvite({
    required this.line,
    required this.ask,
    required this.starts,
  });

  /// About the day ("3 h free this evening").
  final String line;

  /// Buddy's question ("Want to plan tonight together?").
  final String ask;

  /// (label, what is sent to Buddy) pairs, at most two.
  final List<(String, String)> starts;
}

/// Planning stops at this hour; later is wind-down.
const _dayEnd = 22;

/// Minutes from [now] to 10 pm not taken by open timed to-dos.
int buddyFreeMinutes(BuddyPulse p) {
  final now = p.now;
  final end = DateTime(now.year, now.month, now.day, _dayEnd);
  if (!now.isBefore(end)) return 0;
  final busy = <(DateTime, DateTime)>[
    for (final t in p.today)
      if (!t.done && t.at != null)
        (t.at!, t.at!.add(Duration(minutes: t.length))),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var free = 0;
  var cursor = now;
  for (final (s, e) in busy) {
    if (!e.isAfter(cursor)) continue;
    final start = s.isAfter(end) ? end : s;
    if (start.isAfter(cursor)) free += start.difference(cursor).inMinutes;
    if (e.isAfter(cursor)) cursor = e.isAfter(end) ? end : e;
    if (!cursor.isBefore(end)) break;
  }
  if (cursor.isBefore(end)) free += end.difference(cursor).inMinutes;
  return free;
}

/// "3 h", "1 h 30 min", "45 min".
String freeLabel(int minutes) {
  final h = minutes ~/ 60, m = (minutes % 60) ~/ 15 * 15;
  if (h == 0) return '$minutes min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// The invite for [p]. Pure, so it works offline and is easy to check.
BuddyInvite buddyInvite(BuddyPulse p) {
  final hour = p.now.hour;
  const tomorrow = ('Plan tomorrow', 'Plan tomorrow with me');
  if (hour >= 21 || hour < 5) {
    return const BuddyInvite(
      line: 'Day’s nearly done',
      ask: 'Want to set up tomorrow together?',
      starts: [tomorrow, ('How did today go?', 'How did today go?')],
    );
  }
  final slipped = p.slipped.length;
  if (slipped > 0) {
    return BuddyInvite(
      line: '$slipped ${slipped == 1 ? 'thing' : 'things'} slipped by',
      ask: 'Want to fit ${slipped == 1 ? 'it' : 'them'} back in?',
      starts: const [
        ('Re-plan with me', 'Help me fit what slipped back into today'),
        ('Plan my day', 'Plan my day'),
      ],
    );
  }
  final evening = hour >= 17;
  final free = buddyFreeMinutes(p);
  final rest = evening
      ? ('Plan my evening', 'Plan my evening')
      : ('Plan my day', 'Plan my day');
  if (free >= 60) {
    return BuddyInvite(
      line: '${freeLabel(free)} free ${evening ? 'this evening' : 'today'}',
      ask: evening
          ? 'Want to plan tonight together?'
          : 'Want to plan it together?',
      starts: [rest, tomorrow],
    );
  }
  return BuddyInvite(
    line: 'Your day is full',
    ask: 'Want me to look for some room?',
    starts: [rest, tomorrow],
  );
}
