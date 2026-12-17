import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_draft.dart' show sameTown;
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../booking/booking_words.dart';
import '../plan/plan_look.dart' show countOf, planDay;
import '../travel_ui.dart' show rupees;

/// A trip from the first word typed to the report, in the order it happens.
enum TripStep {
  where('Where and when'),
  way('Getting there and back'),
  stay('Where you’ll sleep'),
  see('Places to see'),
  ready('Get ready'),
  live('On the trip'),
  report('Report card');

  const TripStep(this.title);
  final String title;
}

/// [later] was left for later or still isn't booked; [ahead] comes in its
/// own time.
enum StepMark { done, now, later, ahead }

/// The one thing to do next.
enum TripNeed { dates, places, go, back, stay, ready, live, end, none }

class JourneyStep {
  const JourneyStep(this.step, this.state, this.lines, {this.tag});
  final TripStep step;
  final StepMark state;

  /// What is known about it, in plain words.
  final List<String> lines;

  /// "To book", "Waiting list".
  final String? tag;
}

/// Where one trip stands: every step with its real details, and what's next.
class TripJourney {
  const TripJourney({
    required this.trip,
    required this.plan,
    required this.bookings,
    required this.steps,
    required this.need,
    required this.again,
    required this.ready,
    required this.nextCheck,
    this.there,
    this.back,
    this.room,
  });
  final TripView trip;
  final TripPlan? plan;
  final List<BookingView> bookings;
  final List<JourneyStep> steps;
  final TripNeed need;

  /// [need] was put off before and is the only thing still open.
  final bool again;

  /// Ticked and all, of the things to do before leaving.
  final (int, int) ready;
  final String? nextCheck;
  final BookingView? there, back, room;

  JourneyStep step(TripStep s) => steps[s.index];

  /// What is known about a step; one never answered says so, not what it is
  /// about.
  List<String> known(TripStep s) => switch (step(s).state) {
    StepMark.ahead || StepMark.now when !again && s != TripStep.ready => const [
      'Not decided yet',
    ],
    _ => step(s).lines,
  };
}

/// How many days a trip takes; one when it has no end.
int tripLength(TripView t) {
  final s = t.trip.startDay, e = t.trip.endDay;
  return s == null || e == null ? 1 : _days(s, e) + 1;
}

int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// "8 days to go", "Tomorrow", "Day 2 of 4", "You’re back".
String tripWhen(TripView t, DateTime now) {
  if (t.dayLabel(now) case final d?) return d;
  final s = t.trip.startDay;
  if (s == null) return 'No dates yet';
  final n = _days(now, s);
  if (t.ended || n <= 0) return 'You’re back';
  return n == 1 ? 'Tomorrow' : '$n days to go';
}

/// "You, Neha, Ravi", or "Just you".
String tripParty(TripView t) => t.people.length < 2
    ? 'Just you'
    : [for (final x in t.people) x.isMe ? 'You' : x.name].join(', ');

/// Reads a trip's plan, tickets, lists and choices into its seven steps.
TripJourney tripJourney(
  TripView t, {
  required DateTime now,
  TripPlan? plan,
  List<BookingView> bookings = const [],
  List<TripCheckRow> checks = const [],
  Map<TripLeg, LegChoice> choices = const {},
}) {
  final start = t.trip.startDay, end = t.trip.endDay;
  final days = tripLength(t);
  final live = t.isLive(now);
  final over = t.ended || (end != null && _days(end, now) > 0);
  final before = !live && !over;
  final (:there, :back) = start == null
      ? (there: null, back: null)
      : splitRides(bookings, start, days);
  final room = roomOf(bookings);

  // A leg is settled by a booking, or by not needing one.
  final r = plan?.row;
  final local =
      r != null &&
      r.fromLat != null &&
      r.fromLon != null &&
      sameTown(r.fromLat!, r.fromLon!, r.lat, r.lon);
  // Said, not guessed: the plan suggests the road on its own.
  final road =
      local ||
      plan?.way == TripWay.drive && choices[TripLeg.go] == LegChoice.own;
  bool own(TripLeg l) =>
      choices[l] == LegChoice.own ||
      switch (l) {
        TripLeg.go => road && there == null,
        // Driving there means driving back.
        TripLeg.back => road && there == null && back == null,
        TripLeg.stay => days < 2 || (r?.ownStay ?? false),
      };
  final legs = {TripLeg.go: there, TripLeg.back: back, TripLeg.stay: room};
  bool settled(TripLeg l) => legs[l] != null || own(l);
  bool open(TripLeg l) => !settled(l) && choices[l] != LegChoice.later;

  final prep = [
    for (final c in checks)
      if (CheckPhase.before.any((x) => x.name == c.phase)) c,
  ];
  final ticked = prep.where((c) => c.doneAt != null).length;
  final packed = prep.isNotEmpty && ticked == prep.length;
  final stops = plan?.stops.where((s) => s.day != null).toList() ?? const [];

  final put = [
    for (final l in TripLeg.values)
      if (!settled(l) && choices[l] == LegChoice.later) l,
  ];
  TripNeed of(TripLeg l) => switch (l) {
    TripLeg.go => TripNeed.go,
    TripLeg.back => TripNeed.back,
    TripLeg.stay => TripNeed.stay,
  };
  var again = false;
  final TripNeed need;
  if (t.ended) {
    need = TripNeed.none;
  } else if (over) {
    need = TripNeed.end;
  } else if (live) {
    need = TripNeed.live;
  } else if (start == null) {
    need = TripNeed.dates;
  } else if (plan == null) {
    // Everything after this is worked out from the place.
    need = TripNeed.places;
  } else if (TripLeg.values.where(open).firstOrNull case final l?) {
    need = of(l);
  } else if (stops.isEmpty) {
    need = TripNeed.places;
  } else if (prep.isNotEmpty && !packed) {
    need = TripNeed.ready;
  } else if (put.firstOrNull case final l?) {
    need = of(l);
    again = true;
  } else {
    need = TripNeed.none;
  }

  String leg(TripLeg l) {
    final b = legs[l];
    if (b != null) return '${b.headline}, ${bookingWhen(b)}';
    if (own(l)) {
      final km = plan?.facts.drive?.km;
      return switch (l) {
        TripLeg.stay => days < 2 ? 'Back the same day' : 'At your own place',
        _ when local => 'It’s your own town',
        _ when road && km != null => 'By road, $km km',
        _ => 'No ticket needed',
      };
    }
    return choices[l] == LegChoice.later
        ? 'Left for later. I’ll remind you'
        : 'Not booked yet';
  }

  final waiting = [there, back].any((b) => b?.status == BookingStatus.waiting);
  final mine = need == TripNeed.go || need == TripNeed.back;
  final wayDone = settled(TripLeg.go) && settled(TripLeg.back);
  final anyWay = wayDone || there != null || back != null;
  StepMark state(bool done, bool isNow, {bool missing = false}) => done
      ? StepMark.done
      : isNow
      ? StepMark.now
      : missing
      ? StepMark.later
      : StepMark.ahead;

  final places = t.visits.length;
  final seen = stops.where((s) => s.doneAt != null).length;
  final steps = [
    JourneyStep(TripStep.where, state(start != null, need == TripNeed.dates), [
      start == null
          ? 'Pick your days'
          : end == null || end == start
          ? planDay.format(start)
          : '${planDay.format(start)} to ${planDay.format(end)}',
      tripParty(t),
    ]),
    JourneyStep(
      TripStep.way,
      state(
        wayDone,
        mine && before,
        missing: !over && (put.any((l) => l != TripLeg.stay) || live || anyWay),
      ),
      over && !anyWay
          ? const ['No tickets added']
          : !anyWay && put.isEmpty
          ? const ['Train, flight, bus or your own car']
          : leg(TripLeg.go) == leg(TripLeg.back)
          ? [leg(TripLeg.go)]
          : ['Going: ${leg(TripLeg.go)}', 'Home: ${leg(TripLeg.back)}'],
      tag: over
          ? null
          : waiting
          ? 'Waiting list'
          : wayDone || need == TripNeed.go && !again
          ? null
          : anyWay || put.any((l) => l != TripLeg.stay)
          ? 'To book'
          : null,
    ),
    JourneyStep(
      TripStep.stay,
      state(
        settled(TripLeg.stay),
        need == TripNeed.stay,
        missing: !over && (put.contains(TripLeg.stay) || live),
      ),
      [
        settled(TripLeg.stay)
            ? leg(TripLeg.stay)
            : over
            ? 'No room added'
            : '${countOf(days - 1, 'night')}. ${leg(TripLeg.stay)}',
      ],
      tag: !over && !settled(TripLeg.stay) && put.contains(TripLeg.stay)
          ? 'To book'
          : null,
    ),
    JourneyStep(
      TripStep.see,
      state(stops.isNotEmpty || over, need == TripNeed.places),
      [
        stops.isEmpty
            ? over
                  ? '${countOf(places, 'place')} saved'
                  : 'I’ll suggest the best ones, you choose'
            : seen > 0
            ? '$seen of ${stops.length} seen'
            : '${countOf(stops.length, 'place')} over ${countOf({for (final s in stops) s.day}.length, 'day')}',
      ],
    ),
    JourneyStep(
      TripStep.ready,
      state(packed || over || live, need == TripNeed.ready),
      [
        prep.isEmpty || over || live
            ? before
                  ? 'Bags, medicines, papers and home'
                  : 'Bags and home'
            : packed
            ? 'All ${prep.length} done'
            : '$ticked of ${prep.length} done',
      ],
    ),
    JourneyStep(TripStep.live, state(over, live), [
      live
          ? t.dayLabel(now)!
          : over
          ? countOf(days, 'day')
          : start == null
          ? 'Your day, hour by hour'
          : 'Opens on ${planDay.format(start)}',
    ]),
    JourneyStep(TripStep.report, state(t.ended, need == TripNeed.end), [
      t.ended
          ? [
              if (t.total > 0) '${rupees(t.total)} spent',
              countOf(places, 'place'),
            ].join(', ')
          : 'What you saw, spent and owe',
    ]),
  ];
  return TripJourney(
    trip: t,
    plan: plan,
    bookings: bookings,
    steps: steps,
    need: need,
    again: again,
    ready: (ticked, prep.length),
    nextCheck: prep.where((c) => c.doneAt == null).firstOrNull?.title,
    there: there,
    back: back,
    room: room,
  );
}

/// The trips still in play, the one that matters most first: on now, then the
/// nearest ahead, then home again but not closed, then saved with no days.
List<TripView> tripsInPlay(List<TripView> trips, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final open = trips.where((t) => !t.ended).toList();
  return [
    ...open.where((t) => t.isLive(now)),
    ...open.where((t) => t.trip.startDay?.isAfter(today) ?? false).toList()
      ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!)),
    ...open.where(
      (t) =>
          t.trip.endDay != null &&
          t.trip.endDay!.isBefore(today) &&
          today.difference(t.trip.endDay!).inDays <= 14,
    ),
    ...open.where((t) => t.trip.startDay == null),
  ];
}

/// What to do next, in one line.
String tripNextLine(TripJourney j) => switch (j.need) {
  TripNeed.dates => 'Next: pick your days',
  TripNeed.places => 'Next: choose what to see',
  TripNeed.go when j.again => 'Still to book: the way there',
  TripNeed.back when j.again => 'Still to book: the way home',
  TripNeed.stay when j.again => 'Still to book: your room',
  TripNeed.go => 'Next: how you get there',
  TripNeed.back => 'Next: how you come home',
  TripNeed.stay => 'Next: where you’ll sleep',
  TripNeed.ready => 'Next: the checklist, ${j.ready.$1} of ${j.ready.$2} done',
  TripNeed.live => 'See what’s next today',
  TripNeed.end => 'Your report card is ready',
  TripNeed.none => 'Everything is ready',
};

/// The whole trip in words, for someone who asks about it: each step with
/// what is known, the days, and what comes next.
String tripBrief(TripJourney j, DateTime now) {
  final t = j.trip, p = j.plan;
  final today = DateTime(now.year, now.month, now.day);
  final days = p == null
      ? const <DateTime>[]
      : [
          for (final d in p.days)
            if (!d.isBefore(today)) d,
        ];
  return [
    '**${t.trip.name}, ${tripWhen(t, now)}**',
    for (final s in j.steps.take(TripStep.ready.index + 1))
      '**${s.step.title}:** ${j.known(s.step).join('. ')}${s.tag == null ? '' : ' (${s.tag!.toLowerCase()})'}',
    if (days.isNotEmpty && p!.stops.any((s) => s.day != null))
      [
        for (final d in days.take(5))
          '${planDay.format(d)}: ${p.on(d).isEmpty ? 'free' : p.on(d).map((s) => s.name).join(', ')}',
      ].join('\n\n'),
    if (t.total > 0) '${rupees(t.total)} spent so far.',
    if (j.need != TripNeed.live) '${tripNextLine(j)}.',
  ].join('\n\n');
}

/// One trip's steps, read once.
Future<TripJourney?> readJourney(
  TripCheckService checks,
  String id, {
  DateTime? now,
}) async {
  await checks.ensure(id);
  final t = await checks.plans.travel.trip(id);
  if (t == null) return null;
  return tripJourney(
    t,
    now: now ?? DateTime.now(),
    plan: await checks.plans.plan(id),
    bookings: await checks.plans.bookings.bookings(tripId: id),
    checks: await checks.checks(id),
    choices: await checks.watchChoices(id).first,
  );
}

/// How [t] sits beside another trip: on the same days, or right after.
typedef TripNeighbour = ({TripView trip, String title, String sub});

/// The nearest trip ahead that touches this one: a clash first, else one
/// within two days of it.
TripNeighbour? tripNeighbour(TripView t, List<TripView> all) {
  final s = t.trip.startDay, e = t.trip.endDay ?? t.trip.startDay;
  if (s == null || e == null || t.ended) return null;
  TripNeighbour? near;
  // Soonest first, so every page names the same one.
  final byDay = all.where((o) => o.trip.startDay != null).toList()
    ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
  for (final o in byDay) {
    final os = o.trip.startDay, oe = o.trip.endDay ?? o.trip.startDay;
    if (o.id == t.id || o.ended || os == null || oe == null) continue;
    final after = _days(e, os), prior = _days(oe, s);
    // Ending one and starting the next on one day is fine; two trips that
    // are both only that day are not.
    if (after < 0 && prior < 0 || after == 0 && prior == 0) {
      final from = s.isAfter(os) ? s : os, to = e.isBefore(oe) ? e : oe;
      return (
        trip: o,
        title: '${o.trip.name} is on the same days',
        sub: from == to
            ? 'Both hold ${planDay.format(from)}. Move one, or make them one trip.'
            : 'Both hold ${planDay.format(from)} to ${planDay.format(to)}. Move one, or make them one trip.',
      );
    }
    String gap(int n) => switch (n) {
      0 => 'the same day',
      1 => 'the day',
      _ => '$n days',
    };
    if (after >= 0 && after <= 2) {
      near ??= (
        trip: o,
        title: after == 0
            ? '${o.trip.name} starts the same day'
            : '${o.trip.name} starts ${gap(after)} after',
        sub:
            'This one ends ${planDay.format(e)}, that one starts ${planDay.format(os)}.',
      );
    } else if (prior >= 0 && prior <= 2) {
      near ??= (
        trip: o,
        title: prior == 0
            ? '${o.trip.name} ends the same day'
            : '${o.trip.name} ends ${gap(prior)} before',
        sub:
            'That one ends ${planDay.format(oe)}, this one starts ${planDay.format(s)}.',
      );
    }
  }
  return near;
}

/// One trip's steps, following everything they are read from. Null while it
/// is still being read, so nothing half-true shows first.
final tripJourneyProvider = Provider.autoDispose.family<TripJourney?, String>((
  ref,
  id,
) {
  final trip = ref.watch(tripProvider(id)).value;
  final plan = ref.watch(tripPlanProvider(id));
  final bookings = ref.watch(tripBookingsProvider(id)).value;
  final checks = ref.watch(tripChecksProvider(id)).value;
  final choices = ref.watch(tripChoicesProvider(id)).value;
  if (trip == null ||
      (plan.isLoading && !plan.hasValue) ||
      bookings == null ||
      checks == null ||
      choices == null) {
    return null;
  }
  return tripJourney(
    trip,
    now: DateTime.now(),
    plan: plan.value,
    bookings: bookings,
    checks: checks,
    choices: choices,
  );
});
