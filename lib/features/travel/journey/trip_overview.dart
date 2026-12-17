import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_follow.dart';
import '../../../core/travel/trip_join.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../plan/plan_look.dart';
import '../travel_ui.dart';
import '../trip_sheet.dart';
import 'trip_journey.dart';

/// Ends a trip and opens its report.
Future<void> endTrip(BuildContext context, WidgetRef ref, String id) async {
  AscentHaptics.lightImpact();
  if (ref.read(tripFollowProvider).tripId == id) {
    await ref.read(tripFollowProvider.notifier).stop();
  }
  await ref.read(travelServiceProvider).endTrip(id);
  if (context.mounted) context.open('/travel/plan/story?id=$id');
}

IconData _stepIcon(TripStep s) => switch (s) {
  TripStep.where => AppIcons.place,
  TripStep.way => AppIcons.train,
  TripStep.stay => AppIcons.hotel,
  TripStep.see => AppIcons.mapFold,
  TripStep.ready => AppIcons.luggage,
  TripStep.live => AppIcons.flag,
  TripStep.report => AppIcons.star,
};

/// How far along the trip is, as seven short bars over its photo.
class JourneyBars extends StatelessWidget {
  const JourneyBars(this.journey, {super.key});
  final TripJourney journey;

  @override
  Widget build(BuildContext context) {
    final done = journey.steps.where((s) => s.state == StepMark.done).length;
    return Semantics(
      label: '$done of ${journey.steps.length} steps done',
      child: Row(
        children: [
          for (final (i, s) in journey.steps.indexed) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: switch (s.state) {
                    StepMark.done => TravelPalette.onPhoto,
                    StepMark.now => TravelPalette.light.honey,
                    StepMark.later => TravelPalette.dark.clay,
                    StepMark.ahead => TravelPalette.glassEdge,
                  },
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── What's next ───────────────────────────────────────────────────────────

/// The one thing to do next, with everything needed to do it right there.
class TripNextCard extends ConsumerWidget {
  const TripNextCard(this.journey, {super.key, this.guided = false});
  final TripJourney journey;

  /// Already inside the guide, which shows what was saved by itself.
  final bool guided;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = journey, t = j.trip, id = t.id;
    final (done, all) = j.ready;
    return switch (j.need) {
      TripNeed.go ||
      TripNeed.back ||
      TripNeed.stay => _LegCard(j, guided: guided),
      TripNeed.dates => _Card(
        title: 'When are you going?',
        sub: 'Pick the days and the rest follows.',
        button: 'Pick the days',
        onTap: () => showTripSheet(context, editing: t),
      ),
      TripNeed.places => _Card(
        title: j.plan == null
            ? 'Let me plan ${t.trip.name}'
            : 'What will you see?',
        sub: j.plan == null
            ? 'I’ll find the way there, the weather and the best places, and put your days in order.'
            : 'Pick the places you like and I’ll put your days in order.',
        button: j.plan == null ? 'Plan it for me' : 'Choose places',
        onTap: () => openPlaces(context, j),
      ),
      TripNeed.ready => _Card(
        title: done == 0 ? 'Time to get ready' : '$done of $all done',
        sub: [
          'Your list comes from the weather, your days and your medicines.',
          if (j.nextCheck case final n?) 'Next: $n.',
        ].join(' '),
        button: 'Open the checklist',
        onTap: () => context.open('/travel/plan/ready?id=$id'),
        progress: all == 0 ? null : done / all,
      ),
      TripNeed.end => _Card(
        title: 'You’re back. How did it go?',
        sub: 'See what you saw, what it cost and who owes whom.',
        button: 'Show my report card',
        buttonKey: 'trip_end',
        onTap: () => endTrip(context, ref, id),
      ),
      TripNeed.none when t.ended => _Card(
        tone: TravelTone.leaf,
        title: 'Your report card',
        sub: 'What you saw, what it cost and who owes whom.',
        button: 'Open it',
        onTap: () => context.open('/travel/plan/story?id=$id'),
      ),
      TripNeed.none => _Card(
        tone: TravelTone.leaf,
        title: 'You’re all set',
        sub: 'Everything is booked and packed. Nothing left but to go.',
        button: 'See my days',
        onTap: () => openPlaces(context, j),
      ),
      // On the road the trip itself says what's next.
      TripNeed.live => const SizedBox.shrink(),
    };
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.sub,
    required this.button,
    required this.onTap,
    this.tone = TravelTone.honey,
    this.progress,
    this.buttonKey = 'trip_next_go',
  });
  final String title, sub, button, buttonKey;
  final VoidCallback onTap;
  final TravelTone tone;
  final double? progress;

  @override
  Widget build(BuildContext context) => _Panel(
    tone: tone,
    title: title,
    sub: sub,
    children: [
      if (progress case final v?)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: v,
              minHeight: 8,
              color: context.travel.leaf,
              backgroundColor: context.travel.card,
            ),
          ),
        ),
      TravelButton(button, key: ValueKey(buttonKey), onTap: onTap),
    ],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.tone,
    required this.title,
    required this.sub,
    required this.children,
  });
  final TravelTone tone;
  final String title, sub;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('trip_next'),
    padding: const EdgeInsets.all(AppSpace.s16),
    decoration: BoxDecoration(
      color: tone.of(context).$1,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: travelHead(context, size: 21)),
        ),
        const SizedBox(height: 3),
        Text(
          sub,
          style: travelSmall(context).copyWith(color: tone.of(context).$2),
        ),
        const SizedBox(height: 14),
        ...children,
      ],
    ),
  );
}

/// Going, coming home or the room: booked already, to book, or not needed.
class _LegCard extends ConsumerWidget {
  const _LegCard(this.journey, {required this.guided});
  final TripJourney journey;
  final bool guided;

  /// What was saved and what comes next, unless that is already on screen.
  void _next(BuildContext context) {
    if (guided) return;
    context.open(
      '/travel/plan/guide?id=${journey.trip.id}&saved=${_leg == TripLeg.stay ? 'stay' : 'way'}',
    );
  }

  TripLeg get _leg => switch (journey.need) {
    TripNeed.back => TripLeg.back,
    TripNeed.stay => TripLeg.stay,
    _ => TripLeg.go,
  };

  Future<void> _own(BuildContext context, WidgetRef ref) async {
    AscentHaptics.selectionClick();
    final p = journey.plan!, leg = _leg;
    final plans = ref.read(tripPlanServiceProvider);
    final checks = ref.read(tripCheckServiceProvider);
    final way = p.way;
    final drive =
        leg == TripLeg.go &&
        waysFor(p.facts, india: p.india).contains(TripWay.drive);
    if (leg == TripLeg.stay) {
      await checks.choose(p.id, leg, null);
      await plans.setOwnStay(p.id, true);
    } else {
      // By road the days leave room for the drive instead of a train.
      if (drive) {
        await checks.goBy(p.id, TripWay.drive);
      } else {
        await checks.choose(p.id, leg, LegChoice.own);
      }
    }
    if (!context.mounted) return;
    _next(context);
    AscentSnackBar.undo(
      context,
      message: leg == TripLeg.stay
          ? 'Saved. No room to book.'
          : 'Saved. No ticket to book.',
      onUndo: () async {
        if (leg == TripLeg.stay) return plans.setOwnStay(p.id, false);
        await checks.choose(p.id, leg, null);
        if (drive && way != null) await plans.setWay(p.id, way);
      },
    );
  }

  Future<void> _later(BuildContext context, WidgetRef ref) async {
    AscentHaptics.selectionClick();
    final at = await ref
        .read(tripCheckServiceProvider)
        .askLater(journey.trip.id, _leg.what, leg: _leg);
    final rings = await ref.read(travelAskAlertsProvider)();
    if (!context.mounted) return;
    _next(context);
    AscentSnackBar.show(
      context,
      message: rings
          ? 'I’ll remind you ${planDay.format(at)}, ${clock(at.hour * 60 + at.minute)}.'
          : 'Saved. Notifications are off, so it can’t ring yet.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = journey, p = j.plan!, leg = _leg, id = p.id;
    final room = leg == TripLeg.stay;
    final from = p.row.fromPlace, to = p.row.place;
    final where = room
        ? '${countOf(p.dayCount - 1, 'night')} in $to, from ${planDay.format(p.start)}'
        : leg == TripLeg.go
        ? '${planDay.format(p.start)}, ${from == null ? 'to $to' : '$from to $to'}'
        : '${planDay.format(p.days.last)}, ${from == null ? 'from $to' : '$to to $from'}';
    return _Panel(
      tone: TravelTone.honey,
      title: switch (leg) {
        TripLeg.go when j.again => 'Still to book: the way there',
        TripLeg.back when j.again => 'Still to book: the way home',
        TripLeg.stay when j.again => 'Still to book: your room',
        TripLeg.go => 'How are you getting there?',
        TripLeg.back => 'And coming home?',
        TripLeg.stay => 'Where will you sleep?',
      },
      sub: where,
      children: [
        _Choice(
          key: const ValueKey('leg_booked'),
          icon: AppIcons.ticket,
          tone: TravelTone.leaf,
          title: 'It’s booked',
          sub: room
              ? 'Add the voucher, message or just the name'
              : 'Add the ticket from a photo, PDF or SMS',
          onTap: () => context.open(
            '/travel/add-booking?trip=$id&next=1${room ? '&kind=stay' : ''}',
          ),
        ),
        _Choice(
          key: const ValueKey('leg_book'),
          icon: AppIcons.search,
          tone: TravelTone.sky,
          title: 'I need to book',
          sub: room
              ? 'I’ll show the right area and open a booking app'
              : 'I’ll show the best way and open a booking app',
          onTap: () => context.open(
            room
                ? '/travel/plan/stay?id=$id'
                : '/travel/plan/way?id=$id${leg == TripLeg.back ? '&back=1' : ''}',
          ),
        ),
        _Choice(
          key: const ValueKey('leg_own'),
          icon: room ? AppIcons.home : AppIcons.taxi,
          tone: TravelTone.honey,
          title: room ? 'No room needed' : 'No ticket needed',
          sub: room
              ? 'Family, friends or your own place'
              : 'Driving, or going with someone',
          onTap: () => _own(context, ref),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TravelChip(
            j.again ? 'Remind me again' : 'Decide later',
            key: const ValueKey('leg_later'),
            icon: AppIcons.alarm,
            onTap: () => _later(context, ref),
          ),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final IconData icon;
  final TravelTone tone;
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: context.travel.card,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: TravelRow(
          line: false,
          leading: TravelIcon(icon, tone: tone),
          title: title,
          sub: sub,
          end: const TravelArrow(),
          onTap: onTap,
        ),
      ),
    ),
  );
}

// ── The whole trip, step by step ──────────────────────────────────────────

/// Shows what was just saved, with back leading to Travel and not into the
/// pages that saved it.
void openGuide(BuildContext context, String id, TripStep saved) {
  context.go('/travel');
  context.open('/travel/plan/guide?id=$id&saved=${saved.name}');
}

void openPlaces(BuildContext context, TripJourney j) => context.open(
  j.plan == null
      ? '/travel/plan?trip=${j.trip.id}&q=${Uri.encodeComponent(j.trip.trip.name)}'
      : '/travel/plan/${j.plan!.stops.isEmpty ? 'places' : 'days'}?id=${j.trip.id}${j.plan!.stops.isEmpty ? '&back=1' : ''}',
);

/// Seven steps down one road, each with its real details. Tapping one opens
/// what it is about.
class TripPath extends ConsumerWidget {
  const TripPath(this.journey, {super.key, this.onLive, this.upTo});
  final TripJourney journey;

  /// The last step to show; all seven without it.
  final TripStep? upTo;

  /// Opens the day itself; null where it is already on screen.
  final VoidCallback? onLive;

  VoidCallback? _tap(BuildContext context, WidgetRef ref, TripStep s) {
    final j = journey, t = j.trip, id = t.id;
    final live = j.need == TripNeed.live, planned = j.plan != null;
    void open(String to) => context.open(to);
    final rides = [j.there, j.back].whereType<BookingView>().toList();
    return switch (s) {
      TripStep.where => () => showTripSheet(context, editing: t),
      TripStep.way when rides.length == 1 && !planned => () => open(
        '/travel/booking?id=${rides.single.id}',
      ),
      TripStep.way when rides.isNotEmpty => () => open(
        '/travel/bookings?trip=$id',
      ),
      TripStep.way when planned => () => open(
        '/travel/plan/way?id=$id${j.need == TripNeed.back ? '&back=1' : ''}',
      ),
      TripStep.stay when j.room != null => () => open(
        '/travel/booking?id=${j.room!.id}',
      ),
      TripStep.stay when planned => () => open('/travel/plan/stay?id=$id'),
      TripStep.way => () => open('/travel/add-booking?trip=$id'),
      TripStep.stay => () => open('/travel/add-booking?trip=$id&kind=stay'),
      TripStep.see when t.ended && !planned => null,
      TripStep.see => () => openPlaces(context, j),
      TripStep.ready when planned => () => open(
        '/travel/plan/${live || t.ended ? 'lists' : 'ready'}?id=$id',
      ),
      TripStep.live when live => onLive,
      TripStep.report when j.need == TripNeed.end => () => endTrip(
        context,
        ref,
        id,
      ),
      TripStep.report when t.ended => () => open('/travel/plan/story?id=$id'),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Road([
    for (final s in journey.steps.take((upTo?.index ?? 6) + 1))
      (
        step: s.step,
        state: s.state,
        lines: s.lines,
        tag: s.tag,
        onTap: _tap(context, ref, s.step),
      ),
  ]);
}

/// The same road before there is a trip: what will happen, in order.
class HowTripsGo extends StatelessWidget {
  const HowTripsGo({super.key});

  @override
  Widget build(BuildContext context) => _Road([
    for (final (s, line) in const [
      (TripStep.where, 'Type a place. I find the weather, the way and photos'),
      (TripStep.way, 'Booked already, to book, or no ticket needed'),
      (TripStep.stay, 'The same three for your room'),
      (TripStep.see, 'The best places, put in order day by day'),
      (TripStep.ready, 'A checklist that writes itself, with reminders'),
      (TripStep.live, 'What’s now, what’s next and shared bills'),
      (TripStep.report, 'What you saw, spent and who owes whom'),
    ])
      (
        step: s,
        state: s == TripStep.where ? StepMark.now : StepMark.ahead,
        lines: [line],
        tag: null,
        onTap: s == TripStep.where ? () => context.open('/travel/plan') : null,
      ),
  ]);
}

class _Road extends StatelessWidget {
  const _Road(this.steps);
  final List<
    ({
      TripStep step,
      StepMark state,
      List<String> lines,
      String? tag,
      VoidCallback? onTap,
    })
  >
  steps;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in steps.indexed)
          Semantics(
            button: s.onTap != null,
            label: switch (s.state) {
              StepMark.done => 'Done',
              StepMark.now => 'Now',
              StepMark.later => 'Still open',
              StepMark.ahead => 'Later',
            },
            child: InkWell(
              key: ValueKey('step_${s.step.name}'),
              borderRadius: BorderRadius.circular(16),
              onTap: s.onTap,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        const SizedBox(height: 10),
                        _Node(_stepIcon(s.step), s.state),
                        Expanded(
                          child: i == steps.length - 1
                              ? const SizedBox(width: 2)
                              : Container(
                                  width: 2,
                                  margin: const EdgeInsets.only(top: 4),
                                  color: s.state == StepMark.done
                                      ? p.leaf
                                      : p.line,
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  s.step.title,
                                  style: travelStrong(context).copyWith(
                                    fontSize: 16.5,
                                    color: s.state == StepMark.ahead
                                        ? p.soft
                                        : null,
                                  ),
                                ),
                                if (s.tag case final t?)
                                  _Tag(t, TravelTone.clay)
                                else if (s.state == StepMark.now)
                                  const _Tag('Now', TravelTone.honey),
                              ],
                            ),
                            for (final l in s.lines)
                              Text(l, style: travelSmall(context)),
                          ],
                        ),
                      ),
                    ),
                    if (s.onTap != null)
                      Align(
                        alignment: const Alignment(0, -.35),
                        child:
                            s.step == TripStep.where && s.state == StepMark.done
                            ? Icon(AppIcons.edit, size: 18, color: p.soft)
                            : const TravelArrow(),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Node extends StatelessWidget {
  const _Node(this.icon, this.state);
  final IconData icon;
  final StepMark state;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final (bg, fg) = switch (state) {
      StepMark.done => (p.leaf, TravelPalette.onLeaf),
      StepMark.now => (p.honey, TravelPalette.onHoney),
      StepMark.later => (p.clayTint, p.clay),
      StepMark.ahead => (p.wash, p.soft),
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
      child: Icon(
        state == StepMark.done ? AppIcons.check : icon,
        size: 20,
        color: fg,
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.tone);
  final String text;
  final TravelTone tone;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: tone.of(context).$1,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: travelSmall(
        context,
      ).copyWith(color: tone.of(context).$2, fontSize: 13),
    ),
  );
}

// ── The days ──────────────────────────────────────────────────────────────

/// Every day as one card to read: its weather, tickets and places with
/// their times. On the road, today comes first.
class TripDays extends StatelessWidget {
  const TripDays(this.journey, {super.key});
  final TripJourney journey;

  static bool has(TripJourney j) =>
      j.plan != null && j.plan!.stops.any((s) => s.day != null);

  @override
  Widget build(BuildContext context) {
    final p = journey.plan!;
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    final live = journey.need == TripNeed.live;
    final days = [
      for (final (i, d) in p.days.indexed)
        if (!live || !d.isBefore(today)) (i, d),
    ];
    // A child of a page with 20 px sides, running to both edges.
    return SingleChildScrollView(
      key: const ValueKey('trip_days'),
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (n, (i, d)) in days.take(14).indexed) ...[
              if (n > 0) const SizedBox(width: 12),
              _DayCard(plan: p, index: i, day: d, today: d == today),
            ],
          ],
        ),
      ),
    );
  }
}

bool _same(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "21° / 9°, rain" for one day; null without weather.
String? tripDayWeather(TripPlan p, DateTime day) {
  final w = p.facts.weather.where((w) => _same(w.day, day)).firstOrNull;
  return w == null
      ? null
      : '${w.high}° / ${w.low}°${w.rain >= 1 ? ', rain' : ''}';
}

/// What a day holds in order: the minute (0 and 24 h have no time), what,
/// and whether it was seen.
List<(int, String, bool)> tripDayRows(TripPlan plan, DateTime day) => [
  for (final b in plan.bookings)
    if (!b.cancelled && _same(b.row.startAt, day))
      (
        b.row.startTimed ? b.row.startAt.hour * 60 + b.row.startAt.minute : 0,
        b.kind.moves ? b.headline : 'Check in, ${b.headline}',
        false,
      ),
  for (final s in plan.on(day))
    (s.startMin ?? 24 * 60, s.name, s.doneAt != null),
]..sort((a, b) => a.$1.compareTo(b.$1));

class _DayCard extends StatelessWidget {
  const _DayCard({
    required this.plan,
    required this.index,
    required this.day,
    required this.today,
  });
  final TripPlan plan;
  final int index;
  final DateTime day;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    final stops = plan.on(day);
    final rows = tripDayRows(plan, day);
    final photo = stops.where((s) => s.photo != null).firstOrNull?.photo;
    return SizedBox(
      width: 264,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              context.open('/travel/plan/days?id=${plan.id}&day=$index'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 104,
                child: PlacePhoto(photo ?? plan.row.photo, full: true),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      today ? 'Today' : 'Day ${index + 1}',
                      style: travelHead(context, size: 18),
                    ),
                    Text(
                      [
                        planDay.format(day),
                        ?tripDayWeather(plan, day),
                      ].join(' · '),
                      style: travelSmall(context),
                    ),
                    const SizedBox(height: 10),
                    if (rows.isEmpty)
                      Text('A free day', style: travelBody(context)),
                    for (final (at, name, done) in rows.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (at > 0 && at < 24 * 60)
                                TextSpan(
                                  text: '${clock(at)}  ',
                                  style: travelSmall(
                                    context,
                                  ).copyWith(color: c.leafInk),
                                ),
                              TextSpan(text: name),
                              if (done)
                                TextSpan(
                                  text: '  Been',
                                  style: travelSmall(context),
                                ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: travelStrong(context),
                        ),
                      ),
                    if (rows.length > 4)
                      Text(
                        '${rows.length - 4} more',
                        style: travelSmall(context),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the trip costs so far, opening its money.
class TripMoneyRow extends StatelessWidget {
  const TripMoneyRow(this.trip, {super.key, this.onTap});
  final TripView trip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = trip, owe = t.myNet, budget = t.trip.budget;
    return TravelRow(
      key: const ValueKey('trip_money'),
      line: false,
      leading: const TravelIcon(AppIcons.payments, tone: TravelTone.honey),
      title: t.total > 0 ? '${rupees(t.total)} spent' : 'Nothing spent yet',
      sub: [
        if (t.total > 0 && t.people.length > 1)
          'your share ${rupees(t.myShare)}',
        if (owe.abs() > .5)
          owe > 0 ? 'you owe ${rupees(owe)}' : '${rupees(-owe)} owed to you',
        if (budget != null && budget >= t.total)
          '${rupees(budget - t.total)} left of ${rupees(budget)}',
        if (budget != null && budget < t.total)
          '${rupees(t.total - budget)} over your ${rupees(budget)}',
        if (owe.abs() <= .5 && budget == null)
          t.total == 0
              ? 'Bills and tickets add up here'
              : t.people.length > 1
              ? 'everyone is even'
              : 'See what it went on',
      ].join(' · '),
      end: const TravelArrow(),
      onTap: onTap ?? () => context.open('/travel/trip?id=${t.id}&tab=money'),
    );
  }
}

/// Another trip on the same days, or right before or after this one.
class TripNeighbourNote extends ConsumerWidget {
  const TripNeighbourNote(
    this.trip,
    this.near, {
    super.key,
    required this.onTap,
  });
  final TripView trip;
  final TripNeighbour near;
  final VoidCallback onTap;

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    AscentHaptics.mediumImpact();
    final follow = ref.read(tripFollowProvider);
    if (follow.tripId == trip.id || follow.tripId == near.trip.id) {
      await ref.read(tripFollowProvider.notifier).stop();
    }
    try {
      final r = await ref.read(tripJoinProvider).join(trip.id, near.trip.id);
      if (!context.mounted) return;
      final router = GoRouter.of(context);
      AscentSnackBar.undo(
        context,
        message: 'Now one trip: ${r.name}',
        onUndo: () async {
          router.go('/travel');
          await r.undo();
        },
      );
      router.go('/travel');
      router.open('/travel/plan/guide?id=${r.id}&all=1');
    } on ArgumentError catch (e) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: '${e.message}');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clash = near.title.endsWith('same days');
    final tone = clash ? TravelTone.clay : TravelTone.sky;
    return TravelNote(
      key: const ValueKey('trip_neighbour'),
      tone: tone,
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            clash ? AppIcons.calendarMonth : AppIcons.link,
            size: 22,
            color: tone.of(context).$2,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(near.title, style: travelStrong(context)),
                Text(near.sub, style: travelSmall(context)),
                const SizedBox(height: 10),
                TravelChip(
                  'Make them one trip',
                  key: const ValueKey('trip_join'),
                  onTap: () => _join(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const TravelArrow(),
        ],
      ),
    );
  }
}
