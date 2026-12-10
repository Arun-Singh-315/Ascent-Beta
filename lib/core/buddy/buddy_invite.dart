import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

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

/// What a live fact is about (the card picks its icon and colour).
enum FactKind { free, next, plan, record, water, dose, slipped, done }

/// One fact for Buddy's live card on Home.
@immutable
class BuddyFact {
  const BuddyFact(this.kind, this.text, {this.detail, String? route})
    : _route = route;
  final FactKind kind;
  final String text;
  final String? detail;
  final String? _route;

  /// The screen it is about, at the very item when there is one.
  String get route =>
      _route ??
      switch (kind) {
        FactKind.dose => '/medicine',
        FactKind.water => '/hydration',
        FactKind.free => '/buddy',
        FactKind.plan || FactKind.record => '/your-plans',
        FactKind.slipped || FactKind.next || FactKind.done => '/things',
      };
}

/// The facts Buddy's Home card turns through, most urgent first: a plan
/// under way, what slipped, a dose waiting, what's next, free time, water,
/// and how your plans have been going ([record] lines). Pure.
List<BuddyFact> buddyFacts(
  BuddyPulse p, {
  String? planLine,
  String? planDetail,
  String? planRoute,
  List<String> record = const [],
}) {
  final out = <BuddyFact>[];
  if (planLine != null) {
    out.add(
      BuddyFact(FactKind.plan, planLine, detail: planDetail, route: planRoute),
    );
  }
  final slipped = p.slipped.length;
  if (slipped > 0) {
    out.add(
      BuddyFact(
        FactKind.slipped,
        '$slipped ${slipped == 1 ? 'thing' : 'things'} slipped by',
        detail: p.slipped.first.title,
        route: '/things?focus=${p.slipped.first.id}',
      ),
    );
  }
  final doses = p.dosesWaiting;
  if (doses.isNotEmpty) {
    out.add(
      BuddyFact(
        FactKind.dose,
        doses.length == 1
            ? '${doses.first.name} is waiting'
            : '${doses.length} doses waiting',
      ),
    );
  }
  final open = [
    for (final t in p.today)
      if (!t.done) t,
  ]..sort((a, b) => (a.at ?? DateTime(9999)).compareTo(b.at ?? DateTime(9999)));
  // What's still ahead; anything missed has its own line above.
  final missed = {for (final t in p.slipped) t.id};
  final ahead = [
    for (final t in open)
      if (!missed.contains(t.id)) t,
  ];
  if (ahead.isNotEmpty) {
    final n = ahead.first;
    final started = n.at != null && !n.at!.isAfter(p.now);
    out.add(
      BuddyFact(
        FactKind.next,
        '${started ? 'Now' : 'Next'}: ${n.title}',
        detail: [
          if (n.at != null)
            DateFormat('h:mm a').format(n.at!).toLowerCase()
          else
            'any time',
          if (ahead.length > 1) '${ahead.length - 1} more today',
        ].join(' · '),
        route: '/things?focus=${n.id}',
      ),
    );
  } else if (open.isEmpty && p.today.isNotEmpty) {
    out.add(
      BuddyFact(
        FactKind.done,
        'All ${p.today.length} done today',
        detail: 'Nice work',
      ),
    );
  }
  final free = buddyFreeMinutes(p);
  if (free >= 30 && p.now.hour < 21) {
    out.add(
      BuddyFact(
        FactKind.free,
        '${freeLabel(free)} free ${p.now.hour >= 17 ? 'this evening' : 'today'}',
        detail: 'Room to plan something',
      ),
    );
  }
  if (p.waterGoal > 0 && p.waterMl < p.waterGoal && p.now.hour >= 10) {
    final left = p.waterGoal - p.waterMl;
    out.add(
      BuddyFact(
        FactKind.water,
        '${(left / 1000).toStringAsFixed(1)} L of water to go',
        detail: p.waterMl == 0
            ? null
            : '${(p.waterMl / 1000).toStringAsFixed(1)} L so far',
      ),
    );
  }
  for (final line in record.take(2)) {
    out.add(BuddyFact(FactKind.record, line));
  }
  return out;
}
