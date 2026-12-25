import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/services/haptics.dart';
import '../../core/travel/booking_providers.dart';
import '../../core/travel/booking_service.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/trip_checks.dart';
import '../../core/travel/trip_follow.dart';
import '../../core/travel/trip_itinerary.dart';
import '../../core/travel/trip_plan_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'bill_sheet.dart';
import 'booking/booking_screen.dart' show openOriginalTicket;
import 'live/now_panel.dart';
import 'live/trail_map.dart';
import 'money/money_tab.dart';
import 'travel_ui.dart';
import 'v2/place_info_screen.dart';
import 'v2/travel_v2_widgets.dart';
import 'v2/trip_basics_v2_screen.dart';
import 'v2/trip_bookings_v2_screen.dart';
import 'visit_sheet.dart';

enum TripTab { plan, money, people, photos }

/// Unified Trip screen:
/// - **Planned Trip Home (`!live && !ended`):** compact dark header, Bookings
///   summary upfront with inline `PDF ›` (plus warm pending nudge), explicit
///   1-line `Quick add bill` (inline payer + avatar toggles + live `₹ each`),
///   live spend strip, and crisp links to `Days & places` & `Checklist`.
/// - **Live Trip Mode (`live`):** `NowPanel`, trail map, quick tiles, today's
///   stops with distance from saved stay, and Going Home return train card on
///   the final day.
/// - **Past Trip Archive (`ended`):** settled totals, Report card, Bills, PDFs,
///   Visited places, and `Plan <city> again ›`.
class TripScreen extends ConsumerStatefulWidget {
  const TripScreen({super.key, required this.id, this.tab = TripTab.plan});
  final String id;
  final TripTab tab;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  late bool _showingMoney = widget.tab == TripTab.money;

  Future<void> _more(TripView t) async {
    final following = ref.read(tripFollowProvider).tripId == t.id;
    final path = ref.read(tripPathProvider(t.id)).value ?? const [];
    final action = await showAscentActionMenu<String>(
      context: context,
      title: t.trip.name,
      actions: [
        const AscentAction('edit', 'Edit basics & crew', AppIcons.edit),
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
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TripBasicsV2Screen(editingTripId: t.id),
          ),
        );
      case 'stop':
        await ref.read(tripFollowProvider.notifier).stop();
      case 'path':
        await ref.read(trailServiceProvider).forget(t.id);
        if (mounted) {
          AscentSnackBar.show(
            context,
            message: 'Path deleted. Your saved places stay.',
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
        final itStore = ref.read(tripItineraryStoreProvider);
        final savedIt = itStore.read(t.id);
        if (following) await ref.read(tripFollowProvider.notifier).stop();
        final at = await travel.deleteTrip(t.id);
        await itStore.delete(t.id);
        if (!mounted) return;
        final page = Navigator.of(context);
        AscentSnackBar.undo(
          context,
          message: 'Trip deleted. Its places stay in Travel.',
          onUndo: () async {
            await checks.restoreTrip(t.id, at);
            await itStore.save(savedIt);
          },
        );
        await page.maybePop();
    }
  }

  String _headerMeta(TripView t) {
    final s = t.trip.startDay;
    final e = t.trip.endDay;
    final dates = s == null
        ? 'Dates flexible'
        : e == null || e == s
        ? DateFormat('d MMM').format(s)
        : s.month == e.month
        ? '${s.day}–${DateFormat('d MMM').format(e)}'
        : '${DateFormat('d MMM').format(s)} – ${DateFormat('d MMM').format(e)}';
    final crew = t.people.length <= 1
        ? 'Just you'
        : t.people.length <= 3
        ? t.people.map((p) => p.isMe ? 'You' : p.name).join(', ')
        : '${t.people.length} going';
    return '$dates · $crew';
  }

  String _badgeLabel(TripView t, DateTime now) {
    if (t.ended) return 'Past';
    final today = DateTime(now.year, now.month, now.day);
    final s = t.trip.startDay;
    if (s == null) return 'Draft';
    final start = DateTime(s.year, s.month, s.day);
    final e = t.trip.endDay;
    final end = e == null ? start : DateTime(e.year, e.month, e.day);
    if (!today.isBefore(start) && !today.isAfter(end)) {
      final dayNum = today.difference(start).inDays + 1;
      return today == end && end.isAfter(start)
          ? 'Going home'
          : 'Live · Day $dayNum';
    }
    final diff = start.difference(today).inDays;
    return diff <= 0 ? 'Today' : '${diff}d to go';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trip = ref.watch(tripProvider(widget.id)).value;
    if (trip == null) {
      return Scaffold(
        backgroundColor: p.page,
        body: const SafeArea(child: Center(child: CircularProgressIndicator())),
      );
    }
    final bookings = ref.watch(tripBookingsProvider(trip.id)).value ?? const [];
    final plan = ref.watch(tripPlanProvider(trip.id)).value;
    final checks = ref.watch(tripChecksProvider(trip.id)).value ?? const [];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final isLive =
        !trip.ended &&
        start != null &&
        !today.isBefore(DateTime(start.year, start.month, start.day)) &&
        !today.isAfter(
          end == null
              ? DateTime(start.year, start.month, start.day)
              : DateTime(end.year, end.month, end.day),
        );
    final isPast = trip.ended;
    final isGoingHome =
        isLive &&
        end != null &&
        today == DateTime(end.year, end.month, end.day) &&
        DateTime(
          end.year,
          end.month,
          end.day,
        ).isAfter(DateTime(start.year, start.month, start.day));

    if (_showingMoney) {
      return Scaffold(
        backgroundColor: p.page,
        body: Column(
          children: [
            TravelV2HeaderBar(
              title: trip.trip.name,
              subtitle: 'Bills, split & settle',
              backLabel: 'Trip',
              onBack: () => setState(() => _showingMoney = false),
              trailingAction: TravelV2Button(
                '+ Add',
                compact: true,
                accentLeaf: true,
                onTap: () => showBillSheet(context, tripId: trip.id),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s16,
                  AppSpace.s20,
                  AppSpace.s24,
                ),
                children: [MoneyTab(trip: trip)],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: p.page,
      body: Column(
        children: [
          TravelV2HeaderBar(
            title: trip.trip.name,
            subtitle: _headerMeta(trip),
            backLabel: 'Travel',
            badge: _HeaderBadge(_badgeLabel(trip, now), live: isLive),
            onMore: () => _more(trip),
          ),
          Expanded(
            child: isPast
                ? _PastTripBody(
                    trip: trip,
                    bookings: bookings,
                    stopsCount: plan?.stops.length ?? 0,
                    onOpenMoney: () => setState(() => _showingMoney = true),
                  )
                : isLive
                ? _LiveTripBody(
                    trip: trip,
                    bookings: bookings,
                    plan: plan,
                    goingHome: isGoingHome,
                    onOpenMoney: () => setState(() => _showingMoney = true),
                  )
                : _PlannedTripHomeBody(
                    trip: trip,
                    bookings: bookings,
                    stopsCount: plan?.stops.length ?? 0,
                    checks: checks,
                    onOpenMoney: () => setState(() => _showingMoney = true),
                  ),
          ),
        ],
      ),
    );
  }
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge(this.label, {this.live = false});
  final String label;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = live
        ? p.leaf
        : (dark ? t.separator : t.onAction.withValues(alpha: .35));
    final text = live
        ? (dark ? p.leafInk : t.onAction)
        : (dark ? t.labelSecondary : t.onAction);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: p.leaf, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: AscentTextStyles.meta.copyWith(
              color: text,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reopening a planned trip: Bookings summary upfront + explicit Quick Add Bill
/// + live Spend strip + Days & Checklist rows.
class _PlannedTripHomeBody extends ConsumerWidget {
  const _PlannedTripHomeBody({
    required this.trip,
    required this.bookings,
    required this.stopsCount,
    required this.checks,
    required this.onOpenMoney,
  });

  final TripView trip;
  final List<BookingView> bookings;
  final int stopsCount;
  final List<TripCheckRow> checks;
  final VoidCallback onOpenMoney;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final status = TripBookingStatus.of(trip, bookings);
    final itinerary = ref.watch(tripItineraryProvider(trip.id));
    final itStats = itinerary.readiness(bookings);
    final checkDone = checks.where((c) => c.doneAt != null).length;
    final checkTotal = checks.length;
    final meId = trip.me?.id;
    final myNet = meId == null ? 0.0 : (trip.balances[meId] ?? 0.0);
    final billCount = trip.expenses.where((e) => e.kind == 'expense').length;

    final netLine = trip.people.length <= 1
        ? '$billCount ${billCount == 1 ? 'bill' : 'bills'} logged'
        : myNet > 0.5
        ? '$billCount bills · You get +${rupees(myNet)}'
        : myNet < -0.5
        ? '$billCount bills · You owe ${rupees(myNet.abs())}'
        : '$billCount bills · All even';

    return ListView(
      key: const ValueKey('trip_home_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s16,
        AppSpace.s20,
        AppSpace.s24,
      ),
      children: [
        TravelV2SectionLabel(
          itinerary.isMultiCity
              ? 'Route & docs · ${itinerary.readinessLine(bookings)}${itStats.allReady ? ' ✓' : ''}'
              : 'Bookings summary · ${status.requiredDone} of ${status.requiredTotal}${status.allBooked ? ' ✓' : ''}${itinerary.isInternational ? ' · Intl' : ''}',
          trailing: 'View all ›',
          onTrailing: () => context.open('/travel/v2/bookings?id=${trip.id}'),
        ),
        TravelV2Card(
          child: Column(
            children: [
              if (itinerary.isMultiCity
                  ? (!itStats.allReady || status.missingPdf.isNotEmpty)
                  : status.hasAnyMissing)
                InkWell(
                  onTap: () =>
                      context.open('/travel/v2/bookings?id=${trip.id}'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: p.honeyInk.withValues(alpha: .08),
                      border: Border(
                        bottom: BorderSide(
                          color: p.honeyInk.withValues(alpha: .22),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: p.honeyInk.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: p.honeyInk.withValues(alpha: .45),
                            ),
                          ),
                          child: Icon(
                            AppIcons.schedule,
                            size: 15,
                            color: p.honeyInk,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                itinerary.isMultiCity
                                    ? itinerary.readinessLine(bookings)
                                    : status.pendingSummaryLine(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.listRowTitle.copyWith(
                                  color: p.ink,
                                  fontSize: 13.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Tap to finish so ${trip.trip.name} feels sorted.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: p.honeyInk,
                                  fontSize: 11.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.honeyInk),
                          ),
                          child: Text(
                            'Book ›',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.honeyInk,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (status.outbound != null)
                _MiniBookingRow(
                  icon: AppIcons.train,
                  booking: status.outbound!,
                ),
              if (status.returnLeg != null)
                _MiniBookingRow(
                  icon: AppIcons.train,
                  booking: status.returnLeg!,
                ),
              if (status.stay != null)
                _MiniBookingRow(icon: AppIcons.hotel, booking: status.stay!),
              if (status.outbound == null &&
                  status.returnLeg == null &&
                  status.stay == null &&
                  !status.hasAnyMissing)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'No bookings yet.',
                    style: AscentTextStyles.meta.copyWith(color: p.soft),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        TravelV2QuickAddBill(trip: trip),
        const SizedBox(height: 12),

        // Spend balance strip
        TravelV2Card(
          borderColor: p.leaf.withValues(alpha: .42),
          backgroundColor: p.leaf.withValues(alpha: .07),
          radius: 16,
          child: InkWell(
            key: const ValueKey('trip_spend_strip'),
            onTap: onOpenMoney,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${rupees(trip.total)} total',
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: p.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          netLine,
                          style: AscentTextStyles.meta.copyWith(
                            color: p.leafInk,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TravelV2Button(
                    'Split & bills ›',
                    compact: true,
                    primary: false,
                    onTap: onOpenMoney,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),

        const TravelV2SectionLabel('Your plan'),
        TravelV2Card(
          child: Column(
            children: [
              _PlanLinkRow(
                title: 'Days & places',
                subtitle: stopsCount == 0
                    ? 'Pick sights & build your day plan'
                    : '$stopsCount ${stopsCount == 1 ? 'spot' : 'spots'} planned',
                onTap: () => context.open('/travel/plan/places?id=${trip.id}'),
              ),
              Divider(height: 1, color: p.line),
              _PlanLinkRow(
                title: 'Checklist',
                subtitle: checkTotal == 0
                    ? 'Auto-built from tickets, weather & meds'
                    : '$checkDone of $checkTotal ready · push to Things',
                onTap: () => context.open('/travel/plan/lists?id=${trip.id}'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Edit Basics, Share, Report card & Delete live inside •••',
          textAlign: TextAlign.center,
          style: AscentTextStyles.meta.copyWith(color: p.soft, fontSize: 11.5),
        ),
      ],
    );
  }
}

/// Screen 6 — Live Trip Mode (on the day) & Going Home departure day view.
class _LiveTripBody extends ConsumerWidget {
  const _LiveTripBody({
    required this.trip,
    required this.bookings,
    required this.plan,
    required this.goingHome,
    required this.onOpenMoney,
  });

  final TripView trip;
  final List<BookingView> bookings;
  final TripPlan? plan;
  final bool goingHome;
  final VoidCallback onOpenMoney;

  Future<void> _openMore(BuildContext context) async {
    final to = await showAscentActionMenu<String>(
      context: context,
      title: 'On this trip',
      actions: [
        const AscentAction('papers', 'Papers and emergency', AppIcons.ticket),
        if (plan != null)
          const AscentAction('lists', 'Lists', AppIcons.checklist),
        const AscentAction(
          'place',
          'Add a place by name',
          AppIcons.addLocationAlt,
        ),
        const AscentAction('hub', 'Share with friends', AppIcons.share),
      ],
    );
    if (!context.mounted || to == null) return;
    if (to == 'place') {
      await showAddPlaceSheet(context, tripId: trip.id);
    } else {
      context.open('/travel/plan/$to?id=${trip.id}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final status = TripBookingStatus.of(trip, bookings);
    final anchor = status.stay?.row;
    final stops = plan?.stops ?? const [];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final path = ref.watch(tripPathProvider(trip.id)).value ?? const [];
    final todayPath = path
        .where(
          (pt) =>
              pt.at.year == today.year &&
              pt.at.month == today.month &&
              pt.at.day == today.day,
        )
        .toList();
    final todayStops = stops
        .where(
          (s) =>
              s.day != null &&
              s.day!.year == today.year &&
              s.day!.month == today.month &&
              s.day!.day == today.day,
        )
        .toList();
    final hasMap = TrailMap.has(todayPath, todayStops);
    final lastPt = todayPath.lastOrNull;

    return ListView(
      key: const ValueKey('trip_live_scroll'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s16,
        AppSpace.s20,
        AppSpace.s24,
      ),
      children: [
        if (goingHome && status.returnLeg != null) ...[
          TravelV2BoardingCard(
            booking: status.returnLeg!,
            badge: 'Return · Today',
            onTap: () =>
                context.open('/travel/booking?id=${status.returnLeg!.id}'),
            onCopyPnr: () {
              final refCode = status.returnLeg!.row.ref ?? '';
              if (refCode.isEmpty) return;
              Clipboard.setData(ClipboardData(text: refCode));
              AscentSnackBar.show(context, message: 'Copied PNR $refCode');
            },
            onOpenPdf: status.returnLeg!.files.isNotEmpty
                ? () => openOriginalTicket(
                    context,
                    ref,
                    status.returnLeg!.files.first,
                  )
                : null,
          ),
          const SizedBox(height: 14),
        ] else ...[
          NowPanel(trip: trip),
          const SizedBox(height: 12),
          if (hasMap) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 168,
                child: TrailMap(
                  path: todayPath,
                  stops: todayStops,
                  base: anchor?.lat != null && anchor?.lon != null
                      ? (anchor!.lat!, anchor.lon!)
                      : null,
                  here: lastPt != null ? (lastPt.lat, lastPt.lon) : null,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
        Row(
          children: [
            Expanded(
              child: _QuickLiveTile(
                key: const ValueKey('trip_here'),
                title: 'I’m here',
                subtitle: 'Save spot',
                onTap: () => showHereSheet(context),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickLiveTile(
                key: const ValueKey('trip_add_bill'),
                title: '+ Add bill',
                subtitle: '${rupees(trip.total)} spent',
                onTap: () => showBillSheet(context, tripId: trip.id),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickLiveTile(
                key: const ValueKey('trip_things'),
                title: 'More',
                subtitle: 'Papers & lists',
                onTap: () => _openMore(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _QuickLiveTile(
                title: 'Bookings',
                subtitle:
                    '${status.pdfCount} ${status.pdfCount == 1 ? 'PDF' : 'PDFs'} offline',
                onTap: () => context.open('/travel/v2/bookings?id=${trip.id}'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickLiveTile(
                title: 'Checklist',
                subtitle: goingHome ? 'Going home' : 'During',
                onTap: () => context.open(
                  '/travel/plan/lists?id=${trip.id}&tab=${goingHome ? 'home' : 'during'}',
                ),
              ),
            ),
          ],
        ),
        if (stops.isNotEmpty) ...[
          const SizedBox(height: 16),
          TravelV2SectionLabel(
            'Stops & distance',
            trailing: 'Plan ›',
            onTrailing: () => context.open('/travel/plan/days?id=${trip.id}'),
          ),
          TravelV2Card(
            child: Column(
              children: [
                for (final (i, s) in stops.take(6).indexed) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlaceInfoScreen(
                          name: s.name,
                          city: trip.trip.name,
                          about: s.about,
                          lat: s.lat,
                          lon: s.lon,
                          anchorName: anchor?.title,
                          anchorLat: anchor?.lat,
                          anchorLon: anchor?.lon,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            s.doneAt != null
                                ? AppIcons.checkCircle
                                : AppIcons.place,
                            size: 18,
                            color: s.doneAt != null ? p.leaf : p.soft,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.listRowTitle.copyWith(
                                    color: s.doneAt != null ? p.soft : p.ink,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (s.lat != null &&
                                    s.lon != null &&
                                    anchor?.lat != null &&
                                    anchor?.lon != null)
                                  Text(
                                    '${formatKmShort(haversineKm(anchor!.lat!, anchor.lon!, s.lat!, s.lon!))} from ${anchor.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: p.soft,
                                      fontSize: 11.2,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Icon(AppIcons.chevronRight, size: 17, color: p.soft),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        TravelV2QuickAddBill(trip: trip),
        const SizedBox(height: 12),
        if (goingHome)
          TravelV2Button(
            'End trip & view Report card ›',
            accentLeaf: true,
            onTap: () => endTrip(context, ref, trip.id),
          )
        else
          TravelV2Button(
            'Open Split & bills ›',
            primary: false,
            onTap: onOpenMoney,
          ),
      ],
    );
  }
}

/// Past Trip Archive detail opened from Screen 1's `Past` tab.
class _PastTripBody extends StatelessWidget {
  const _PastTripBody({
    required this.trip,
    required this.bookings,
    required this.stopsCount,
    required this.onOpenMoney,
  });

  final TripView trip;
  final List<BookingView> bookings;
  final int stopsCount;
  final VoidCallback onOpenMoney;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final allSettled = trip.settlements.isEmpty;
    final billCount = trip.expenses.where((e) => e.kind == 'expense').length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s16,
        AppSpace.s20,
        AppSpace.s24,
      ),
      children: [
        TravelV2Card(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            children: [
              _ArchiveStat(rupees(trip.total), 'Total spent'),
              _ArchiveStat('$stopsCount', 'Spots'),
              _ArchiveStat(
                allSettled ? 'Settled ✓' : '${trip.settlements.length} open',
                'Balances',
                leaf: allSettled,
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const TravelV2SectionLabel('Trip archive', trailing: 'Saved offline'),
        TravelV2Card(
          child: Column(
            children: [
              _PlanLinkRow(
                title: 'Report card & recap',
                subtitle: 'Shareable keepsake postcard',
                onTap: () => context.open('/travel/plan/story?id=${trip.id}'),
              ),
              Divider(height: 1, color: p.line),
              _PlanLinkRow(
                title: 'Bills & final split',
                subtitle:
                    '$billCount bills · ${allSettled ? 'everyone settled' : 'balances open'}',
                onTap: onOpenMoney,
              ),
              Divider(height: 1, color: p.line),
              _PlanLinkRow(
                title: 'Bookings & PDFs',
                subtitle:
                    '${bookings.where((b) => !b.cancelled && !isDocBooking(b)).length} saved tickets & stays',
                onTap: () => context.open('/travel/v2/bookings?id=${trip.id}'),
              ),
              Divider(height: 1, color: p.line),
              _PlanLinkRow(
                title: 'Places visited',
                subtitle: 'Open visits & photos',
                onTap: () => context.open('/travel/plan/places?id=${trip.id}'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        TravelV2Button(
          'Plan ${trip.trip.name} again ›',
          accentLeaf: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TripBasicsV2Screen(initialName: trip.trip.name),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArchiveStat extends StatelessWidget {
  const _ArchiveStat(
    this.value,
    this.label, {
    this.leaf = false,
    this.last = false,
  });
  final String value;
  final String label;
  final bool leaf;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Expanded(
      child: Container(
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(right: BorderSide(color: p.line)),
              ),
        child: Column(
          children: [
            Text(
              value,
              style: AscentTextStyles.cardTitle.copyWith(
                color: leaf ? p.leafInk : p.ink,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AscentTextStyles.meta.copyWith(
                color: p.soft,
                fontSize: 10.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBookingRow extends ConsumerWidget {
  const _MiniBookingRow({required this.icon, required this.booking});
  final IconData icon;
  final BookingView booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final from = booking.row.fromPlace ?? '';
    final to = booking.row.toPlace ?? '';
    final routeTitle = from.isNotEmpty && to.isNotEmpty
        ? '$from → $to'
        : booking.row.title;
    return InkWell(
      onTap: () => context.open('/travel/booking?id=${booking.id}'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: p.line.withValues(alpha: .55)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: p.leaf.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: p.leaf.withValues(alpha: .4)),
              ),
              child: Icon(icon, size: 15, color: p.leafInk),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    routeTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontSize: 13.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      DateFormat('d MMM').format(booking.row.startAt),
                      if (booking.row.number != null &&
                          booking.row.number!.isNotEmpty)
                        booking.row.number!,
                      if (booking.row.ref != null &&
                          booking.row.ref!.isNotEmpty)
                        booking.row.ref!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 11.2,
                    ),
                  ),
                ],
              ),
            ),
            if (booking.files.isNotEmpty)
              InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: () =>
                    openOriginalTicket(context, ref, booking.files.first),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: p.leaf),
                  ),
                  child: Text(
                    'PDF ›',
                    style: AscentTextStyles.meta.copyWith(
                      color: p.leafInk,
                      fontSize: 10.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              )
            else
              Icon(AppIcons.chevronRight, size: 16, color: p.soft),
          ],
        ),
      ),
    );
  }
}

class _QuickLiveTile extends StatelessWidget {
  const _QuickLiveTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelV2Card(
      radius: 14,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: p.ink,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: p.soft,
                  fontSize: 10.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanLinkRow extends StatelessWidget {
  const _PlanLinkRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.8,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 11.6,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              'Open ›',
              style: AscentTextStyles.meta.copyWith(
                color: p.ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared helper to end a trip and open its Report card.
Future<void> endTrip(BuildContext context, WidgetRef ref, String tripId) async {
  await ref.read(travelServiceProvider).endTrip(tripId);
  if (!context.mounted) return;
  AscentHaptics.mediumImpact();
  context.open('/travel/plan/story?id=$tripId');
}
