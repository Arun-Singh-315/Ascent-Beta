import 'package:intl/intl.dart';

import 'buddy_plans.dart';

/// Buttons on a plan heads-up.
const planActionStart = 'plan_start';
const planActionLater = 'plan_later';
const planActionSkip = 'plan_skip';

/// How long before a step its heads-up comes.
const planHeadsUp = Duration(minutes: 10);

/// One notification for a plan made with Buddy.
class PlanAlert {
  const PlanAlert({
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
    this.actions = const [],
  });
  final DateTime at;
  final String title;
  final String body;

  /// `/things?focus=<task>&plan=<plan>`: opens the step; buttons read it.
  final String payload;
  final List<String> actions;
}

String _clock(DateTime t) => DateFormat('h:mm a').format(t).toLowerCase();

/// The heads-ups for [plans] after [now]: one per open timed step, a little
/// before it starts, with Start, +15 min and Skip. The body says what comes
/// after, so the whole evening is in view from the lock screen. [redact]
/// hides titles (app lock).
List<PlanAlert> planAlerts(
  List<LivePlan> plans,
  DateTime now, {
  bool redact = false,
}) {
  final out = <PlanAlert>[];
  for (final p in plans) {
    final open = [
      for (final s in p.steps)
        if (!s.done && s.at != null && s.taskId != null) s,
    ];
    for (final (i, s) in open.indexed) {
      final lead = s.at!.subtract(planHeadsUp);
      // Starting in under 10 minutes: tell them now-ish rather than never.
      final at = lead.isAfter(now) ? lead : now.add(const Duration(minutes: 1));
      if (!s.at!.isAfter(now)) continue;
      final next = i + 1 < open.length ? open[i + 1] : null;
      final mins = s.at!.difference(at).inMinutes;
      final title = redact
          ? 'Next in your plan'
          : mins <= 1
          ? '${s.title} now'
          : '${s.title} in $mins min';
      final body = redact
          ? 'Open Ascent to see it.'
          : [
              if (s.minutes != null) '${s.minutes} min',
              next == null
                  ? 'last one in ${p.title.toLowerCase()}'
                  : 'then ${next.title} at ${_clock(next.at!)}',
            ].join(' · ');
      out.add(
        PlanAlert(
          at: at,
          title: title,
          body: _sentence(body),
          payload: '/things?focus=${s.taskId}&plan=${p.id}',
          actions: const [planActionStart, planActionLater, planActionSkip],
        ),
      );
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

String _sentence(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// What a button on a heads-up does to the rest of the plan.
class PlanShift {
  const PlanShift({required this.times, required this.note});

  /// New start for each to-do that moves (task id → time).
  final Map<int, DateTime> times;

  /// One line saying what happened ("DSA moved to 8:30 pm").
  final String note;
}

/// "+15 min" moves [taskId] and every open step after it by [by].
/// "Skip" moves [taskId] to the same time tomorrow and pulls the open steps
/// after it up by its length (never earlier than [now], never earlier than
/// their own time minus that length, so fixed gaps stay).
PlanShift? replanRest(
  LivePlan plan,
  int taskId,
  String action,
  DateTime now, {
  Duration by = const Duration(minutes: 15),
}) {
  final steps = [
    for (final s in plan.steps)
      if (s.at != null && !s.done) s,
  ];
  final i = steps.indexWhere((s) => s.taskId == taskId);
  if (i < 0) return null;
  final step = steps[i];
  final rest = steps.sublist(i + 1);
  final times = <int, DateTime>{};
  if (action == planActionLater) {
    for (final s in steps.sublist(i)) {
      times[s.taskId!] = s.at!.add(by);
    }
    return PlanShift(
      times: times,
      note: rest.isEmpty
          ? '${step.title} moved to ${_clock(step.at!.add(by))}'
          : '${step.title} moved to ${_clock(step.at!.add(by))}, '
                'the rest ${by.inMinutes} min later',
    );
  }
  if (action != planActionSkip) return null;
  times[step.taskId!] = step.at!.add(const Duration(days: 1));
  final gap = Duration(minutes: step.minutes ?? 30);
  var earliest = now.add(const Duration(minutes: 5));
  // Round to the next 5 minutes so times read cleanly.
  earliest = earliest.add(Duration(minutes: (5 - earliest.minute % 5) % 5));
  earliest = DateTime(
    earliest.year,
    earliest.month,
    earliest.day,
    earliest.hour,
    earliest.minute,
  );
  for (final s in rest) {
    var at = s.at!.subtract(gap);
    if (at.isBefore(earliest)) at = earliest;
    if (at.isBefore(s.at!)) times[s.taskId!] = at;
    earliest = (times[s.taskId!] ?? s.at!).add(
      Duration(minutes: s.minutes ?? 30),
    );
  }
  final first = rest.isEmpty ? null : rest.first;
  final moved = first == null ? null : times[first.taskId!];
  return PlanShift(
    times: times,
    note: moved == null
        ? 'Skipped ${step.title}. It’s on tomorrow.'
        : 'Skipped ${step.title}. ${first!.title} moved to ${_clock(moved)}.',
  );
}
