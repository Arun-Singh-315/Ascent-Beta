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
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'bill_sheet.dart';
import 'booking/bookings_screen.dart';
import 'booking/travel_look.dart';
import 'live/now_panel.dart';
import 'live/trail_map.dart';
import 'plan/plan_card.dart';
import 'plan/plan_look.dart';
import 'travel_screen.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'trip_summary.dart';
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
        const AscentAction('summary', 'Trip summary', AppIcons.autoAwesome),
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
        await _end(context, ref, t);
      case 'summary':
        await showTripSummary(context, t);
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
    final path = !live
        ? const <TripPointRow>[]
        : ref.watch(tripPathProvider(t.id)).value ?? const <TripPointRow>[];
    final stops = live ? _today(plan) : const <TripStopRow>[];
    final map = live && TrailMap.has(_todayPath(path), stops);
    final last = path.lastOrNull;
    final tall = _tall(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: map || Theme.of(context).brightness == Brightness.dark
          ? (Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
          : SystemUiOverlayStyle.light,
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
                        _Quick(id: t.id, planned: plan != null),
                        const SizedBox(height: 20),
                      ],
                      _Header(trip: t, live: live),
                      _NextStep(trip: t),
                      TripBookingsRow(tripId: t.id),
                      TripPlanCard(trip: t),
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
                            TravelChip(
                              name,
                              key: ValueKey('tab_${v.name}'),
                              on: v == _tab,
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() => _tab = v);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.s20),
                      switch (_tab) {
                        TripTab.plan => _Plan(trip: t),
                        TripTab.money => _Money(trip: t),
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

Future<void> _end(BuildContext context, WidgetRef ref, TripView t) async {
  AscentHaptics.lightImpact();
  final travel = ref.read(travelServiceProvider);
  if (ref.read(tripFollowProvider).tripId == t.id) {
    await ref.read(tripFollowProvider.notifier).stop();
  }
  await travel.endTrip(t.id);
  final ended = await travel.trip(t.id);
  if (context.mounted && ended != null) await showTripSummary(context, ended);
}

/// Lists, papers and sharing, always one tap away on the road.
class _Quick extends StatelessWidget {
  const _Quick({required this.id, required this.planned});
  final String id;
  final bool planned;

  @override
  Widget build(BuildContext context) {
    final items = [
      if (planned) ('Lists', AppIcons.checklist, TravelTone.leaf, 'lists'),
      ('Papers', AppIcons.ticket, TravelTone.honey, 'papers'),
      ('Share', AppIcons.share, TravelTone.sky, 'hub'),
    ];
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    Widget item((String, IconData, TravelTone, String) x) {
      final (bg, fg) = x.$3.of(context);
      return Semantics(
        button: true,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('trip_${x.$4}'),
            onTap: () => context.open('/travel/plan/${x.$4}?id=$id'),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(x.$2, size: 19, color: fg),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      x.$1,
                      style: travelStrong(context).copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return big
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final x in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: item(x),
                ),
            ],
          )
        : Row(
            children: [
              for (final (i, x) in items.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: item(x)),
              ],
            ],
          );
  }
}

/// Dates, people, three numbers and the trip's next actions.
class _Header extends StatelessWidget {
  const _Header({required this.trip, required this.live});
  final TripView trip;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    final owe = trip.myNet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          trip.trip.name,
          style: live ? travelHead(context, size: 22) : travelTitle(context),
        ),
        if (dates != null) Text(dates, style: travelSmall(context)),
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
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (value, label, color)) in [
              (rupees(trip.total), 'spent', p.ink),
              (rupees(trip.myShare), 'your share', p.leafInk),
              (
                owe.abs() < 0.01 ? 'Even' : rupees(owe.abs()),
                owe > 0.009
                    ? 'you owe'
                    : owe < -0.009
                    ? 'owed to you'
                    : 'all settled',
                owe > 0.009 ? p.clay : p.leafInk,
              ),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        style: travelHead(
                          context,
                          size: 22,
                        ).copyWith(color: color),
                      ),
                    ),
                    Text(label, style: travelSmall(context)),
                  ],
                ),
              ),
            ],
          ],
        ),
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
              'I’m here',
              key: const ValueKey('trip_here'),
              icon: AppIcons.myLocation,
              on: true,
              onTap: () => showHereSheet(context),
            ),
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

/// Totals, who pays whom, and every bill.
class _Money extends ConsumerWidget {
  const _Money({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final settle = trip.settlements;
    final bills = trip.expenses;
    final cats = trip.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final travel = ref.read(travelServiceProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cats.isNotEmpty) ...[
          _Categories(entries: cats, total: trip.total),
          const SizedBox(height: 22),
        ],
        if (trip.people.length > 1) ...[
          Text('Settle up', style: travelHead(context)),
          const SizedBox(height: 6),
          if (settle.isEmpty)
            Row(
              children: [
                Icon(AppIcons.checkCircle, color: p.leafInk),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Everyone is even.', style: travelBody(context)),
                ),
              ],
            )
          else ...[
            for (final s in settle)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                // Wraps on narrow screens or large text, so the button never
                // pushes the amount off screen.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      '${_who(trip, s.from)} pay${s.from == trip.me?.id ? '' : 's'} ${s.to == trip.me?.id ? 'you' : trip.nameOf(s.to)} ${rupees(s.amount)}',
                      style: travelStrong(context),
                    ),
                    TravelChip(
                      'Mark paid',
                      key: ValueKey('trip_paid_${s.from}_${s.to}'),
                      onTap: () async {
                        final id = await travel.markPaid(trip.id, s);
                        AscentHaptics.lightImpact();
                        if (!context.mounted) return;
                        AscentSnackBar.undo(
                          context,
                          message: 'Marked paid',
                          onUndo: () => travel.deleteBill(id),
                        );
                      },
                    ),
                  ],
                ),
              ),
            Text(
              settle.length == 1
                  ? '1 payment settles everyone'
                  : '${settle.length} payments settle everyone',
              style: travelSmall(context),
            ),
            const SizedBox(height: 14),
            TravelButtons([
              TravelButton(
                'Share',
                key: const ValueKey('trip_share_text'),
                icon: AppIcons.iosShare,
                look: TravelButtonLook.honey,
                onTap: () => showShareMenu(
                  context,
                  tripSummaryText(trip),
                  title: 'Share trip',
                ),
              ),
              TravelButton(
                'Mark all settled',
                key: const ValueKey('trip_settle'),
                onTap: () async {
                  final ids = await travel.markSettled(trip.id);
                  AscentHaptics.lightImpact();
                  if (!context.mounted) return;
                  AscentSnackBar.undo(
                    context,
                    message: 'Marked settled',
                    onUndo: () async {
                      for (final id in ids) {
                        await travel.deleteBill(id);
                      }
                    },
                  );
                },
              ),
            ]),
          ],
          const SizedBox(height: 22),
        ],
        Text('Bills', style: travelHead(context)),
        if (bills.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _Empty(
              'Add a bill and Ascent works out who owes whom.',
              action: 'Add bill',
              onTap: () => showBillSheet(context, tripId: trip.id),
            ),
          )
        else
          for (final (i, b) in bills.indexed)
            _BillRow(
              key: ValueKey('bill_${b.id}'),
              trip: trip,
              bill: b,
              line: i < bills.length - 1,
            ),
      ],
    );
  }

  static String _who(TripView t, String id) =>
      id == t.me?.id ? 'You' : t.nameOf(id);
}

class _BillRow extends ConsumerWidget {
  const _BillRow({
    super.key,
    required this.trip,
    required this.bill,
    required this.line,
  });
  final TripView trip;
  final TripExpenseRow bill;
  final bool line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.travel;
    final settlement = bill.kind == 'settlement';
    final payer = bill.paidBy == trip.me?.id ? 'you' : trip.nameOf(bill.paidBy);
    return Dismissible(
      key: ValueKey('dismiss_${bill.id}'),
      direction: DismissDirection.endToStart,
      background: Align(
        alignment: Alignment.centerRight,
        child: Text(
          'Remove',
          style: travelSmall(context).copyWith(color: c.clay),
        ),
      ),
      onDismissed: (_) {
        final travel = ref.read(travelServiceProvider);
        travel.deleteBill(bill.id);
        AscentSnackBar.undo(
          context,
          message: 'Bill removed',
          onUndo: () => travel.deleteBill(bill.id, undo: true),
        );
      },
      child: TravelRow(
        line: line,
        leading: TravelIcon(
          settlement ? AppIcons.payments : billIcon(bill.category),
          tone: settlement ? TravelTone.leaf : TravelTone.honey,
        ),
        title: bill.title,
        sub: settlement
            ? 'Pay-back · ${humanWhen(bill.at)}'
            : 'Paid by $payer · ${humanWhen(bill.at)}',
        end: Text(
          rupees(bill.amount),
          style: travelStrong(
            context,
          ).copyWith(color: settlement ? c.soft : c.ink),
        ),
      ),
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
      NextStepKind.settle || NextStepKind.addPlace => null,
      NextStepKind.endTrip => ('End trip', () => _end(context, ref, trip)),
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
                key: ValueKey(
                  step.kind == NextStepKind.endTrip
                      ? 'trip_end'
                      : 'trip_next_go',
                ),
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

/// Spending by category as labelled bars.
class _Categories extends StatelessWidget {
  const _Categories({required this.entries, required this.total});
  final List<MapEntry<BillCategory, double>> entries;
  final double total;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Column(
      key: const ValueKey('trip_categories'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Where it went', style: travelHead(context)),
        for (final (i, e) in entries.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                TravelIcon(
                  billIcon(e.key.name),
                  tone: TravelTone.values[i % TravelTone.values.length],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              e.key.label,
                              style: travelStrong(context),
                            ),
                          ),
                          Text(rupees(e.value), style: travelStrong(context)),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: total <= 0 ? 0 : e.value / total,
                          minHeight: 6,
                          color: p.leaf,
                          backgroundColor: p.leafTint,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
