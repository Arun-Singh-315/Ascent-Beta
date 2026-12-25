import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/services/haptics.dart';
import '../../core/travel/booking_providers.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/trip_itinerary.dart';
import '../../core/travel/trip_resume.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import 'journey/trip_journey.dart';
import 'journey/trip_readiness.dart';
import 'travel_ui.dart';
import 'v2/travel_v2_widgets.dart';
import 'v2/trip_basics_v2_screen.dart';
import 'v2/trip_bookings_v2_screen.dart';
import 'visit_sheet.dart';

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

enum _HubTab { upcoming, past }

/// Screen 1 of 7 — Travel Hub (`/travel`):
/// - Pure, scalable trip list (compact `UP NEXT` card + hairline `LATER` rows;
///   year-grouped `Past` tab).
/// - Zero `Add ticket` or `Book in apps` buttons here — those live inside each
///   trip, where destination & dates already exist.
/// - With 0 trips: single big calm animated hero card (`Where to next?`) that
///   expands full-screen (~0.7s) straight into Screen 2 (`Basics`, `1 of 4`).
class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key});

  @override
  ConsumerState<TravelScreen> createState() => _TravelScreenState();
}

class _TravelScreenState extends ConsumerState<TravelScreen> {
  final _starter = TextEditingController();
  _HubTab _tab = _HubTab.upcoming;
  String? _launchingCity;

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
  void dispose() {
    _starter.dispose();
    super.dispose();
  }

  Future<void> _startPlanning(String raw) async {
    final city = raw.trim();
    if (city.isEmpty) return;
    AscentHaptics.lightImpact();
    FocusScope.of(context).unfocus();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _starter.clear();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TripBasicsV2Screen(initialName: city),
        ),
      );
      return;
    }
    setState(() => _launchingCity = city);
    await Future<void>.delayed(const Duration(milliseconds: 680));
    if (!mounted) return;
    _starter.clear();
    setState(() => _launchingCity = null);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripBasicsV2Screen(initialName: city),
      ),
    );
  }

  void _openPlaces(List<VisitRow> visits) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SavedPlacesScreen(visits: visits),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trips = ref.watch(tripsProvider).value;
    final visits = ref.watch(recentVisitsProvider).value;
    if (trips == null || visits == null) {
      return Scaffold(backgroundColor: p.page);
    }

    final now = DateTime.now();
    final upcoming = tripsInPlay(trips, now);
    final past = trips.where((t) => !upcoming.contains(t)).toList()
      ..sort(
        (a, b) => (b.trip.startDay ?? b.trip.createdAt).compareTo(
          a.trip.startDay ?? a.trip.createdAt,
        ),
      );
    final noTripsAtAll = upcoming.isEmpty && past.isEmpty;

    return PopScope(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (went, _) {
        if (!went) context.go(AscentTabs.home);
      },
      child: Scaffold(
        backgroundColor: p.page,
        body: Stack(
          children: [
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header: Back (when needed) + Travel + Places
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.s12,
                      AppSpace.s12,
                      AppSpace.s20,
                      AppSpace.s12,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).maybePop();
                            } else {
                              context.go(AscentTabs.home);
                            }
                          },
                          icon: Icon(AppIcons.arrowBack, color: p.ink),
                        ),
                        Expanded(
                          child: Text(
                            'Travel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.screenTitle.copyWith(
                              color: p.ink,
                              fontSize: 30,
                            ),
                          ),
                        ),
                        TravelV2Button(
                          visits.isEmpty
                              ? 'Places'
                              : 'Places (${visits.length})',
                          key: const ValueKey('travel_places_button'),
                          compact: true,
                          primary: false,
                          onTap: () => _openPlaces(visits),
                        ),
                      ],
                    ),
                  ),

                  if (!noTripsAtAll)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.s20,
                        0,
                        AppSpace.s20,
                        AppSpace.s12,
                      ),
                      child: AscentSegmentedControl<_HubTab>(
                        key: const ValueKey('travel_hub_tabs'),
                        selected: _tab,
                        onChanged: (next) => setState(() => _tab = next),
                        segments: [
                          AscentSegment(
                            value: _HubTab.upcoming,
                            label: 'Upcoming (${upcoming.length})',
                          ),
                          AscentSegment(
                            value: _HubTab.past,
                            label: 'Past (${past.length})',
                          ),
                        ],
                      ),
                    ),

                  Expanded(
                    child: noTripsAtAll
                        ? _FirstTripHeroCard(
                            controller: _starter,
                            onStart: _startPlanning,
                          )
                        : _tab == _HubTab.upcoming
                        ? upcoming.isEmpty
                              ? _FirstTripHeroCard(
                                  controller: _starter,
                                  headline: 'Where to next?',
                                  subtitle:
                                      'Start with a city. We\'ll turn it into one calm, step-by-step plan.',
                                  onStart: _startPlanning,
                                  footerLinkLabel:
                                      'See ${past.length} past ${past.length == 1 ? 'trip' : 'trips'} ›',
                                  onFooterLink: () =>
                                      setState(() => _tab = _HubTab.past),
                                )
                              : _UpcomingList(
                                  upcoming: upcoming,
                                  starter: _starter,
                                  onStart: _startPlanning,
                                )
                        : _PastList(
                            past: past,
                            nextTrip: upcoming.firstOrNull,
                            onJumpUpcoming: () =>
                                setState(() => _tab = _HubTab.upcoming),
                          ),
                  ),
                ],
              ),
            ),
            if (_launchingCity != null)
              Positioned.fill(
                child: _ExpandLaunchOverlay(city: _launchingCity!),
              ),
          ],
        ),
      ),
    );
  }
}

class _UpcomingList extends ConsumerWidget {
  const _UpcomingList({
    required this.upcoming,
    required this.starter,
    required this.onStart,
  });

  final List<TripView> upcoming;
  final TextEditingController starter;
  final ValueChanged<String> onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final lead = upcoming.first;
    final later = upcoming.skip(1).toList();

    return ListView(
      key: const ValueKey('travel_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        2,
        AppSpace.s20,
        AppSpace.s24,
      ),
      children: [
        _InlineStarterBar(controller: starter, onStart: onStart),
        const SizedBox(height: 16),
        const TravelV2SectionLabel('Up next'),
        _UpNextCard(trip: lead),
        if (later.isNotEmpty) ...[
          const SizedBox(height: 18),
          TravelV2SectionLabel(
            'Later (${later.length})',
            trailing: 'Soonest first',
          ),
          TravelV2Card(
            child: Column(
              children: [
                for (final (i, t) in later.indexed) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  _CompactTripRow(trip: t),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 22),
        Text(
          'Shared ticket PDFs/SMS auto-open the right trip.',
          textAlign: TextAlign.center,
          style: AscentTextStyles.meta.copyWith(color: p.soft, fontSize: 12),
        ),
      ],
    );
  }
}

class _InlineStarterBar extends StatelessWidget {
  const _InlineStarterBar({required this.controller, required this.onStart});
  final TextEditingController controller;
  final ValueChanged<String> onStart;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelV2Card(
      padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
      radius: 16,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('travel_starter_input'),
              controller: controller,
              textInputAction: TextInputAction.go,
              textCapitalization: TextCapitalization.words,
              onSubmitted: onStart,
              style: AscentTextStyles.body.copyWith(color: p.ink, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Where to next? e.g. Jaipur',
                hintStyle: TextStyle(color: p.soft, fontSize: 13.5),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                fillColor: Colors.transparent,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 6),
          TravelV2Button(
            'Plan ›',
            key: const ValueKey('travel_starter_submit'),
            compact: true,
            onTap: () => onStart(controller.text),
          ),
        ],
      ),
    );
  }
}

class _UpNextCard extends ConsumerWidget {
  const _UpNextCard({required this.trip});
  final TripView trip;

  String _countdown(TripView t) {
    final start = t.trip.startDay;
    if (start == null) return 'Draft';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = DateTime(
      start.year,
      start.month,
      start.day,
    ).difference(today).inDays;
    if (diff <= 0) return 'Live';
    return '${diff}d left';
  }

  String _dateRange(TripView t) {
    final s = t.trip.startDay;
    final e = t.trip.endDay;
    if (s == null) return 'Dates flexible';
    if (e == null || e == s) return DateFormat('d MMM').format(s);
    return s.month == e.month
        ? '${s.day}–${DateFormat('d MMM').format(e)}'
        : '${DateFormat('d MMM').format(s)} – ${DateFormat('d MMM').format(e)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final t = context.tokens;
    final journey = ref.watch(tripJourneyProvider(trip.id));
    final bookings = ref.watch(tripBookingsProvider(trip.id)).value ?? const [];
    final bStatus = TripBookingStatus.of(trip, bookings);
    final itinerary = ref.watch(tripItineraryProvider(trip.id));
    final itStats = itinerary.readiness(bookings);
    final readiness = journey == null ? null : computeTripReadiness(journey);
    final done = readiness == null
        ? 0
        : readiness.stagesDone.values.where((v) => v).length;
    final nextLabel = itinerary.isMultiCity
        ? (itStats.allReady && bStatus.missingPdf.isEmpty
              ? (done < 4 ? 'Finish Days & Checklist' : 'All set · Open')
              : itinerary.readinessLine(bookings))
        : !bStatus.allBooked
        ? bStatus.pendingSummaryLine()
        : done < 4
        ? 'Finish Days & Checklist'
        : 'All set · Open';
    final party = trip.people.length <= 1
        ? 'Just you'
        : '${trip.people.length} people';

    final isLive = _countdown(trip) == 'Live';
    final resume = resolveTripResume(
      trip: trip,
      bookings: bookings,
      itinerary: itinerary,
      isLive: isLive,
    );

    return TravelV2Card(
      child: InkWell(
        key: ValueKey('trip_up_next_${trip.id}'),
        onTap: () => context.open(resume.route),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 74, minHeight: 82),
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: t.action,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.bottomLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      trip.trip.name.characters.first.toUpperCase(),
                      maxLines: 1,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.onAction.withValues(alpha: .72),
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _countdown(trip),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.onAction,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            trip.trip.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.cardTitle.copyWith(
                              color: p.ink,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '$done / 4 done',
                          style: AscentTextStyles.meta.copyWith(
                            color: p.leafInk,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_dateRange(trip)} · $party',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (done / 4).clamp(0.05, 1.0),
                        minHeight: 4,
                        backgroundColor: p.line,
                        valueColor: AlwaysStoppedAnimation(p.leaf),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            nextLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: bStatus.allBooked ? p.ink : p.honeyInk,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          'Open ›',
                          style: AscentTextStyles.meta.copyWith(
                            color: p.soft,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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

class _CompactTripRow extends ConsumerWidget {
  const _CompactTripRow({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final journey = ref.watch(tripJourneyProvider(trip.id));
    final readiness = journey == null ? null : computeTripReadiness(journey);
    final done = readiness == null
        ? 0
        : readiness.stagesDone.values.where((v) => v).length;
    final s = trip.trip.startDay;
    final e = trip.trip.endDay;
    final daysLeft = s == null
        ? 'Draft'
        : '${DateTime(s.year, s.month, s.day).difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays.clamp(0, 999)}d';
    final dates = s == null
        ? 'Dates flexible'
        : e == null || e == s
        ? DateFormat('d MMM').format(s)
        : '${DateFormat('d MMM').format(s)} – ${DateFormat('d MMM').format(e)}';
    final party = trip.people.length <= 1
        ? 'Just you'
        : '${trip.people.length} people';

    return InkWell(
      key: ValueKey('trip_row_${trip.id}'),
      onTap: () {
        final b = ref.read(tripBookingsProvider(trip.id)).value ?? const [];
        final it = ref.read(tripItineraryProvider(trip.id));
        final resume = resolveTripResume(
          trip: trip,
          bookings: b,
          itinerary: it,
        );
        context.open(resume.route);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: TravelV2Avatar.colorFor(
                  context,
                  TravelV2Avatar.pickIndex(trip.id),
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                trip.trip.name.characters.first.toUpperCase(),
                style: AscentTextStyles.cardTitle.copyWith(
                  color: p.card,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trip.trip.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$dates · $party',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: done >= 3 ? p.leaf : p.line),
                  ),
                  child: Text(
                    '$done / 4',
                    style: AscentTextStyles.meta.copyWith(
                      color: done >= 3 ? p.leafInk : p.soft,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  daysLeft,
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PastList extends StatelessWidget {
  const _PastList({
    required this.past,
    required this.nextTrip,
    required this.onJumpUpcoming,
  });

  final List<TripView> past;
  final TripView? nextTrip;
  final VoidCallback onJumpUpcoming;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    if (past.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpace.s20),
        children: [
          TravelV2Card(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(AppIcons.place, size: 28, color: p.soft),
                const SizedBox(height: 12),
                Text(
                  'No finished trips yet',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Trips move here automatically after their last day with your bills, PDFs and report card.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontSize: 13,
                  ),
                ),
                if (nextTrip != null) ...[
                  const SizedBox(height: 16),
                  TravelV2Button(
                    'View ${nextTrip!.trip.name} ›',
                    compact: true,
                    primary: false,
                    onTap: onJumpUpcoming,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final byYear = <int, List<TripView>>{};
    for (final t in past) {
      final y = (t.trip.startDay ?? t.trip.createdAt).year;
      (byYear[y] ??= []).add(t);
    }
    final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));

    return ListView(
      key: const ValueKey('travel_past_list'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        4,
        AppSpace.s20,
        AppSpace.s24,
      ),
      children: [
        for (final y in years) ...[
          TravelV2SectionLabel(
            '$y',
            trailing:
                '${byYear[y]!.length} ${byYear[y]!.length == 1 ? 'trip' : 'trips'}',
          ),
          TravelV2Card(
            child: Column(
              children: [
                for (final (i, t) in byYear[y]!.indexed) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  InkWell(
                    onTap: () => context.open('/travel/trip?id=${t.id}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: TravelV2Avatar.colorFor(
                                context,
                                TravelV2Avatar.pickIndex(t.id),
                              ),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              t.trip.name.characters.first.toUpperCase(),
                              style: AscentTextStyles.cardTitle.copyWith(
                                color: p.card,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.trip.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.listRowTitle.copyWith(
                                    color: p.ink,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  [
                                    if (t.trip.startDay != null)
                                      DateFormat(
                                        'MMM',
                                      ).format(t.trip.startDay!),
                                    if (t.people.length > 1)
                                      '${t.people.length} people'
                                    else
                                      'Just you',
                                  ].join(' · '),
                                  style: AscentTextStyles.meta.copyWith(
                                    color: p.soft,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                t.total > 0 ? rupees(t.total) : 'Recap',
                                style: AscentTextStyles.meta.copyWith(
                                  color: p.ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                'Recap ›',
                                style: AscentTextStyles.meta.copyWith(
                                  color: p.soft,
                                  fontSize: 11.2,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          'Tap any past trip for bills, PDFs & report card.',
          textAlign: TextAlign.center,
          style: AscentTextStyles.meta.copyWith(color: p.soft, fontSize: 12),
        ),
      ],
    );
  }
}

/// Big calm animated hero card shown when there are 0 trips (or 0 upcoming).
/// Single entry point: one big city input + one `Start planning ›` button.
class _FirstTripHeroCard extends StatefulWidget {
  const _FirstTripHeroCard({
    required this.controller,
    required this.onStart,
    this.headline = 'Let\'s plan your\nfirst trip',
    this.subtitle =
        'Start with a city. We\'ll turn it into one calm, step-by-step plan — the Ascent way.',
    this.footerLinkLabel,
    this.onFooterLink,
  });

  final TextEditingController controller;
  final ValueChanged<String> onStart;
  final String headline;
  final String subtitle;
  final String? footerLinkLabel;
  final VoidCallback? onFooterLink;

  @override
  State<_FirstTripHeroCard> createState() => _FirstTripHeroCardState();
}

class _FirstTripHeroCardState extends State<_FirstTripHeroCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.stop();
    } else if (!_anim.isAnimating) {
      _anim.repeat();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = context.travel;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        4,
        AppSpace.s20,
        AppSpace.s20,
      ),
      child: Container(
        key: const ValueKey('travel_empty_hero_card'),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: p.line),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _anim,
              builder: (_, _) => CustomPaint(
                painter: _RouteDriftPainter(
                  progress: _anim.value,
                  ringColor: p.line,
                  arcColor: t.action,
                  dotColor: p.leaf,
                ),
              ),
            ),
            SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 420),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.page.withValues(alpha: .82),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: p.leaf.withValues(alpha: .35),
                        ),
                      ),
                      child: Text(
                        'ASCENT TRAVEL',
                        style: AscentTextStyles.eyebrow.copyWith(
                          fontSize: 10.5,
                          letterSpacing: 1.4,
                          color: p.leafInk,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.headline,
                      textAlign: TextAlign.center,
                      style: AscentTextStyles.screenTitle.copyWith(
                        color: p.ink,
                        fontSize: 31,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 270),
                      child: Text(
                        widget.subtitle,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.body.copyWith(
                          color: p.soft,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      height: 58,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(
                        color: p.page,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.line, width: 1.4),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: p.leaf,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              key: const ValueKey('travel_empty_city_input'),
                              controller: widget.controller,
                              textInputAction: TextInputAction.go,
                              textCapitalization: TextCapitalization.words,
                              onSubmitted: widget.onStart,
                              style: AscentTextStyles.cardTitle.copyWith(
                                color: p.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Where to next? e.g. Delhi',
                                hintStyle: TextStyle(
                                  color: p.soft,
                                  fontWeight: FontWeight.w500,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                errorBorder: InputBorder.none,
                                focusedErrorBorder: InputBorder.none,
                                filled: false,
                                fillColor: Colors.transparent,
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    TravelV2Button(
                      'Start planning ›',
                      key: const ValueKey('travel_empty_start_btn'),
                      accentLeaf: true,
                      onTap: () => widget.onStart(widget.controller.text),
                    ),
                    const SizedBox(height: 20),
                    if (widget.footerLinkLabel != null &&
                        widget.onFooterLink != null)
                      TextButton(
                        onPressed: widget.onFooterLink,
                        child: Text(
                          widget.footerLinkLabel!,
                          style: AscentTextStyles.meta.copyWith(
                            color: p.soft,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      Text(
                        'Dates, tickets, places & bills open inside your trip.',
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteDriftPainter extends CustomPainter {
  const _RouteDriftPainter({
    required this.progress,
    required this.ringColor,
    required this.arcColor,
    required this.dotColor,
  });

  final double progress;
  final Color ringColor;
  final Color arcColor;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.34;
    final pulse = 1.0 + math.sin(progress * math.pi * 2) * 0.04;

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final (r, a) in [(90.0, .42), (145.0, .32), (210.0, .22)]) {
      canvas.drawCircle(
        Offset(cx, cy),
        r * pulse,
        ringPaint..color = ringColor.withValues(alpha: a),
      );
    }

    final path = Path()
      ..moveTo(-16, size.height * 0.80)
      ..cubicTo(
        size.width * 0.06,
        size.height * 0.56,
        size.width * 0.08,
        size.height * 0.24,
        size.width * 0.35,
        size.height * 0.16,
      )
      ..quadraticBezierTo(
        size.width * 0.62,
        size.height * 0.08,
        size.width * 0.84,
        size.height * 0.13,
      );

    final dashPaint = Paint()
      ..color = arcColor.withValues(alpha: .22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (final metric in path.computeMetrics()) {
      const dash = 6.0;
      const gap = 8.0;
      var d = (progress * 140) % (dash + gap);
      while (d < metric.length) {
        final end = math.min(d + dash, metric.length);
        canvas.drawPath(metric.extractPath(d, end), dashPaint);
        d += dash + gap;
      }
      final pinPos = metric.getTangentForOffset(metric.length * 0.96)?.position;
      if (pinPos != null) {
        canvas.drawCircle(
          pinPos,
          12 * pulse,
          Paint()..color = dotColor.withValues(alpha: .14),
        );
        canvas.drawCircle(
          pinPos,
          4.5,
          Paint()..color = dotColor.withValues(alpha: .72),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RouteDriftPainter old) => old.progress != progress;
}

/// Full-screen expand & route-draw transition shown for ~680ms when tapping
/// `Start planning ›` on Screen 1.
class _ExpandLaunchOverlay extends StatefulWidget {
  const _ExpandLaunchOverlay({required this.city});
  final String city;

  @override
  State<_ExpandLaunchOverlay> createState() => _ExpandLaunchOverlayState();
}

class _ExpandLaunchOverlayState extends State<_ExpandLaunchOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = context.travel;

    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final v = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Scaffold(
            backgroundColor: t.raised,
            body: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _RouteDriftPainter(
                    progress: v,
                    ringColor: t.separator,
                    arcColor: p.leaf,
                    dotColor: p.leaf,
                  ),
                ),
                Center(
                  child: Transform.scale(
                    scale: 0.92 + 0.08 * v,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: p.leaf.withValues(alpha: .7),
                              ),
                              color: p.leaf.withValues(alpha: .12),
                            ),
                            child: Icon(
                              AppIcons.place,
                              size: 26,
                              color: p.leafInk,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'BUILDING YOUR PLAN',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: p.leafInk,
                              letterSpacing: 1.5,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            widget.city,
                            textAlign: TextAlign.center,
                            style: AscentTextStyles.screenTitle.copyWith(
                              color: t.label,
                              fontSize: 40,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Opening your trip — let\'s lock the basics first.',
                            textAlign: TextAlign.center,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 22),
                          SizedBox(
                            width: 160,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: v,
                                minHeight: 3,
                                backgroundColor: t.separator,
                                valueColor: AlwaysStoppedAnimation(p.leaf),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full-page Saved Places list opened from `/travel`'s top-right `Places` button
/// (keeps every existing saved visit accessible without crowding `/travel`).
class _SavedPlacesScreen extends StatelessWidget {
  const _SavedPlacesScreen({required this.visits});
  final List<VisitRow> visits;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            const TravelV2TopBar(
              backLabel: 'Travel',
              centerLabel: 'Saved places',
            ),
            Expanded(
              child: visits.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          'Places you visit on trips appear here automatically.',
                          textAlign: TextAlign.center,
                          style: AscentTextStyles.body.copyWith(color: p.soft),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpace.s20),
                      itemCount: visits.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final v = visits[i];
                        return TravelV2Card(
                          child: InkWell(
                            onTap: () => showVisitSheet(context, v.id),
                            child: Padding(
                              padding: const EdgeInsets.all(13),
                              child: Row(
                                children: [
                                  Icon(
                                    AppIcons.place,
                                    size: 18,
                                    color: p.leafInk,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          v.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.listRowTitle
                                              .copyWith(
                                                color: p.ink,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                        Text(
                                          [
                                            if (v.area != null &&
                                                v.area!.isNotEmpty)
                                              v.area!,
                                            humanWhen(v.at),
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.meta.copyWith(
                                            color: p.soft,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    AppIcons.chevronRight,
                                    size: 18,
                                    color: p.soft,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
