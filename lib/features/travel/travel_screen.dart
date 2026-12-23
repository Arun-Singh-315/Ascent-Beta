import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'booking/ticket_found.dart';
import 'booking/travel_look.dart';
import 'journey/readiness_bar.dart';
import 'journey/trip_journey.dart';
import 'journey/trip_overview.dart';
import 'journey/trip_readiness.dart';
import 'live/now_panel.dart';
import 'plan/plan_look.dart';
import 'plan/search_screen.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'visit_sheet.dart';

/// Travel opens on your trip: its photo, the one thing to do next, all seven
/// steps from the first idea to the report with their real details, and the
/// days. With several trips ahead a chip switches between them. With none it
/// asks "Where to next?" and shows how a trip goes. Below: other trips and
/// every place you've been.
///
/// Opening it switches the Travel feature on, so its Home card can appear.
class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key});

  @override
  ConsumerState<TravelScreen> createState() => _TravelScreenState();
}

enum _TravelHubTab { trips, places, past }

class _TravelScreenState extends ConsumerState<TravelScreen> {
  /// Scrolled far enough that words would run under the clock.
  final _under = ValueNotifier(false);

  /// The trip picked from the chips; else the one on now or the nearest.
  String? _picked;
  bool _allPlaces = false;
  _TravelHubTab _tab = _TravelHubTab.trips;

  @override
  void dispose() {
    _under.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final features = ref.read(unlockedFeaturesProvider);
      if (!features.contains(AscentFeature.travel)) {
        ref
            .read(unlockedFeaturesProvider.notifier)
            .unlock(AscentFeature.travel)
            .ignore();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trips = ref.watch(tripsProvider).value;
    final visits = ref.watch(recentVisitsProvider).value;
    if (trips == null || visits == null) {
      return Scaffold(backgroundColor: p.page);
    }
    final current = tripsInPlay(trips, DateTime.now());
    final lead =
        current.where((t) => t.id == _picked).firstOrNull ??
        current.firstOrNull;
    final past = trips.where((t) => !current.contains(t)).toList();
    final days = _byDay(visits);
    final journey = lead == null
        ? null
        : ref.watch(tripJourneyProvider(lead.id));
    final near = lead == null ? null : tripNeighbour(lead, current);
    void pick(String id) => setState(() => _picked = id);
    Widget pad(Widget child) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.s20),
      sliver: child,
    );
    Widget box(Widget child) => pad(SliverToBoxAdapter(child: child));
    // After planning nothing is behind this page; Back then means Home.
    return PopScope(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (went, _) {
        if (!went) context.go(AscentTabs.home);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: p.page,
          body: Stack(
            children: [
              NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) {
                  if (n.metrics.axis == Axis.vertical) {
                    _under.value = n.metrics.pixels > 90;
                  }
                  return false;
                },
                child: CustomScrollView(
                  key: const ValueKey('travel_scroll'),
                  physics: const ClampingScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: _Hero(trip: lead, journey: journey),
                    ),
                    // Clean 3-tab hub (Trips | Places | Past) replaces the 12-section dump.
                    box(
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpace.s16),
                        child: AscentSegmentedControl<_TravelHubTab>(
                          key: const ValueKey('travel_hub_tabs'),
                          selected: _tab,
                          onChanged: (next) => setState(() => _tab = next),
                          segments: [
                            const AscentSegment(
                              value: _TravelHubTab.trips,
                              label: 'Trips',
                            ),
                            AscentSegment(
                              value: _TravelHubTab.places,
                              label: visits.isEmpty
                                  ? 'Places'
                                  : 'Places (${visits.length})',
                            ),
                            AscentSegment(
                              value: _TravelHubTab.past,
                              label: past.isEmpty
                                  ? 'Past'
                                  : 'Past (${past.length})',
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_tab == _TravelHubTab.trips) ...[
                      if (current.length > 1)
                        SliverToBoxAdapter(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(
                              AppSpace.s20,
                              AppSpace.s16,
                              AppSpace.s20,
                              0,
                            ),
                            child: Row(
                              children: [
                                for (final (i, t) in current.indexed) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  TravelChip(
                                    t.trip.name,
                                    key: ValueKey('trip_${t.id}'),
                                    on: t.id == lead!.id,
                                    onTap: () => pick(t.id),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (lead != null && journey != null) ...[
                        box(
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.s16),
                            child: TripReadinessBar(
                              readiness: computeTripReadiness(journey),
                              onAddTicket: () => context.open(
                                '/travel/add-booking?trip=${lead.id}',
                              ),
                              onOpenChecklist: () => context.open(
                                '/travel/plan/lists?id=${lead.id}',
                              ),
                              onStageTap: (stage) => switch (stage) {
                                TravelStage.basics => showTripSheet(
                                  context,
                                  editing: lead,
                                ),
                                TravelStage.book => context.open(
                                  '/travel/plan/way?id=${lead.id}',
                                ),
                                TravelStage.days => context.open(
                                  '/travel/plan/places?id=${lead.id}',
                                ),
                                TravelStage.ready => context.open(
                                  '/travel/plan/ready?id=${lead.id}',
                                ),
                              },
                            ),
                          ),
                        ),
                        box(
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.s12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TravelButton(
                                    'Book in apps',
                                    key: const ValueKey('travel_book_apps'),
                                    icon: AppIcons.openInNew,
                                    look: TravelButtonLook.plain,
                                    onTap: () => showTravelAppsSheet(
                                      context,
                                      place: lead.trip.name,
                                      start: lead.trip.startDay,
                                      end: lead.trip.endDay,
                                      people: lead.people.length,
                                      plan: journey.plan,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TravelButton(
                                    'Add ticket',
                                    key: const ValueKey('travel_add_ticket'),
                                    icon: AppIcons.ticket,
                                    look: TravelButtonLook.plain,
                                    onTap: () => context.open(
                                      '/travel/add-booking?trip=${lead.id}',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        box(
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.s16),
                            child: journey.need == TripNeed.live
                                ? _OnNow(trip: lead)
                                : TripNextCard(journey),
                          ),
                        ),
                        if (near != null)
                          box(
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpace.s12),
                              child: TripNeighbourNote(
                                lead,
                                near,
                                onTap: () => pick(near.trip.id),
                              ),
                            ),
                          ),
                      ],
                      box(const TicketFoundCard(invite: true)),
                      box(NextBookingCard(withinDays: 2, tripId: lead?.id)),
                      if (lead != null && journey != null) ...[
                        box(const SizedBox(height: 12)),
                        box(const Divider(height: 1)),
                        box(TripMoneyRow(lead)),
                        const _Section('Plan another'),
                      ] else if (lead == null) ...[
                        box(
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.s12),
                            child: TravelButton(
                              'Book in apps (Trains, Flights, BookMyShow)',
                              key: const ValueKey('travel_book_apps'),
                              icon: AppIcons.openInNew,
                              look: TravelButtonLook.plain,
                              onTap: () =>
                                  showTravelAppsSheet(context, place: ''),
                            ),
                          ),
                        ),
                        const _Section('How a trip goes'),
                        box(const HowTripsGo()),
                      ],
                      if (lead != null)
                        box(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _Search('Type any place', onPage: true),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final w in _ways(context))
                                    TravelChip(
                                      w.label,
                                      key: ValueKey(w.key),
                                      onTap: w.onTap,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (_tab == _TravelHubTab.past) ...[
                      if (past.isEmpty)
                        box(
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpace.s24,
                            ),
                            child: Text(
                              'Finished trips and their story recaps appear here.',
                              style: travelSmall(context),
                            ),
                          ),
                        )
                      else ...[
                        _Section(
                          'Past trips',
                          action: TravelChip(
                            'Passport',
                            key: const ValueKey('travel_passport'),
                            icon: AppIcons.photoLibrary,
                            onTap: () => context.open('/travel/plan/passport'),
                          ),
                        ),
                        pad(
                          SliverList.builder(
                            itemCount: past.length,
                            itemBuilder: (_, i) => _TripRow(
                              key: ValueKey('trip_${past[i].id}'),
                              trip: past[i],
                            ),
                          ),
                        ),
                      ],
                    ],
                    if (_tab == _TravelHubTab.places) ...[
                      _Section(
                        'Places you’ve been',
                        action: TravelRoundButton(
                          key: const ValueKey('travel_add_place'),
                          icon: AppIcons.addLocationAlt,
                          label: 'Add a place',
                          onTap: () => showAddPlaceSheet(context),
                        ),
                      ),
                      if (visits.isEmpty)
                        box(
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpace.s24,
                            ),
                            child: Text(
                              'Places you visit or add appear here grouped by day.',
                              style: travelSmall(context),
                            ),
                          ),
                        )
                      else if (_allPlaces)
                        for (final (day, list) in days) ...[
                          box(
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 10,
                                bottom: 2,
                              ),
                              child: Text(day, style: travelSmall(context)),
                            ),
                          ),
                          pad(
                            SliverList.builder(
                              itemCount: list.length,
                              itemBuilder: (_, i) => VisitRowTile(
                                key: ValueKey('visit_${list[i].first.id}'),
                                visit: list[i].first,
                                repeats: list[i].skip(1).toList(),
                              ),
                            ),
                          ),
                        ]
                      else ...[
                        pad(
                          SliverList.list(
                            children: [
                              for (final g in days.expand((d) => d.$2).take(6))
                                VisitRowTile(
                                  key: ValueKey('visit_${g.first.id}'),
                                  visit: g.first,
                                  repeats: g.skip(1).toList(),
                                ),
                            ],
                          ),
                        ),
                        if (days.expand((d) => d.$2).length > 6)
                          box(
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: TravelChip(
                                  'Show all ${days.expand((d) => d.$2).length}',
                                  key: const ValueKey('travel_all_places'),
                                  onTap: () =>
                                      setState(() => _allPlaces = true),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height:
                            AppSpace.s40 + MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  ],
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _under,
                builder: (context, on, _) => AnimatedOpacity(
                  opacity: on ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: ColoredBox(
                    color: TravelPalette.dark.page,
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).top,
                      width: double.infinity,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Visits grouped by day ("Today", "Yesterday", "Fri 27 Nov"), newest
/// first.
/// Visits by day; repeat visits to the same place on one day become one
/// row (newest first), so "home" twice a day doesn't read as a duplicate.
List<(String, List<List<VisitRow>>)> _byDay(List<VisitRow> visits) {
  final out = <String, List<VisitRow>>{};
  for (final v in visits) {
    (out[humanDay(v.at)] ??= []).add(v);
  }
  return [for (final e in out.entries) (e.key, groupRepeatVisits(e.value))];
}

/// Groups visits with the same name and area, keeping first-seen order.
@visibleForTesting
List<List<VisitRow>> groupRepeatVisits(List<VisitRow> visits) {
  final groups = <String, List<VisitRow>>{};
  String key(VisitRow v) =>
      '${v.name.trim().toLowerCase()}|${(v.area ?? '').trim().toLowerCase()}';
  for (final v in visits) {
    (groups[key(v)] ??= []).add(v);
  }
  return [
    for (final g in groups.values) [...g]..sort((a, b) => b.at.compareTo(a.at)),
  ];
}

class _Section extends StatelessWidget {
  const _Section(this.text, {this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s28,
        AppSpace.s20,
        AppSpace.s8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: travelHead(context, size: 22)),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// Ways to begin, besides typing a place.
List<({String key, String label, VoidCallback onTap})> _ways(
  BuildContext context,
) => [
  (
    key: 'travel_weekend',
    label: 'This weekend',
    onTap: () => context.open('/travel/plan?weekend=1'),
  ),
  (
    key: 'travel_near',
    label: 'Near me',
    onTap: () => context.open('/travel/plan?near=1'),
  ),
  (
    key: 'travel_add_ticket',
    label: 'I’ve already booked',
    onTap: () => context.open('/travel/add-booking'),
  ),
  (
    key: 'travel_new_trip',
    label: 'Just name a trip',
    onTap: () => showTripSheet(context),
  ),
];

class _Search extends StatelessWidget {
  const _Search(this.hint, {this.onPage = false});
  final String hint;

  /// On the white page it needs an edge of its own.
  final bool onPage;

  @override
  Widget build(BuildContext context) {
    final box = PlaceBox(
      key: const ValueKey('travel_search'),
      onTap: () => context.open('/travel/plan'),
      onGo: () => context.open('/travel/plan'),
      child: Text(
        hint,
        style: AscentTextStyles.row.copyWith(
          color: context.travel.soft,
          fontSize: 18,
        ),
      ),
    );
    return onPage
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: context.travel.line),
              borderRadius: BorderRadius.circular(32),
            ),
            child: box,
          )
        : box;
  }
}

/// The photo at the top: your trip, or with none ahead, where to go.
class _Hero extends StatelessWidget {
  const _Hero({required this.trip, required this.journey});
  final TripView? trip;
  final TripJourney? journey;

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final top = MediaQuery.paddingOf(context).top;
    final height = MediaQuery.sizeOf(context).height * (t == null ? .62 : .42);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        children: [
          Positioned.fill(
            child: t == null
                ? const InvitePhoto()
                : PlacePhoto(journey?.plan?.row.photo, full: true),
          ),
          const Positioned.fill(child: PhotoShade(low: .85)),
          if (t != null)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('travel_open_trip'),
                  onTap: () => context.open('/travel/trip?id=${t.id}'),
                ),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: Padding(
              padding: EdgeInsets.fromLTRB(8, top, 8, 0),
              child: Row(
                children: [
                  TravelRoundButton(
                    icon: AppIcons.arrowBack,
                    label: 'Back',
                    onPhoto: true,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  // On a trip it is one of the two main buttons instead.
                  if (t == null || !t.isLive(DateTime.now()))
                    PhotoGlass(
                      key: const ValueKey('travel_here'),
                      onTap: () => showHereSheet(context),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            AppIcons.myLocation,
                            size: 19,
                            color: TravelPalette.onPhoto,
                          ),
                          const SizedBox(width: 8),
                          Text('I’m here', style: onPhotoSmall(context)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Padding keeps the words clear of the buttons when text is large.
          IgnorePointer(
            ignoring: t != null,
            child: Container(
              constraints: BoxConstraints(minHeight: height),
              alignment: Alignment.bottomLeft,
              padding: EdgeInsets.fromLTRB(
                AppSpace.s20,
                top + 72,
                AppSpace.s20,
                AppSpace.s20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: t == null ? _ask(context) : _trip(context, t),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _ask(BuildContext context) => [
    Semantics(
      header: true,
      child: Text(
        'Where\nto next?',
        style: onPhotoTitle(
          context,
          math.min(46, MediaQuery.sizeOf(context).width * .125),
        ).copyWith(height: 1.04),
      ),
    ),
    const SizedBox(height: 10),
    Text(
      'A town, a temple, a beach, or a whole line like “Goa with Neha next Friday”.',
      style: onPhotoBody(context),
    ),
    const SizedBox(height: 18),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final w in _ways(context))
          _HeroChip(w.label, key: ValueKey(w.key), onTap: w.onTap),
      ],
    ),
    const SizedBox(height: 14),
    const _Search('Type any place'),
  ];

  List<Widget> _trip(BuildContext context, TripView t) => [
    Text(tripWhen(t, DateTime.now()), style: onPhotoBody(context)),
    Semantics(
      header: true,
      button: true,
      child: Text(t.trip.name, style: onPhotoTitle(context, 38)),
    ),
    const SizedBox(height: 2),
    Text(
      [?tripDates(t.trip.startDay, t.trip.endDay), tripParty(t)].join(' · '),
      style: onPhotoSmall(context),
    ),
    if (journey case final j?) ...[const SizedBox(height: 14), JourneyBars(j)],
  ];
}

/// On the trip: what is happening this minute, and the two things done most.
class _OnNow extends StatelessWidget {
  const _OnNow({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NowPanel(trip: trip),
      const SizedBox(height: 14),
      TravelButtons([
        TravelButton(
          'I’m here',
          key: const ValueKey('travel_here'),
          icon: AppIcons.myLocation,
          look: TravelButtonLook.honey,
          onTap: () => showHereSheet(context),
        ),
        TravelButton(
          'Add bill',
          key: const ValueKey('travel_add_bill'),
          icon: AppIcons.receiptLong,
          look: TravelButtonLook.honey,
          onTap: () => showBillSheet(context, tripId: trip.id),
        ),
      ]),
    ],
  );
}

class _HeroChip extends StatelessWidget {
  const _HeroChip(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PhotoGlass(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
    child: Text(
      label,
      style: AscentTextStyles.label.copyWith(
        color: TravelPalette.onPhoto,
        fontSize: 14.5,
      ),
    ),
  );
}

class _TripRow extends StatelessWidget {
  const _TripRow({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM');
    final s = trip.trip.startDay;
    final e = trip.trip.endDay;
    final when = s == null
        ? null
        : e == null || e == s
        ? fmt.format(s)
        : '${fmt.format(s)} to ${fmt.format(e)}';
    return TravelRow(
      leading: const TravelIcon(AppIcons.luggage, tone: TravelTone.honey),
      title: trip.trip.name,
      sub: [
        ?when,
        if (trip.people.length > 1) '${trip.people.length} people',
        if (trip.visits.isNotEmpty)
          '${trip.visits.length} ${trip.visits.length == 1 ? 'place' : 'places'}',
        if (trip.total > 0) rupees(trip.total),
      ].join(' · '),
      end: const TravelArrow(),
      onTap: () => context.open('/travel/trip?id=${trip.id}'),
    );
  }
}

/// One visit in a list: icon, name, area and when.
class VisitRowTile extends StatelessWidget {
  const VisitRowTile({
    super.key,
    required this.visit,
    this.trailing,
    this.repeats = const [],
    this.line = true,
  });
  final bool line;
  final VisitRow visit;
  final String? trailing;

  /// Earlier visits to the same place on the same day.
  final List<VisitRow> repeats;

  @override
  Widget build(BuildContext context) {
    final times = DateFormat('h:mm a');
    return TravelRow(
      line: line,
      leading: VisitTile(kind: visit.kind, size: 42),
      title: visit.name,
      sub: [
        ?visit.area,
        if (repeats.isEmpty)
          humanWhen(visit.at)
        else
          '${repeats.length + 1} visits · '
              '${[visit, ...repeats].reversed.map((v) => times.format(v.at)).join(', ')}',
      ].join(' · '),
      end: trailing == null
          ? const TravelArrow()
          : Text(trailing!, style: travelStrong(context)),
      onTap: () => showVisitSheet(context, visit.id),
    );
  }
}
