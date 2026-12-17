import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_draft.dart';
import '../../../core/travel/trip_facts.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../core/travel/trip_scout.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/bookings_screen.dart' show openMaps;
import '../booking/booking_words.dart';
import '../booking/travel_look.dart';
import 'book_box.dart';
import 'plan_look.dart';
import 'search_screen.dart';

/// Loads the plan for a step; says so when the trip is gone.
class PlanBuilder extends ConsumerWidget {
  const PlanBuilder({super.key, required this.id, required this.builder});
  final String id;
  final Widget Function(BuildContext, TripPlan) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(tripPlanProvider(id));
    final p = v.value;
    if (p != null) return builder(context, p);
    return TravelPage(
      title: v.isLoading ? null : 'This trip isn’t here any more',
      lead: v.isLoading ? null : 'It was deleted, or planned another way.',
      children: const [],
    );
  }
}

/// A step with a photo above and a page that curves over it.
class PhotoStep extends StatelessWidget {
  const PhotoStep({
    super.key,
    required this.photo,
    required this.children,
    required this.footer,
    this.actions = const [],
  });
  final String? photo;
  final List<Widget> children, actions;
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final size = MediaQuery.sizeOf(context);
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final tall = (size.height * (big ? .16 : .26)).clamp(90.0, 240.0);
    return Scaffold(
      backgroundColor: p.page,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: tall + 30,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PlacePhoto(photo, full: true),
                const PhotoShade(low: 1.0),
              ],
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top,
            left: 8,
            right: 8,
            child: Row(
              children: [
                TravelRoundButton(
                  icon: AppIcons.arrowBack,
                  label: 'Back',
                  onPhoto: true,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: actions,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned.fill(
            top: tall,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.page,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s20,
                          AppSpace.s20,
                          AppSpace.s20,
                          AppSpace.s16,
                        ),
                        children: children,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.s16,
                        AppSpace.s8,
                        AppSpace.s16,
                        AppSpace.s12,
                      ),
                      child: footer,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── The way there ─────────────────────────────────────────────────────────

class WayScreen extends ConsumerStatefulWidget {
  const WayScreen({super.key, required this.id, this.back = false});
  final String id;

  /// The way home instead of the way there.
  final bool back;
  @override
  ConsumerState<WayScreen> createState() => _WayScreenState();
}

/// Getting there and the room, each in one line of the finished plan. Both
/// are already chosen; a tap changes or books them.
class WayAndStayRows extends StatelessWidget {
  const WayAndStayRows({super.key, required this.plan});
  final TripPlan plan;

  @override
  Widget build(BuildContext context) {
    final p = plan, f = p.facts;
    final la = p.row.fromLat, lo = p.row.fromLon;
    if (la != null && lo != null && sameTown(la, lo, p.row.lat, p.row.lon)) {
      return const SizedBox.shrink();
    }
    final ways = waysFor(f, india: p.india);
    final way = ways.contains(p.way) ? p.way : ways.firstOrNull;
    final ride = p.bookings
        .where((b) => b.kind.moves && !b.cancelled)
        .firstOrNull;
    final room = p.bookings
        .where((b) => b.kind == BookingKind.stay && !b.cancelled)
        .firstOrNull;
    String then(HubStop h) =>
        'To ${h.name}, then ${h.road?.km ?? h.km} km by road';
    final near = f.heart;
    return Column(
      children: [
        TravelRow(
          key: const ValueKey('days_way'),
          leading: TravelIcon(
            ride != null
                ? bookingIcon(ride.kind)
                : way == null
                ? AppIcons.place
                : wayIcon(way),
            tone: TravelTone.sky,
          ),
          label: 'Getting there',
          title:
              ride?.headline ??
              switch (way) {
                TripWay.train => 'By train',
                TripWay.fly => 'By air',
                TripWay.bus => 'By bus',
                TripWay.drive => 'By road',
                null => 'Choose a way',
              },
          sub: ride != null
              ? bookingWhen(ride)
              : switch (way) {
                  TripWay.train => then(f.station!),
                  TripWay.fly => then(f.airport!),
                  TripWay.bus || TripWay.drive when f.drive != null =>
                    '${f.drive!.km} km${way == TripWay.drive ? ', about ${spell(f.drive!.minutes)}' : ''}',
                  _ when p.row.fromPlace == null => 'Say where you start from',
                  _ => null,
                },
          end: const TravelArrow(),
          onTap: () => context.open('/travel/plan/way?id=${p.id}'),
        ),
        if (p.dayCount > 1)
          TravelRow(
            key: const ValueKey('days_stay'),
            leading: const TravelIcon(AppIcons.hotel, tone: TravelTone.honey),
            label: 'Staying',
            title:
                room?.headline ??
                (p.row.ownStay
                    ? 'At your own place'
                    : near == null
                    ? 'In ${p.row.place}'
                    : 'Near ${near.name}'),
            sub: room != null
                ? bookingWhen(room)
                : p.row.ownStay
                ? null
                : 'No room booked yet',
            end: const TravelArrow(),
            onTap: () => context.open('/travel/plan/stay?id=${p.id}'),
          ),
      ],
    );
  }
}

class _WayScreenState extends ConsumerState<WayScreen> {
  bool _looking = false;
  String? _note;

  Future<void> _from(TripPlan p) async {
    final from = await Navigator.of(context).push<PlacePick>(
      MaterialPageRoute(
        builder: (_) => const TripSearchScreen(purpose: SearchFor.from),
      ),
    );
    if (from == null || !mounted) return;
    setState(() {
      _looking = true;
      _note = null;
    });
    final plans = ref.read(tripPlanServiceProvider);
    await rememberTravelHome(ref.read(sharedPreferencesProvider), from);
    await plans.setFrom(p.id, from);
    TripFacts? got;
    await for (final f
        in ref
            .read(tripScoutProvider)
            .scout(
              planPlace(p),
              from: from,
              start: p.start,
              days: p.dayCount,
              known: p.facts.withoutWay(),
            )) {
      got = f;
    }
    if (got != null) {
      await plans.setFacts(p.id, got);
      final best = waysFor(got, india: p.india).firstOrNull;
      if (best != null) await plans.setWay(p.id, best);
    }
    if (mounted) {
      setState(() {
        _looking = false;
        _note = got?.missed.contains('way') ?? true
            ? 'Couldn’t look the road up. Try again when you’re online.'
            : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      final f = p.facts;
      final ways = waysFor(f, india: p.india);
      final way = ways.contains(p.way) ? p.way : ways.firstOrNull;
      final rides = p.bookings
          .where((b) => b.kind.moves && !b.cancelled)
          .toList();
      if (widget.back) return _WayHome(plan: p, way: way);
      return PhotoStep(
        photo: p.row.photo,
        footer: TravelButton(
          'Done',
          key: const ValueKey('way_next'),
          onTap: () async {
            // Leaving it on "by road" is saying so.
            if (rides.isEmpty && way == TripWay.drive) {
              await ref.read(tripCheckServiceProvider).goBy(p.id, way!);
            }
            if (context.mounted) Navigator.of(context).maybePop();
          },
        ),
        children: [
          Text(
            rides.isNotEmpty
                ? 'Your way there is booked'
                : way == null
                ? 'How will you get there?'
                : _headline(p, way),
            style: travelTitle(context),
          ),
          const SizedBox(height: 14),
          if (rides.isNotEmpty) ...[
            for (final b in rides)
              TravelRow(
                leading: TravelIcon(bookingIcon(b.kind), tone: TravelTone.sky),
                title: b.headline,
                sub: bookingWhen(b),
                end: const TravelArrow(),
                onTap: () => context.open('/travel/booking?id=${b.id}'),
              ),
            const SizedBox(height: 16),
          ],
          TravelRow(
            key: const ValueKey('way_from'),
            leading: const TravelIcon(AppIcons.home, tone: TravelTone.honey),
            label: 'Start from',
            title: p.row.fromPlace ?? 'Choose your city',
            faint: p.row.fromPlace == null,
            end: _looking
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const TravelArrow(),
            onTap: _looking ? null : () => _from(p),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: TravelNote(tone: TravelTone.clay, child: Text(_note!)),
            ),
          if (ways.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final w in ways)
                  TravelChip(
                    w.label,
                    key: ValueKey('way_${w.name}'),
                    icon: wayIcon(w),
                    on: w == way,
                    onTap: () {
                      AscentHaptics.selectionClick();
                      ref.read(tripCheckServiceProvider).goBy(p.id, w);
                    },
                  ),
              ],
            ),
          ],
          if (way != null) ...[
            const SizedBox(height: 18),
            _Legs(_legs(p, way)),
            const SizedBox(height: 16),
            if (way == TripWay.drive)
              TravelButton(
                'See the road on Maps',
                look: TravelButtonLook.honey,
                icon: AppIcons.mapFold,
                onTap: () => openMaps(
                  context,
                  ref,
                  from: p.row.fromPlace,
                  to: '${p.row.lat},${p.row.lon}',
                ),
              )
            else
              BookBox(
                key: ValueKey('book_${way.name}'),
                verb: switch (way) {
                  TripWay.train => 'Find trains',
                  TripWay.fly => 'Find flights',
                  _ => 'Find buses',
                },
                trip: p.id,
                what: wayBook(way)!,
                apps: appsFor(p, wayBook(way)!),
              ),
            const SizedBox(height: 12),
            TravelRow(
              key: const ValueKey('way_ticket'),
              line: false,
              leading: const TravelIcon(AppIcons.ticket, tone: TravelTone.leaf),
              title: 'I have my ticket',
              sub: 'Add it and your days fit around the real times',
              end: const TravelArrow(),
              onTap: () =>
                  context.open('/travel/add-booking?trip=${p.id}&next=1'),
            ),
          ] else if (!_looking && p.row.fromPlace != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                f.missed.contains('way')
                    ? 'The way there needs a connection. Open “Start from” to try again.'
                    : 'I couldn’t find a road, station or airport that fits. Maps may know a way.',
                style: travelBody(context),
              ),
            ),
        ],
      );
    },
  );

  static String _headline(TripPlan p, TripWay w) {
    if (overnight(w, p.facts)) {
      return w == TripWay.drive
          ? 'A long road. Break it with a night'
          : 'Sleep on the way, wake up there';
    }
    return switch (w) {
      TripWay.fly => 'Fly in, skip the long road',
      TripWay.drive =>
        p.facts.drive == null
            ? 'A short drive away'
            : 'Windows down, ${spell(p.facts.drive!.minutes)} on the road',
      TripWay.bus => 'A seat by the window',
      TripWay.train => 'Take the train',
    };
  }

  /// The journey in steps. Only distances and road times that were looked
  /// up; train and flight times come from the ticket or the booking app.
  static List<(IconData, String, String)> _legs(TripPlan p, TripWay w) {
    final f = p.facts;
    final home = p.row.fromPlace ?? 'Home';
    String on(HubStop h) => h.road != null
        ? '${h.road!.km} km by road, about ${spell(h.road!.minutes)}'
        : 'About ${h.km} km more';
    return switch (w) {
      TripWay.train => [
        (
          AppIcons.train,
          f.fromStation!.name,
          '${planDay.format(p.start)}. Pick your train in the app',
        ),
        (AppIcons.taxi, f.station!.name, on(f.station!)),
        (AppIcons.place, p.row.place, 'You’re there'),
      ],
      TripWay.fly => [
        (
          AppIcons.flightTakeoff,
          '${f.fromAirport!.name} airport',
          '${planDay.format(p.start)}. About ${spell(flyMinutes(f.flyKm ?? 0))} in the air, more if you change planes',
        ),
        (AppIcons.taxi, '${f.airport!.name} airport', on(f.airport!)),
        (AppIcons.place, p.row.place, 'You’re there'),
      ],
      TripWay.bus => [
        (AppIcons.bus, home, planDay.format(p.start)),
        (
          AppIcons.place,
          p.row.place,
          f.drive == null
              ? 'A short way by road'
              : '${f.drive!.km} km by road. Buses take longer than a car’s ${spell(f.drive!.minutes)}',
        ),
      ],
      TripWay.drive => [
        (AppIcons.home, home, planDay.format(p.start)),
        (
          AppIcons.place,
          p.row.place,
          f.drive == null
              ? 'A short way by road'
              : '${f.drive!.km} km, about ${spell(f.drive!.minutes)} without long stops',
        ),
      ],
    };
  }
}

/// Coming home: the last day, the app to book with, or no ticket at all.
class _WayHome extends ConsumerWidget {
  const _WayHome({required this.plan, required this.way});
  final TripPlan plan;
  final TripWay? way;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = plan, what = wayBook(way);
    final home = p.row.fromPlace;
    final ticket = ridesOf(p).back;
    final own =
        ref.watch(tripChoicesProvider(p.id)).value?[TripLeg.back] ==
        LegChoice.own;
    return PhotoStep(
      photo: p.row.photo,
      footer: TravelButton(
        'Done',
        key: const ValueKey('way_next'),
        onTap: () => Navigator.of(context).maybePop(),
      ),
      children: [
        Text(
          ticket != null
              ? 'Your way home is booked'
              : home == null
              ? 'Coming home'
              : 'Home to $home',
          style: travelTitle(context),
        ),
        const SizedBox(height: 8),
        Text(
          '${planDay.format(p.days.last)}, the last day of your trip. '
          'Return seats often go first.',
          style: travelBody(context),
        ),
        const SizedBox(height: 16),
        if (ticket != null)
          TravelRow(
            leading: TravelIcon(bookingIcon(ticket.kind), tone: TravelTone.sky),
            title: ticket.headline,
            sub: bookingWhen(ticket),
            end: const TravelArrow(),
            onTap: () => context.open('/travel/booking?id=${ticket.id}'),
          )
        else ...[
          if (what != null && !own) ...[
            BookBox(
              trip: p.id,
              what: what,
              verb: switch (way!) {
                TripWay.train => 'Find trains',
                TripWay.fly => 'Find flights',
                _ => 'Find buses',
              },
              apps: appsFor(p, what, back: true),
            ),
            const SizedBox(height: 12),
          ],
          TravelRow(
            key: const ValueKey('way_ticket'),
            leading: const TravelIcon(AppIcons.ticket, tone: TravelTone.leaf),
            title: 'I have my ticket',
            sub: 'Add it and the last day ends in time for it',
            end: const TravelArrow(),
            onTap: () =>
                context.open('/travel/add-booking?trip=${p.id}&next=1'),
          ),
          TravelRow(
            key: const ValueKey('way_home_own'),
            line: false,
            leading: TravelTick(own),
            title: 'No ticket needed',
            sub: 'Driving, or coming back with someone',
            onTap: () {
              AscentHaptics.selectionClick();
              ref
                  .read(tripCheckServiceProvider)
                  .choose(p.id, TripLeg.back, own ? null : LegChoice.own);
            },
          ),
        ],
      ],
    );
  }
}

PlacePick planPlace(TripPlan p) => PlacePick(
  name: p.row.place,
  about: p.row.region,
  photo: p.row.photo,
  lat: p.row.lat,
  lon: p.row.lon,
  india: p.india,
);

/// Stops joined by a dotted line.
class _Legs extends StatelessWidget {
  const _Legs(this.legs);
  final List<(IconData, String, String)> legs;
  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Column(
      children: [
        for (final (i, (icon, title, sub)) in legs.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    TravelIcon(icon, tone: TravelTone.sky),
                    if (i < legs.length - 1)
                      Expanded(
                        child: Container(
                          width: 3,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: p.river,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: travelHead(context, size: 18)),
                        const SizedBox(height: 2),
                        Text(sub, style: travelSmall(context)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ── Where to stay ─────────────────────────────────────────────────────────

class StayScreen extends ConsumerWidget {
  const StayScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanBuilder(
    id: id,
    builder: (context, p) {
      final rooms = p.bookings
          .where((b) => b.kind == BookingKind.stay && !b.cancelled)
          .toList();
      final own = p.row.ownStay;
      // Near the thing most people come for saves the most travel.
      final near = p.facts.heart;
      return PhotoStep(
        photo: near?.photo ?? p.row.photo,
        footer: TravelButton(
          'Done',
          key: const ValueKey('stay_next'),
          onTap: () => Navigator.of(context).maybePop(),
        ),
        children: [
          Text(
            rooms.isNotEmpty
                ? 'Your room is booked'
                : own
                ? 'You have a place to stay'
                : near == null
                ? 'Find a room in ${p.row.place}'
                : 'Stay near ${near.name}',
            style: travelTitle(context),
          ),
          const SizedBox(height: 8),
          Text(
            rooms.isNotEmpty
                ? 'Days are planned from here.'
                : own
                ? 'Home, a friend’s, an ashram or a tent. Nothing to book.'
                : near == null
                ? '${countOf(p.dayCount - 1, 'night')}, from ${planDay.format(p.start)}.'
                : 'It’s the heart of town, so more of your days are on foot.',
            style: travelBody(context),
          ),
          const SizedBox(height: 16),
          for (final b in rooms)
            TravelRow(
              leading: const TravelIcon(AppIcons.hotel, tone: TravelTone.leaf),
              title: b.headline,
              sub: bookingWhen(b),
              end: const TravelArrow(),
              onTap: () => context.open('/travel/booking?id=${b.id}'),
            ),
          if (rooms.isEmpty) ...[
            if (!own) ...[
              BookBox(
                trip: p.id,
                what: BookFor.stay,
                verb: 'Find a room',
                apps: appsFor(p, BookFor.stay),
              ),
              const SizedBox(height: 10),
              TravelRow(
                key: const ValueKey('stay_maps'),
                leading: const TravelIcon(
                  AppIcons.mapFold,
                  tone: TravelTone.sky,
                ),
                title: 'See rooms on Maps',
                sub: 'Ashrams and small guest houses show up here too',
                end: const TravelArrow(),
                onTap: () => openMaps(
                  context,
                  ref,
                  search:
                      'hotels near ${near == null ? '' : '${near.name}, '}${p.row.place}',
                ),
              ),
            ],
            TravelRow(
              key: const ValueKey('stay_own'),
              leading: TravelTick(own),
              title: 'I have my own place',
              sub: 'Home, ashram, friend, tent',
              onTap: () {
                AscentHaptics.selectionClick();
                ref.read(tripPlanServiceProvider).setOwnStay(p.id, !own);
              },
            ),
            TravelRow(
              key: const ValueKey('stay_have'),
              line: false,
              leading: const TravelIcon(AppIcons.ticket, tone: TravelTone.leaf),
              title: 'I’ve booked a room',
              sub: 'Add the voucher, message or just the name',
              end: const TravelArrow(),
              onTap: () => context.open(
                '/travel/add-booking?trip=${p.id}&next=1&kind=stay',
              ),
            ),
          ],
        ],
      );
    },
  );
}
