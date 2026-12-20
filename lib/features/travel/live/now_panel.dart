import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/day_planner.dart' show hopMinutes;
import '../../../core/travel/here_locator.dart' show HereProblem;
import '../../../core/travel/hubs.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_follow.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_trail.dart';
import '../../../core/travel/trip_facts.dart' show HubStop;
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_words.dart' show bookingTime;
import '../booking/bookings_screen.dart' show openMaps;
import '../booking/travel_look.dart';
import '../plan/book_box.dart';
import '../plan/plan_look.dart';
import '../plan/search_screen.dart' show PlaceBox;

final hubsProvider = FutureProvider<Hubs>((_) => Hubs.load());

/// Moves "in 20 min" along while the page is open.
final _minuteProvider = StreamProvider.autoDispose<int>(
  (_) => Stream.periodic(const Duration(minutes: 1), (n) => n),
);

/// What is happening on a live trip this minute, from the clock, the
/// tickets, the plan and, when followed, the phone's path.
final tripMomentProvider = Provider.autoDispose.family<TripMoment, TripView>((
  ref,
  trip,
) {
  ref.watch(_minuteProvider);
  return tripMoment(
    trip,
    plan: ref.watch(tripPlanProvider(trip.id)).value,
    bookings: ref.watch(tripBookingsProvider(trip.id)).value ?? const [],
    path: ref.watch(tripPathProvider(trip.id)).value ?? const [],
    hubs: ref.watch(hubsProvider).value,
    now: DateTime.now(),
  );
});

final _unknownStopProvider = FutureProvider.autoDispose.family<Pause?, String>((
  ref,
  id,
) {
  ref
    ..watch(tripPathProvider(id))
    ..watch(tripBookingsProvider(id));
  return ref
      .watch(trailServiceProvider)
      .unknownStop(id, following: ref.watch(tripFollowProvider).tripId == id);
});

String _when(DateTime t) => clock(t.hour * 60 + t.minute);

/// The top of a live trip's page: now, next, and whatever needs a word.
class NowPanel extends ConsumerWidget {
  const NowPanel({super.key, required this.trip, this.offerFollow = true});
  final TripView trip;

  /// Offers "Follow my trip" underneath. Home leaves it to the trip page;
  /// once it is on, it is said on top either way.
  final bool offerFollow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(tripMomentProvider(trip));
    final stop = ref.watch(_unknownStopProvider(trip.id)).value;
    final on = ref.watch(tripFollowProvider).tripId == trip.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Following is said on top once it is on; the offer waits underneath.
        if (on) ...[_Live(trip: trip), const SizedBox(height: 12)],
        switch (m.phase) {
          TripPhase.setOut => _SetOut(trip: trip, m: m),
          TripPhase.riding => _Riding(trip: trip, m: m),
          TripPhase.landed => _Landed(trip: trip, m: m),
          _ => _There(trip: trip, m: m),
        },
        if (stop != null) ...[
          const SizedBox(height: 14),
          _WhatWasIt(key: ValueKey(stop.from), trip: trip.id, stop: stop),
        ],
        if (!on && offerFollow) ...[
          const SizedBox(height: 12),
          _Live(trip: trip),
        ],
      ],
    );
  }
}

/// "Follow my trip", or that it is on.
class _Live extends ConsumerWidget {
  const _Live({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(tripFollowProvider);
    final p = context.travel;
    if (f.tripId == trip.id) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: const ValueKey('trip_live'),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: p.leafTint,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.myLocation, size: 15, color: p.leafInk),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  'Live, following your trip',
                  style: AscentTextStyles.label.copyWith(
                    color: p.leafInk,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final sub = switch (f.problem) {
      HereProblem.permissionDenied =>
        'Ascent needs your location for this. Tap to allow it',
      HereProblem.locationOff =>
        'Location is off on this phone. Turn it on, then tap',
      HereProblem.noFix => 'Couldn’t read where you are. Tap to try again',
      null =>
        'Keeps the places you stop at. A quick look every few minutes, so it’s easy on the battery. Never shared',
    };
    return TravelNote(
      key: const ValueKey('trip_follow'),
      tone: f.problem == null ? TravelTone.leaf : TravelTone.clay,
      onTap: () async {
        AscentHaptics.lightImpact();
        await ref.read(tripFollowProvider.notifier).start(trip.id);
        if (ref.read(tripFollowProvider).problem ==
                HereProblem.permissionDenied &&
            context.mounted &&
            f.problem == HereProblem.permissionDenied) {
          context.open('/phone-access');
        }
      },
      child: Row(
        children: [
          const Icon(AppIcons.myLocation, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Follow my trip', style: travelStrong(context)),
                Text(sub, style: travelSmall(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Setting out ───────────────────────────────────────────────────────────

class _SetOut extends StatelessWidget {
  const _SetOut({required this.trip, required this.m});
  final TripView trip;
  final TripMoment m;

  @override
  Widget build(BuildContext context) {
    final r = m.ride!, at = m.leaveAt!;
    final late = at.isBefore(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          late ? 'Time to leave' : 'Leave by ${_when(at)}',
          style: travelTitle(context),
        ),
        const SizedBox(height: 4),
        Text(
          '${r.headline} leaves at ${bookingTime(r.row.startAt, r.kind)}.'
          '${r.seatLine == null ? '' : ' ${r.seatLine}.'}',
          style: travelBody(context),
        ),
        const SizedBox(height: 14),
        TravelButton(
          'Show the ticket',
          key: const ValueKey('now_ticket'),
          onTap: () => context.open('/travel/booking?id=${r.id}'),
        ),
        TravelRow(
          key: const ValueKey('now_check'),
          line: false,
          leading: const TravelIcon(AppIcons.checklist, tone: TravelTone.honey),
          title: m.home ? 'Before you go' : 'Last check',
          sub: 'Nothing left behind',
          end: const TravelArrow(),
          onTap: () => context.open(
            m.home
                ? '/travel/plan/lists?id=${trip.id}&tab=home'
                : '/travel/plan/check?id=${trip.id}',
          ),
        ),
      ],
    );
  }
}

// ── On the way ────────────────────────────────────────────────────────────

class _Riding extends ConsumerWidget {
  const _Riding({required this.trip, required this.m});
  final TripView trip;
  final TripMoment m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.travel;
    final r = m.ride!, g = m.progress;
    final to = r.row.toPlace ?? r.row.title;
    final due = r.row.endTimed ? r.row.endAt : null;
    final rings = ref.watch(tripWakeProvider(r.id)).value;
    final wake = rings != null;
    final left = g?.eta?.difference(DateTime.now()).inMinutes;
    final flying = r.kind == BookingKind.flight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          g?.passing != null
              ? 'Near ${g!.passing!.name}'
              : 'On the way to ${_short(to)}',
          style: travelTitle(context),
        ),
        const SizedBox(height: 4),
        Text(
          g == null
              ? due == null
                    ? r.seatLine ?? 'Have a good journey.'
                    : 'Due at ${bookingTime(due, r.kind)} by the ticket.'
              : left == null
              ? '${g.kmLeft} km to go.'
              : '${_short(to)} in about ${spell((left / 5).ceil() * 5)}, ${g.kmLeft} km to go.',
          style: travelBody(context),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: LinearProgressIndicator(
            value: g?.done ?? _byClock(r.row.startAt, due),
            minHeight: 7,
            color: c.river,
            backgroundColor: c.skyTint,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                '${_short(r.row.fromPlace ?? 'Start')} ${bookingTime(r.row.startAt, r.kind)}',
                style: travelSmall(context),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                due == null
                    ? _short(to)
                    : '${_short(to)} ${bookingTime(due, r.kind)}',
                textAlign: TextAlign.end,
                style: travelSmall(context),
              ),
            ),
          ],
        ),
        if (g != null && g.lateBy > 0) ...[
          const SizedBox(height: 14),
          TravelNote(
            key: const ValueKey('now_late'),
            tone: TravelTone.clay,
            onTap: () => context.open(
              '/travel/plan/late?id=${trip.id}&booking=${r.id}&at=${g.eta!.millisecondsSinceEpoch}',
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Running about ${spell((g.lateBy / 5).round() * 5)} late',
                        style: travelStrong(context),
                      ),
                      Text('See what moves', style: travelSmall(context)),
                    ],
                  ),
                ),
                const TravelArrow(),
              ],
            ),
          ),
        ],
        if (!flying && due != null) ...[
          const SizedBox(height: 6),
          Semantics(
            toggled: wake,
            child: TravelRow(
              key: const ValueKey('now_wake'),
              line: false,
              leading: TravelIcon(
                AppIcons.alarm,
                tone: wake ? TravelTone.honey : TravelTone.sky,
              ),
              title: 'Wake me 30 min before',
              sub: wake
                  ? rings.isAfter(DateTime.now())
                        ? 'Rings at ${_when(rings)}, and moves along if it runs late'
                        : 'Rang at ${_when(rings)}'
                  : 'By the ticket, and moves along when the ${r.kind == BookingKind.bus ? 'bus' : 'train'} is late',
              end: TravelTick(wake),
              onTap: () async {
                AscentHaptics.selectionClick();
                final s = ref.read(tripCheckServiceProvider);
                final ok = await s.setWake(
                  trip.id,
                  r.id,
                  _short(to),
                  wake ? null : g?.soonest ?? due,
                );
                if (wake || !ok) return;
                final heard = await ref.read(travelAskAlertsProvider)();
                if (!heard && context.mounted) {
                  AscentSnackBar.show(
                    context,
                    message:
                        'Saved. Notifications are off, so it can’t ring yet.',
                  );
                }
              },
            ),
          ),
        ],
        const SizedBox(height: 10),
        TravelButton(
          'Show the ticket',
          key: const ValueKey('now_ticket'),
          onTap: () => context.open('/travel/booking?id=${r.id}'),
        ),
      ],
    );
  }

  static double? _byClock(DateTime from, DateTime? to) {
    if (to == null || !to.isAfter(from)) return 0;
    return (DateTime.now().difference(from).inMinutes /
            to.difference(from).inMinutes)
        .clamp(0, 1);
  }
}

/// "Pendra Road" from "Pendra Road (PND)".
String _short(String place) =>
    place.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();

/// Whether [place], as a ticket writes it, is [hub].
bool isHub(HubStop hub, String place) {
  final said = place.toLowerCase(), name = hub.name.toLowerCase();
  return said.contains('(${hub.code.toLowerCase()})') ||
      said.contains(name) ||
      (_short(said).isNotEmpty && name.contains(_short(said)));
}

// ── Just arrived ──────────────────────────────────────────────────────────

class _Landed extends ConsumerWidget {
  const _Landed({required this.trip, required this.m});
  final TripView trip;
  final TripMoment m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = _short(m.ride!.row.toPlace ?? m.ride!.row.title);
    final plan = ref.watch(tripPlanProvider(trip.id)).value;
    final hotel = (ref.watch(tripBookingsProvider(trip.id)).value ?? const [])
        .where((b) => b.kind == BookingKind.stay && !b.cancelled)
        .firstOrNull;
    // What was looked up is about the trip's own station. Getting off at
    // another one, its road and weather would be wrong.
    final hub = m.ride!.kind == BookingKind.flight
        ? plan?.facts.airport
        : plan?.facts.station;
    final own = hub != null && isHub(hub, m.ride!.row.toPlace ?? '');
    final road = own ? hub.road : null;
    final w = !own || (plan?.facts.lastYear ?? true)
        ? null
        : plan!.facts.on(DateTime.now());
    final to = hotel?.row.title ?? plan?.row.place ?? trip.trip.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          m.home ? 'Welcome home' : 'Welcome to $at',
          style: travelTitle(context),
        ),
        const SizedBox(height: 4),
        Text(
          m.home
              ? 'One last thing: see who still owes what.'
              : [
                  if (road != null)
                    '${road.km} km of road to go, about ${spell(road.minutes)}.',
                  if (w != null) 'It reaches ${w.high}° today.',
                  if (road == null && w == null) 'Take your bags, all of them.',
                ].join(' '),
          style: travelBody(context),
        ),
        const SizedBox(height: 14),
        if (m.home)
          TravelButton(
            'Settle up',
            key: const ValueKey('landed_money'),
            icon: AppIcons.payments,
            onTap: () => context.open('/travel/trip?id=${trip.id}&tab=money'),
          )
        else
          TravelButton(
            'Find a ride to $to',
            key: const ValueKey('landed_cab'),
            icon: AppIcons.taxi,
            onTap: () {
              final app = bookingApps(
                BookFor.cab,
                place: to,
                start: DateTime.now(),
                end: DateTime.now(),
                india: plan?.india ?? true,
                lat: hotel?.row.lat ?? plan?.row.lat,
                lon: hotel?.row.lon ?? plan?.row.lon,
              ).first;
              openBookingApp(context, ref, app);
            },
          ),
        const SizedBox(height: 8),
        TravelRow(
          key: const ValueKey('landed_tell'),
          line: !m.home,
          leading: const TravelIcon(AppIcons.whatsapp, tone: TravelTone.leaf),
          title: 'Tell home you’ve reached',
          sub: 'One tap to WhatsApp or copy',
          end: const TravelArrow(),
          onTap: () => showShareMenu(
            context,
            m.home
                ? 'Reached home safely.'
                : 'Reached $at safely${to == at ? '' : ', going on to $to'}.',
            title: 'Tell home',
          ),
        ),
        if (!m.home) ...[
          TravelRow(
            key: const ValueKey('landed_way'),
            line: hotel?.row.phone != null,
            leading: const TravelIcon(AppIcons.mapFold, tone: TravelTone.sky),
            title: 'The way on Maps',
            end: const TravelArrow(),
            onTap: () => openMaps(context, ref, to: hotel?.row.address ?? to),
          ),
          if (hotel?.row.phone case final phone?)
            TravelRow(
              key: const ValueKey('landed_hotel'),
              line: false,
              leading: const TravelIcon(
                AppIcons.phoneCall,
                tone: TravelTone.honey,
              ),
              title: 'Call the hotel',
              sub: 'Tell them when you’ll be there',
              end: const TravelArrow(),
              onTap: () => ref
                  .read(openAppsProvider)
                  .view(Uri(scheme: 'tel', path: phone)),
            ),
        ],
      ],
    );
  }
}

// ── At the place ──────────────────────────────────────────────────────────

class _There extends ConsumerWidget {
  const _There({required this.trip, required this.m});
  final TripView trip;
  final TripMoment m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = m.next;
    final now = DateTime.now();
    final here = m.since == null ? 0 : now.difference(m.since!).inMinutes;
    final plan = ref.watch(tripPlanProvider(trip.id)).value;
    final today = [
      for (final s in plan?.stops ?? const <TripStopRow>[])
        if (s.day != null &&
            s.day!.year == now.year &&
            s.day!.month == now.month &&
            s.day!.day == now.day)
          s,
    ];
    final seen = today.where((s) => s.doneAt != null).length;
    final w = plan == null || plan.facts.lastYear ? null : plan.facts.on(now);
    // Standing at it, the button says so; on the way, it shows the way.
    final near = (m.nextMeters ?? 9999) < 400;
    final evening = now.hour >= 19;
    void way() => openMaps(
      context,
      ref,
      to: next!.lat == null
          ? '${next.name}, ${trip.trip.name}'
          : '${next.lat},${next.lon}',
    );
    final title = m.here != null
        ? 'You’re at ${m.here}'
        : next != null
        ? trip.dayLabel(now)?.split(' of ').first ?? trip.trip.name
        : today.isNotEmpty
        ? 'That’s all for today'
        : plan == null
        ? trip.dayLabel(now) ?? trip.trip.name
        : 'A free day';
    final sub = [
      if (m.here != null && here >= 5)
        'Here for ${spell(here)}.'
      else if (today.isNotEmpty)
        seen == 0
            ? '${countOf(today.length, 'place')} today.'
            : '$seen of ${countOf(today.length, 'place')} seen.',
      if (w != null && w.rain >= 1 && m.here == null) 'Rain is likely.',
    ].join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: travelTitle(context)),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(sub, style: travelBody(context)),
        ],
        if (next != null) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: const ValueKey('now_next'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => context.open(
                    '/travel/plan/place?id=${trip.id}&name=${Uri.encodeComponent(next.name)}',
                  ),
                  child: Row(
                    children: [
                      PhotoThumb(next.photo, size: 62),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_away(m, next), style: travelSmall(context)),
                            Text(next.name, style: travelHead(context)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // The other thing to do with it, without a second button.
              if (near)
                TravelRoundButton(
                  key: const ValueKey('now_way'),
                  icon: AppIcons.mapFold,
                  label: 'Directions to ${next.name}',
                  onTap: way,
                )
              else
                TravelRoundButton(
                  key: const ValueKey('now_seen'),
                  icon: AppIcons.checkCircle,
                  label: 'Been to ${next.name}',
                  onTap: () => _seen(context, ref, next),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (near)
            TravelButton(
              'Been there',
              key: const ValueKey('now_seen'),
              icon: AppIcons.checkCircle,
              onTap: () => _seen(context, ref, next),
            )
          else
            TravelButton(
              'Directions',
              key: const ValueKey('now_way'),
              icon: AppIcons.mapFold,
              onTap: way,
            ),
        ] else if (plan != null && today.isEmpty && !evening) ...[
          const SizedBox(height: 14),
          TravelButton(
            'Find something to do',
            key: const ValueKey('now_places'),
            onTap: () =>
                context.open('/travel/plan/places?id=${trip.id}&back=1'),
          ),
        ],
        // The day is done, or it is evening: write it down while it's fresh.
        if (next == null && (today.isNotEmpty || evening)) ...[
          const SizedBox(height: 14),
          TravelButton(
            'Today, written for you',
            key: const ValueKey('trip_night'),
            icon: AppIcons.autoAwesome,
            onTap: () => context.open('/travel/plan/night?id=${trip.id}'),
          ),
        ] else if (evening)
          TravelRow(
            key: const ValueKey('trip_night'),
            line: false,
            leading: const TravelIcon(
              AppIcons.autoAwesome,
              tone: TravelTone.honey,
            ),
            title: 'Today, written for you',
            end: const TravelArrow(),
            onTap: () => context.open('/travel/plan/night?id=${trip.id}'),
          ),
      ],
    );
  }

  static String _away(TripMoment m, TripStopRow next) {
    final far = m.nextMeters;
    final now = DateTime.now();
    // A time that has passed helps nobody.
    final at =
        next.startMin == null ||
            next.startMin! < now.hour * 60 + now.minute - 10
        ? 'Next'
        : 'Next, ${clock(next.startMin!)}';
    if (far == null) return at;
    final min = hopMinutes(far);
    return '$at, about ${spell(min < 5 ? 5 : min)} ${far < 960 ? 'on foot' : 'by road'}';
  }

  Future<void> _seen(
    BuildContext context,
    WidgetRef ref,
    TripStopRow next,
  ) async {
    AscentHaptics.lightImpact();
    final s = ref.read(trailServiceProvider);
    final visit = await s.seen(trip.id, next);
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: '${next.name} added to your trip',
      onUndo: () => s.unsee(next.id, visit),
    );
  }
}

// ── A stop that wasn't planned ────────────────────────────────────────────

class _WhatWasIt extends ConsumerStatefulWidget {
  const _WhatWasIt({super.key, required this.trip, required this.stop});
  final String trip;
  final Pause stop;
  @override
  ConsumerState<_WhatWasIt> createState() => _WhatWasItState();
}

class _WhatWasItState extends ConsumerState<_WhatWasIt> {
  final _text = TextEditingController();
  bool _naming = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _keep(String name, {String? kind}) async {
    if (name.trim().isEmpty) return;
    AscentHaptics.lightImpact();
    final t = ref.read(trailServiceProvider);
    final id = await t.nameStop(widget.trip, widget.stop, name, kind: kind);
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: '$name added to your trip',
      onUndo: () => t.plans.travel.deleteVisit(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stop;
    final p = context.travel;
    return Container(
      key: const ValueKey('now_unknown'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.honeyTint,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'You stopped for ${spell(s.minutes)}. What was it?',
            style: travelHead(context, size: 17.5),
          ),
          Text(
            '${_when(s.from)}, not in your plan',
            style: travelSmall(context),
          ),
          const SizedBox(height: 12),
          if (_naming)
            PlaceBox(
              onGo: () => _keep(_text.text),
              child: TextField(
                key: const ValueKey('unknown_name'),
                controller: _text,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: _keep,
                cursorColor: p.leafInk,
                style: AscentTextStyles.row.copyWith(
                  color: p.ink,
                  fontSize: 16.5,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  hintText: 'Give it a name',
                  hintStyle: AscentTextStyles.row.copyWith(
                    color: p.soft,
                    fontSize: 16.5,
                  ),
                ),
              ),
            )
          else
            Wrap(
              spacing: AppSpace.s8,
              runSpacing: AppSpace.s8,
              children: [
                for (final (name, kind) in const [
                  ('Tea break', 'food'),
                  ('Food', 'food'),
                  ('Viewpoint', 'nature'),
                  ('Temple', 'sight'),
                ])
                  TravelChip(name, onTap: () => _keep(name, kind: kind)),
                TravelChip(
                  'Name it',
                  key: const ValueKey('unknown_type'),
                  onTap: () => setState(() => _naming = true),
                ),
                TravelChip(
                  'Don’t keep it',
                  key: const ValueKey('unknown_skip'),
                  onTap: () {
                    AscentHaptics.selectionClick();
                    ref.read(trailServiceProvider).skipStop(s);
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
