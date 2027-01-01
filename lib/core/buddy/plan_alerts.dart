import '../notifications/notification_copy.dart';
import '../notifications/notification_policy.dart';
import 'buddy_plans.dart';

/// Buttons on a plan heads-up.
const planActionLater = 'plan_later';
const planActionSkip = 'plan_skip';

/// Buttons on a plan's recap.
const planActionTomorrow = 'plan_tomorrow';
const planActionCarry = 'plan_carry';

/// Where "Plan tomorrow" goes: Buddy, already asked.
final planTomorrowRoute = Uri(
  path: '/buddy',
  queryParameters: {'prompt': 'Plan tomorrow'},
).toString();

/// One notification for a plan made with Buddy.
class PlanAlert {
  const PlanAlert({
    required this.at,
    required this.copy,
    required this.payload,
    this.actions = const [],
    this.what = '',
  });

  /// The step and its plan ("Gym · Fitness"), for clubbing alerts that
  /// come together.
  final String what;
  final DateTime at;
  final NotificationCopy copy;

  /// `/things?focus=<task>&plan=<plan>`: opens the plan's page with the
  /// step lit; buttons read it.
  final String payload;
  final List<String> actions;
}

/// The heads-ups for [plans] after [now]: one per open timed step, as long
/// before it as the plan asks (none when the plan or the step is quiet),
/// with +15 min and Skip (a tap opens it to start). The body says what comes after, so the
/// whole evening is in view from the lock screen. [redact] hides titles
/// (app lock). [sent] are heads-ups that already came today: a step whose
/// own has come isn't announced twice.
List<PlanAlert> planAlerts(
  List<LivePlan> plans,
  DateTime now, {
  List<DateTime> sent = const [],
  bool redact = false,
}) {
  final out = <PlanAlert>[];
  for (final p in plans) {
    if (!p.isActive) continue;
    final before = p.lead;
    if (before == null) continue;
    final quiet = p.quiet;
    final open = [
      for (final s in p.steps)
        if (!s.done && s.at != null && s.taskId != null) s,
    ];
    for (final (i, s) in open.indexed) {
      if (quiet.contains(s.taskId)) continue;
      final lead = s.at!.subtract(before);
      // Starting sooner than that: tell them now-ish rather than never.
      final at = lead.isAfter(now) ? lead : now.add(const Duration(minutes: 1));
      if (!s.at!.isAfter(now)) continue;
      if (!lead.isAfter(now) && sent.any((t) => !t.isBefore(lead))) continue;
      final next = i + 1 < open.length ? open[i + 1] : null;
      final mins = s.at!.difference(at).inMinutes;
      final note = [
        if (s.minutes != null) '${s.minutes} min',
        next == null
            ? 'last one in ${p.title.replaceFirst(RegExp('^Your '), 'your ')}'
            : 'then ${next.title} at ${notifyClock(next.at!)}',
      ].join(' · ');
      out.add(
        PlanAlert(
          at: at,
          copy: notificationCopyFor(NotifyKind.planStep, [
            NotifyItem(
              s.title,
              detail: mins <= 1 ? 'now' : 'in $mins min',
              note: _sentence(note),
            ),
          ], redact: redact),
          payload: '/things?focus=${s.taskId}&plan=${p.id}',
          actions: const [planActionLater, planActionSkip],
          what: redact
              ? ''
              : '${s.title} at ${notifyClock(s.at!)} · ${p.title}',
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
          ? '${step.title} moved to ${notifyClock(step.at!.add(by))}'
          : '${step.title} moved to ${notifyClock(step.at!.add(by))}, '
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
        : 'Skipped ${step.title}. ${first!.title} moved to ${notifyClock(moved)}.',
  );
}

/// The recap a little after [plan] ends: how it went, in words, with "Plan
/// tomorrow" and (when something is left) "Move the rest". Null when its
/// time has passed or it has no steps.
PlanAlert? planRecap(LivePlan plan, DateTime now, {bool redact = false}) {
  if (plan.total == 0) return null;
  final at = plan.endsAt.add(const Duration(minutes: 15));
  if (!at.isAfter(now)) return null;
  final left = [
    for (final s in plan.steps)
      if (!s.done) s.title,
  ];
  return PlanAlert(
    at: at,
    copy: notificationCopyFor(NotifyKind.recap, [
      NotifyItem(
        plan.title,
        detail: '${plan.done} of ${plan.total} done',
        note: left.isEmpty ? 'All of it' : 'Open: ${_list(left)}',
      ),
    ], redact: redact),
    payload: '/buddy?plan=${plan.id}',
    actions: [planActionTomorrow, if (left.isNotEmpty) planActionCarry],
  );
}

String _list(List<String> xs) => xs.length <= 1
    ? xs.join()
    : '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}';

/// "Move the rest": every open step of [plan] to the same time tomorrow
/// (undated ones to tomorrow, still undated in time). [now] says which day
/// tomorrow is.
PlanShift? carryRest(LivePlan plan, DateTime now) {
  final open = [
    for (final s in plan.steps)
      if (!s.done && s.taskId != null) s,
  ];
  if (open.isEmpty) return null;
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  return PlanShift(
    times: {
      for (final s in open)
        s.taskId!: s.at == null
            ? tomorrow
            : DateTime(
                tomorrow.year,
                tomorrow.month,
                tomorrow.day,
                s.at!.hour,
                s.at!.minute,
              ),
    },
    note: 'Moved ${_list([for (final s in open) s.title])} to tomorrow.',
  );
}

/// Heads-ups from different plans that come within ten minutes of each other
/// become one: "2 plan steps coming up" listing each step, its time and
/// its plan; tapping
/// opens Plans. One alert alone stays as it is, buttons and all.
List<PlanAlert> clubPlanAlerts(List<PlanAlert> alerts, {bool redact = false}) =>
    [
      for (final group in byMoment(alerts, (a) => a.at))
        if (group.length == 1)
          group.single
        else
          PlanAlert(
            at: group.first.at,
            copy: notificationCopyFor(NotifyKind.planStep, [
              for (final a in group) NotifyItem(a.what),
            ], redact: redact),
            payload: '/your-plans',
          ),
    ];
