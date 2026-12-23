import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/app_navigation.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/services/haptics.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_split.dart';
import '../../core/travel/travel_story.dart';
import '../../core/travel/trip_checks.dart';
import '../../core/travel/trip_follow.dart';
import '../../core/travel/trip_plan_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'bill_sheet.dart';
import 'booking/travel_look.dart';
import 'journey/readiness_bar.dart';
import 'journey/trip_journey.dart';
import 'journey/trip_overview.dart';
import 'journey/trip_readiness.dart';
import 'live/now_panel.dart';
import 'live/trail_map.dart';
import 'money/money_tab.dart';
import 'plan/plan_look.dart';
import 'travel_screen.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'visit_sheet.dart';

enum TripTab { plan, money, people, photos }

/// One trip. On the road it opens on the day's map with now and next; before
/// and after, on the place's photo. Under it: Timeline (places by day), Money
/// (bills, categories, who pays whom), People and Photos. Edit, end, share
/// and delete live in the More menu.
class TripScreen extends ConsumerStatefulWidget {
  const TripScreen({super.key, required this.id, this.tab = TripTab.plan});
  final String id;
  final TripTab tab;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  late TripTab _tab = widget.tab;
  final _scroll = ScrollController();
  final _tabs = GlobalKey();
  bool _showRoadmap = false;

  /// True once the page has covered the picture, so the clock and the
  /// buttons sit on the page.
  final _covered = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(
      () => _covered.value =
          _scroll.offset >
          _tall(context) - MediaQuery.paddingOf(context).top - 60,
    );
    if (_tab != TripTab.plan) {
      // Opened for its money: go straight to it.
      WidgetsBinding.instance.addPostFrameCallback((_) => _toTabs());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _covered.dispose();
    super.dispose();
  }

  void _toTabs() {
    final c = _tabs.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(c, alignment: .12);
    } else if (mounted && ref.read(tripProvider(widget.id)).isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toTabs());
    }
  }

  static double _tall(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    return (h * (big ? .2 : .32)).clamp(130.0, 300.0);
  }

  Future<void> _more(TripView t) async {
    final following = ref.read(tripFollowProvider).tripId == t.id;
    final path = ref.read(tripPathProvider(t.id)).value ?? const [];
    final action = await showAscentActionMenu<String>(
      context: context,
      title: t.trip.name,
      actions: [
        const AscentAction('edit', 'Edit trip and people', AppIcons.edit),
        if (following)
          const AscentAction('stop', 'Stop following', AppIcons.stop),
        if (path.isNotEmpty)
          const AscentAction('path', 'Delete the path', AppIcons.mapFold),
        if (!t.ended) const AscentAction('end', 'End trip', AppIcons.flag),
        const AscentAction('summary', 'Report card', AppIcons.star),
        const AscentAction('share', 'Share', AppIcons.iosShare),
        const AscentAction(
          'delete',
          'Delete trip',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    final travel = ref.read(travelServiceProvider);
    switch (action) {
      case 'edit':
        await showTripSheet(context, editing: t);
      case 'stop':
        await ref.read(tripFollowProvider.notifier).stop();
      case 'path':
        await ref.read(trailServiceProvider).forget(t.id);
        if (mounted) {
          AscentSnackBar.show(
            context,
            message: 'Path deleted. The places you saved stay.',
          );
        }
      case 'end':
        await endTrip(context, ref, t.id);
      case 'summary':
        context.open('/travel/plan/story?id=${t.id}');
      case 'share':
        context.open('/travel/plan/hub?id=${t.id}');
      case _:
        AscentHaptics.mediumImpact();
        final checks = ref.read(tripCheckServiceProvider);
        if (following) await ref.read(tripFollowProvider.notifier).stop();
        final at = await travel.deleteTrip(t.id);
        if (!mounted) return;
        final page = Navigator.of(context);
        AscentSnackBar.undo(
          context,
          message: 'Trip deleted. Its places stay in Travel.',
          onUndo: () => checks.restoreTrip(t.id, at),
        );
        await page.maybePop();
    }
  }

  /// What the road needs now and then, one tap behind More.
  Future<void> _things(TripView t, {required bool planned}) async {
    final to = await showAscentActionMenu<String>(
      context: context,
      title: 'On this trip',
      actions: [
        const AscentAction('papers', 'Papers and emergency', AppIcons.ticket),
        if (planned) const AscentAction('lists', 'Lists', AppIcons.checklist),
        const AscentAction(
          'place',
          'Add a place by name',
          AppIcons.addLocationAlt,
        ),
        const AscentAction('hub', 'Share with friends', AppIcons.share),
      ],
    );
    if (!mounted || to == null) return;
    if (to == 'place') {
      await showAddPlaceSheet(context, tripId: t.id);
    } else {
      context.open('/travel/plan/$to?id=${t.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trip = ref.watch(tripProvider(widget.id));
    final t = trip.value;
    if (t == null) {
      return TravelPage(
        title: trip.isLoading ? null : 'This trip was deleted',
        lead: trip.isLoading ? null : 'Its places are still in Travel.',
        children: const [],
      );
    }
    final live = t.isLive(DateTime.now());
    final plan = ref.watch(tripPlanProvider(t.id)).value;
    final journey = ref.watch(tripJourneyProvider(t.id));
    final near = tripNeighbour(t, ref.watch(tripsProvider).value ?? const []);
    // Nothing has been seen or photographed yet, so those tabs wait.
    final ahead =
        t.visits.isEmpty && (t.trip.startDay?.isAfter(DateTime.now()) ?? true);
    final tab = ahead && _tab != TripTab.money ? TripTab.people : _tab;
    final path = !live
        ? const <TripPointRow>[]
        : ref.watch(tripPathProvider(t.id)).value ?? const <TripPointRow>[];
    final stops = live ? _today(plan) : const <TripStopRow>[];
    final map = live && TrailMap.has(_todayPath(path), stops);
    final last = path.lastOrNull;
    final tall = _tall(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder(
      valueListenable: _covered,
      // White clock over a photo, dark once the page or a map is under it.
      builder: (context, covered, child) => AnnotatedRegion(
        value: dark || !map && !covered
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: p.page,
        body: Stack(
          children: [
            ListView(
              key: const ValueKey('trip_scroll'),
              controller: _scroll,
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + AppSpace.s40,
              ),
              children: [
                SizedBox(
                  height: tall,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (map)
                        TrailMap(
                          path: _todayPath(path),
                          stops: stops,
                          base: plan?.base,
                          here:
                              last == null ||
                                  DateTime.now().difference(last.at).inHours > 2
                              ? null
                              : (last.lat, last.lon),
                          top: MediaQuery.paddingOf(context).top + 44,
                        )
                      else ...[
                        PlacePhoto(plan?.row.photo, full: true),
                        const PhotoShade(low: 1),
                      ],
                      // The page's rounded shoulder.
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 26,
                          decoration: BoxDecoration(
                            color: p.page,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(28),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (live) ...[
                        NowPanel(trip: t),
                        const SizedBox(height: 16),
                        _Quick(
                          id: t.id,
                          onMore: () => _things(t, planned: plan != null),
                        ),
                        const SizedBox(height: 18),
                      ],
                      _Header(
                        trip: t,
                        live: live,
                        onMoney: () {
                          setState(() => _tab = TripTab.money);
                          _toTabs();
                        },
                      ),
                      if (journey != null) ...[
                        if (live)
                          _NextStep(trip: t)
                        else ...[
                          const SizedBox(height: 16),
                          Builder(
                            builder: (ctx) {
                              final ready = computeTripReadiness(journey);
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TripReadinessBar(
                                    readiness: ready,
                                    onAddTicket: () => context.open(
                                      '/travel/add-booking?trip=${t.id}',
                                    ),
                                    onOpenChecklist: () => context.open(
                                      '/travel/plan/lists?id=${t.id}',
                                    ),
                                    onStageTap: (stage) => switch (stage) {
                                      TravelStage.basics => showTripSheet(
                                        ctx,
                                        editing: t,
                                      ),
                                      TravelStage.book => context.open(
                                        '/travel/plan/way?id=${t.id}',
                                      ),
                                      TravelStage.days => context.open(
                                        '/travel/plan/places?id=${t.id}',
                                      ),
                                      TravelStage.ready => context.open(
                                        '/travel/plan/ready?id=${t.id}',
                                      ),
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TravelButton(
                                          'Book in apps',
                                          key: const ValueKey('trip_book_apps'),
                                          icon: AppIcons.openInNew,
                                          look: TravelButtonLook.plain,
                                          onTap: () => showTravelAppsSheet(
                                            ctx,
                                            place: t.trip.name,
                                            start: t.trip.startDay,
                                            end: t.trip.endDay,
                                            people: t.people.length,
                                            plan: journey.plan,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TravelButton(
                                          'Add ticket',
                                          key: const ValueKey(
                                            'trip_add_ticket',
                                          ),
                                          icon: AppIcons.ticket,
                                          look: TravelButtonLook.plain,
                                          onTap: () => context.open(
                                            '/travel/add-booking?trip=${t.id}',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  TripNextCard(journey),
                                  if (t.ended) _NextStep(trip: t),
                                ],
                              );
                            },
                          ),
                        ],
                        if (near != null) ...[
                          const SizedBox(height: 12),
                          TripNeighbourNote(
                            t,
                            near,
                            onTap: () =>
                                context.open('/travel/trip?id=${near.trip.id}'),
                          ),
                        ],
                        if (!t.ended && TripDays.has(journey)) ...[
                          const SizedBox(height: AppSpace.s24),
                          Text(
                            'Your days',
                            style: travelHead(context, size: 22),
                          ),
                          const SizedBox(height: 10),
                          TripDays(journey),
                        ],
                        const SizedBox(height: AppSpace.s24),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                key: const ValueKey('trip_roadmap_toggle'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(
                                  () => _showRoadmap = !_showRoadmap,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _showRoadmap
                                              ? 'Hide all 7 steps'
                                              : 'See all 7 steps',
                                          style: travelHead(context, size: 18),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        _showRoadmap
                                            ? AppIcons.expandLess
                                            : AppIcons.expandMore,
                                        size: 20,
                                        color: p.soft,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            TravelChip(
                              'See it all',
                              key: const ValueKey('trip_whole'),
                              onTap: () => context.open(
                                '/travel/plan/guide?id=${t.id}&all=1',
                              ),
                            ),
                          ],
                        ),
                        if (_showRoadmap) ...[
                          const SizedBox(height: 4),
                          TripPath(journey),
                        ],
                      ],
                      SizedBox(key: _tabs, height: AppSpace.s20),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (v, name) in const [
                            (TripTab.plan, 'Timeline'),
                            (TripTab.money, 'Money'),
                            (TripTab.people, 'People'),
                            (TripTab.photos, 'Photos'),
                          ])
                            if (!ahead ||
                                v == TripTab.money ||
                                v == TripTab.people)
                              TravelChip(
                                name,
                                key: ValueKey('tab_${v.name}'),
                                on: v == tab,
                                onTap: () {
                                  AscentHaptics.selectionClick();
                                  setState(() => _tab = v);
                                },
                              ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.s20),
                      switch (tab) {
                        TripTab.plan => _Plan(trip: t),
                        TripTab.money => MoneyTab(trip: t),
                        TripTab.people => _People(trip: t),
                        TripTab.photos => _Photos(trip: t),
                      },
                    ],
                  ),
                ),
              ],
            ),
            ValueListenableBuilder(
              valueListenable: _covered,
              builder: (context, covered, _) => Container(
                color: covered ? p.page : null,
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top,
                  left: 8,
                  right: 8,
                ),
                child: Row(
                  children: [
                    TravelRoundButton(
                      icon: AppIcons.arrowBack,
                      label: 'Back',
                      onPhoto: !covered && !map,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: covered
                          ? Text(
                              t.trip.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: travelHead(context),
                            )
                          : const SizedBox.shrink(),
                    ),
                    TravelRoundButton(
                      key: const ValueKey('trip_more'),
                      icon: AppIcons.moreHoriz,
                      label: 'Trip actions',
                      onPhoto: !covered && !map,
                      onTap: () => _more(t),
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

  static bool _isToday(DateTime d) {
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  static List<TripStopRow> _today(TripPlan? p) => [
    for (final s in p?.stops ?? const <TripStopRow>[])
      if (s.day != null && _isToday(s.day!)) s,
  ];
  static List<TripPointRow> _todayPath(List<TripPointRow> path) => [
    for (final x in path)
      if (_isToday(x.at)) x,
  ];
}

/// The three small things done most on the road; the rest is under More.
class _Quick extends StatelessWidget {
  const _Quick({required this.id, required this.onMore});
  final String id;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        'I’m here',
        AppIcons.myLocation,
        TravelTone.leaf,
        'here',
        () => showHereSheet(context),
      ),
      (
        'Add bill',
        AppIcons.receiptLong,
        TravelTone.honey,
        'add_bill',
        () => showBillSheet(context, tripId: id),
      ),
      ('More', AppIcons.moreHoriz, TravelTone.sky, 'things', onMore),
    ];
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    Widget item((String, IconData, TravelTone, String, VoidCallback) x) =>
        Semantics(
          button: true,
          child: InkWell(
            key: ValueKey('trip_${x.$4}'),
            borderRadius: BorderRadius.circular(18),
            onTap: x.$5,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Flex(
                direction: big ? Axis.horizontal : Axis.vertical,
                children: [
                  TravelIcon(x.$2, tone: x.$3),
                  const SizedBox(height: 5, width: 12),
                  if (big)
                    Flexible(child: Text(x.$1, style: travelStrong(context)))
                  else
                    Text(x.$1, style: travelSmall(context)),
                ],
              ),
            ),
          ),
        );
    return big
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final x in items) item(x)],
          )
        : Row(children: [for (final x in items) Expanded(child: item(x))]);
  }
}

/// Dates, people, what it costs, and the two things added most.
class _Header extends StatelessWidget {
  const _Header({
    required this.trip,
    required this.live,
    required this.onMoney,
  });
  final TripView trip;
  final bool live;
  final VoidCallback onMoney;

  @override
  Widget build(BuildContext context) {
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    if (live) {
      // Money and People below hold the rest.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trip.trip.name, style: travelHead(context, size: 22)),
          Text(
            [
              ?dates,
              if (trip.total > 0) '${rupees(trip.total)} spent',
            ].join(' · '),
            style: travelSmall(context),
          ),
          if (trip.trip.budget case final budget?) ...[
            const SizedBox(height: 10),
            _BudgetBar(spent: trip.total, budget: budget),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(trip.trip.name, style: travelTitle(context)),
        if (dates != null) Text(dates, style: travelSmall(context)),
        // On your own there is nobody to show.
        if (trip.people.length > 1) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () => showTripSheet(context, editing: trip, initialStep: 1),
            child: Row(
              children: [
                for (final (i, x) in trip.people.take(4).indexed)
                  Align(
                    widthFactor: i == 0 ? 1 : .78,
                    child: TravelFace(x.name, i, size: 34),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trip.people.map((x) => x.name).join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: travelBody(context),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        TripMoneyRow(trip, onTap: onMoney),
        if (trip.trip.budget case final budget?) ...[
          const SizedBox(height: 12),
          _BudgetBar(spent: trip.total, budget: budget),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TravelChip(
              'Add bill',
              key: const ValueKey('trip_add_bill'),
              icon: AppIcons.receiptLong,
              onTap: () => showBillSheet(context, tripId: trip.id),
            ),
            TravelChip(
              'Add place',
              key: const ValueKey('trip_add_place'),
              icon: AppIcons.addLocationAlt,
              onTap: () => showAddPlaceSheet(context, tripId: trip.id),
            ),
          ],
        ),
      ],
    );
  }
}

/// Nothing here yet, and the one thing to do about it.
class _Empty extends StatelessWidget {
  const _Empty(this.text, {this.action, this.onTap});
  final String text;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(text, style: travelBody(context)),
      if (action != null) ...[
        const SizedBox(height: 14),
        TravelButton(action!, look: TravelButtonLook.honey, onTap: onTap),
      ],
    ],
  );
}

/// The trip day by day ("Day 2, Sat 28 Nov"), each with the places saved
/// that day and their bills; days with nothing say so quietly.
class _Plan extends ConsumerWidget {
  const _Plan({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    DateTime d0(DateTime d) => DateTime(d.year, d.month, d.day);
    final byDay = <DateTime, List<VisitRow>>{};
    for (final v in trip.visits) {
      byDay.putIfAbsent(d0(v.at), () => []).add(v);
    }
    final billByVisit = <String, double>{};
    for (final e in trip.expenses) {
      if (e.visitId != null && e.kind == 'expense') {
        billByVisit[e.visitId!] = (billByVisit[e.visitId!] ?? 0) + e.amount;
      }
    }
    // Every day of the trip so far (and planned), plus any day with places.
    final start = trip.trip.startDay == null ? null : d0(trip.trip.startDay!);
    final now = d0(DateTime.now());
    final days = <DateTime>{...byDay.keys};
    if (start != null) {
      final end = trip.trip.endDay == null ? now : d0(trip.trip.endDay!);
      for (var i = 0; i < 400; i++) {
        final d = DateTime(start.year, start.month, start.day + i);
        if (d.isAfter(end)) break;
        days.add(d);
      }
    }
    final ordered = days.toList()..sort();
    if (ordered.isEmpty) {
      return _Empty(
        'Tap I’m here at each stop to build the trip.',
        action: 'Add a place',
        onTap: () => showAddPlaceSheet(context, tripId: trip.id),
      );
    }
    int no(DateTime d) =>
        DateTime.utc(
          d.year,
          d.month,
          d.day,
        ).difference(DateTime.utc(start!.year, start.month, start.day)).inDays +
        1;
    // Days with places get their own heading. Runs of empty days fold into
    // one quiet line ("Day 4–9, ahead"), so a long trip never repeats the
    // same words down the page.
    final blocks = <(DateTime, DateTime?)>[];
    for (final day in ordered) {
      if (byDay[day] == null && blocks.isNotEmpty) {
        final (first, last) = blocks.last;
        final prev = last ?? first;
        if (byDay[prev] == null &&
            prev.isAfter(now) == day.isAfter(now) &&
            prev != now &&
            day != now &&
            DateTime(prev.year, prev.month, prev.day + 1) == day) {
          blocks[blocks.length - 1] = (first, day);
          continue;
        }
      }
      blocks.add((day, null));
    }
    final fmt = DateFormat('EEE d MMM');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (day, until) in blocks)
          if (byDay[day] == null && day != now)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                [
                  if (start != null)
                    until == null
                        ? 'Day ${no(day)}'
                        : 'Day ${no(day)}–${no(until)}',
                  until == null
                      ? fmt.format(day)
                      : '${fmt.format(day)} – ${fmt.format(until)}',
                  day.isAfter(now) ? 'ahead' : 'nothing saved',
                ].join(' · '),
                style: travelSmall(context),
              ),
            )
          else ...[
            Text.rich(
              TextSpan(
                children: [
                  if (start != null)
                    TextSpan(
                      text: 'Day ${no(day)} · ',
                      style: TextStyle(color: p.leafInk),
                    ),
                  TextSpan(text: fmt.format(day)),
                  if (day == now)
                    TextSpan(text: '  Today', style: travelSmall(context)),
                ],
              ),
              style: travelHead(context, size: 17.5),
            ),
            if (byDay[day] case final list?)
              for (final (i, v) in list.indexed)
                VisitRowTile(
                  key: ValueKey('trip_visit_${v.id}'),
                  visit: v,
                  line: i < list.length - 1,
                  trailing: billByVisit[v.id] == null
                      ? null
                      : rupees(billByVisit[v.id]),
                )
            else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Nothing saved yet today.',
                  style: travelSmall(context),
                ),
              ),
            const SizedBox(height: 20),
          ],
      ],
    );
  }
}

/// Every photo from the trip's places.
class _Photos extends ConsumerWidget {
  const _Photos({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final photos = ref.watch(tripPhotosProvider(trip.id)).value ?? const [];
    if (photos.isEmpty) {
      final last = trip.visits.lastOrNull;
      return last == null
          ? _Empty(
              'Photos hang on the places you save. Add a place first.',
              action: 'Add a place',
              onTap: () => showAddPlaceSheet(context, tripId: trip.id),
            )
          : _Empty(
              'Photos hang on the places you save.',
              action: 'Add photos to ${last.name}',
              onTap: () => addVisitPhotos(context, ref, last.id),
            );
    }
    return GridView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: photos.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemBuilder: (_, i) => GestureDetector(
        onTap: () => showVisitSheet(context, photos[i].visitId),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.file(
            File(photos[i].path),
            fit: BoxFit.cover,
            cacheWidth: 360,
            errorBuilder: (_, _, _) => ColoredBox(
              color: p.wash,
              child: Icon(AppIcons.image, color: p.soft),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one suggested step, as a card with a real button.
class _NextStep extends ConsumerWidget {
  const _NextStep({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = nextTripStep(trip, DateTime.now());
    // On the road I'm here already sits right above.
    if (step == null || step.kind == NextStepKind.addPlace) {
      return const SizedBox.shrink();
    }
    final (String, VoidCallback)? go = switch (step.kind) {
      NextStepKind.addBill => (
        'Add bill',
        () => showBillSheet(
          context,
          tripId: trip.id,
          visitId: step.visitId,
          title:
              trip.visits
                  .where((v) => v.id == step.visitId)
                  .firstOrNull
                  ?.name ??
              '',
        ),
      ),
      NextStepKind.addNote => (
        'Open place',
        () => showVisitSheet(context, step.visitId!),
      ),
      // Ending has its own card before this one shows.
      NextStepKind.settle ||
      NextStepKind.addPlace ||
      NextStepKind.endTrip => null,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TravelNote(
        key: const ValueKey('trip_next_step'),
        tone: TravelTone.sky,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            Text(step.label, style: travelStrong(context)),
            if (go != null)
              TravelChip(
                go.$1,
                key: const ValueKey('trip_step_go'),
                onTap: go.$2,
              ),
          ],
        ),
      ),
    );
  }
}

/// Spent against the budget, in words.
class _BudgetBar extends StatelessWidget {
  const _BudgetBar({required this.spent, required this.budget});
  final double spent, budget;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final share = (spent / budget).clamp(0.0, 1.0);
    final over = spent > budget;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: LinearProgressIndicator(
            value: share,
            minHeight: 7,
            color: over
                ? p.clay
                : share > .85
                ? p.honey
                : p.leaf,
            backgroundColor: p.leafTint,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          over
              ? 'Over budget by ${rupees(spent - budget)}'
              : '${rupees(budget - spent)} left of ${rupees(budget)}',
          key: const ValueKey('trip_budget_line'),
          style: travelSmall(context),
        ),
      ],
    );
  }
}

/// Everyone on the trip: food, drinks, what they paid and their share.
class _People extends StatelessWidget {
  const _People({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, x) in trip.people.indexed)
        TravelRow(
          key: ValueKey('trip_person_${x.name}'),
          leading: TravelFace(x.name, i),
          title: x.name,
          sub: [
            Diet.from(x.diet)?.label ?? 'Eats anything',
            if (x.drinks) 'drinks',
            'paid ${rupees(trip.paidBy(x.id))}',
          ].join(' · '),
          end: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(rupees(trip.shareOf(x.id)), style: travelStrong(context)),
              Text('share', style: travelSmall(context)),
            ],
          ),
        ),
      const SizedBox(height: 16),
      TravelButton(
        'Add people or change food and drinks',
        key: const ValueKey('trip_edit_people'),
        look: TravelButtonLook.honey,
        onTap: () => showTripSheet(context, editing: trip, initialStep: 1),
      ),
    ],
  );
}
