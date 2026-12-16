import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/travel/travel_story.dart';
import '../../core/travel/travel_split.dart';
import '../../shared/widgets/icon_tile.dart';
import 'trip_summary.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/utils/human_time.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_card.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'bill_sheet.dart';
import 'travel_screen.dart';
import 'booking/bookings_screen.dart';
import 'plan/plan_card.dart';
import 'travel_ui.dart';
import 'trip_sheet.dart';
import 'visit_sheet.dart';
import '../../shared/share/share_out.dart';

enum TripTab { plan, money, people, photos }

/// One trip: what to do next, then Timeline (places by day), Money (bills,
/// categories, who pays whom), People (food, drinks, paid and share) and
/// Photos. Edit, end, share and delete live in the More menu.
class TripScreen extends ConsumerStatefulWidget {
  const TripScreen({super.key, required this.id, this.tab = TripTab.plan});
  final String id;
  final TripTab tab;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  late TripTab _tab = widget.tab;

  Future<void> _more(TripView t) async {
    final action = await showAscentActionMenu<String>(
      context: context,
      title: t.trip.name,
      actions: [
        const AscentAction('edit', 'Edit trip and people', AppIcons.edit),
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
    if (action == 'edit') {
      await showTripSheet(context, editing: t);
      return;
    }
    if (action == 'end') {
      AscentHaptics.lightImpact();
      await ref.read(travelServiceProvider).endTrip(t.id);
      final ended = await ref.read(travelServiceProvider).trip(t.id);
      if (mounted && ended != null) await showTripSummary(context, ended);
      return;
    }
    if (action == 'summary') {
      await showTripSummary(context, t);
      return;
    }
    if (action == 'share') {
      await showShareMenu(context, tripSummaryText(t), title: 'Share trip');
      return;
    }
    AscentHaptics.mediumImpact();
    await ref.read(travelServiceProvider).deleteTrip(t.id);
    if (!mounted) return;
    Navigator.of(context).maybePop();
    AscentSnackBar.show(
      context,
      message: 'Trip deleted. Its places stay in Travel.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(tripProvider(widget.id));
    final t = trip.value;
    return AscentBackdrop(
      child: AscentScaffold(
        title: t?.trip.name ?? 'Trip',
        backgroundColor: Colors.transparent,
        actions: [
          if (t != null)
            AscentButton.icon(
              key: const ValueKey('trip_more'),
              icon: AppIcons.moreHoriz,
              tooltip: 'More',
              semanticLabel: 'Trip actions',
              onPressed: () => _more(t),
            ),
        ],
        body: t == null
            ? (trip.isLoading
                  ? const SizedBox.shrink()
                  : const EmptyState(
                      icon: AppIcons.luggage,
                      title: 'This trip was deleted',
                      subtitle: 'Its places are still in Travel.',
                    ))
            : LayoutBuilder(
                builder: (context, box) {
                  final tabs = AscentSegmentedControl<TripTab>(
                    segments: const [
                      AscentSegment(
                        key: ValueKey('tab_plan'),
                        value: TripTab.plan,
                        label: 'Timeline',
                      ),
                      AscentSegment(
                        key: ValueKey('tab_money'),
                        value: TripTab.money,
                        label: 'Money',
                      ),
                      AscentSegment(
                        key: ValueKey('tab_people'),
                        value: TripTab.people,
                        label: 'People',
                      ),
                      AscentSegment(
                        key: ValueKey('tab_photos'),
                        value: TripTab.photos,
                        label: 'Photos',
                      ),
                    ],
                    selected: _tab,
                    slim: true,
                    onChanged: (v) => setState(() => _tab = v),
                  );
                  final body = switch (_tab) {
                    TripTab.plan => _Plan(trip: t),
                    TripTab.money => _Money(trip: t),
                    TripTab.people => _People(trip: t),
                    TripTab.photos => _Photos(trip: t),
                  };
                  final roomy =
                      box.maxHeight >= 600 &&
                      MediaQuery.textScalerOf(context).scale(1) < 1.3;
                  if (!roomy) {
                    return ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.s16,
                        AppSpace.s8,
                        AppSpace.s16,
                        AppSpace.s40,
                      ),
                      children: [
                        _Header(trip: t),
                        _NextStep(trip: t),
                        TripBookingsRow(tripId: t.id),
                        TripPlanCard(trip: t),
                        const SizedBox(height: AppSpace.s16),
                        tabs,
                        const SizedBox(height: AppSpace.s16),
                        body,
                      ],
                    );
                  }
                  // One view: the trip's header and tabs stay put; the
                  // tab's content scrolls under them.
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.s16,
                      AppSpace.s8,
                      AppSpace.s16,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Header(trip: t),
                        _NextStep(trip: t),
                        TripBookingsRow(tripId: t.id),
                        TripPlanCard(trip: t),
                        const SizedBox(height: AppSpace.s12),
                        tabs,
                        const SizedBox(height: AppSpace.s12),
                        Expanded(
                          child: ScrollEdgeFade(
                            child: ListView(
                              key: const ValueKey('trip_tab_scroll'),
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.only(
                                bottom: AppSpace.s40,
                              ),
                              children: [body],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Dates, people, three numbers and the trip's next actions.
class _Header extends StatelessWidget {
  const _Header({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final day = trip.dayLabel(DateTime.now());
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    final owe = trip.myNet;
    return GlassCard(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (day != null)
            Text(
              'ON NOW · ${day.toUpperCase()}',
              style: AscentTextStyles.eyebrow.copyWith(
                color: travelTint(context),
              ),
            ),
          if (dates != null)
            Text(dates, style: AscentTextStyles.label.copyWith(color: t.label)),
          const SizedBox(height: AppSpace.s12),
          PeopleRow(names: [for (final p in trip.people) p.name]),
          const SizedBox(height: AppSpace.s12),
          Row(
            children: [
              TravelStat(
                value: rupees(trip.total),
                label: 'spent',
                color: t.money,
              ),
              const SizedBox(width: 8),
              TravelStat(
                value: rupees(trip.myShare),
                label: 'your share',
                color: t.action,
              ),
              const SizedBox(width: 8),
              TravelStat(
                value: owe.abs() < 0.01 ? 'Even' : rupees(owe.abs()),
                label: owe > 0.009
                    ? 'you owe'
                    : owe < -0.009
                    ? 'owed to you'
                    : 'all settled',
                color: owe > 0.009 ? t.warning : t.success,
              ),
            ],
          ),
          if (trip.trip.budget case final budget?) ...[
            const SizedBox(height: AppSpace.s12),
            _BudgetBar(spent: trip.total, budget: budget),
          ],
          const SizedBox(height: AppSpace.s16),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              AscentButton.primary(
                key: const ValueKey('trip_here'),
                label: 'I’m here',
                icon: AppIcons.myLocation,
                compact: true,
                onPressed: () => showHereSheet(context),
              ),
              AscentButton.secondary(
                key: const ValueKey('trip_add_bill'),
                label: 'Add bill',
                icon: AppIcons.receiptLong,
                compact: true,
                onPressed: () => showBillSheet(context, tripId: trip.id),
              ),
              AscentButton.secondary(
                key: const ValueKey('trip_add_place'),
                label: 'Add place',
                icon: AppIcons.addLocationAlt,
                compact: true,
                onPressed: () => showAddPlaceSheet(context, tripId: trip.id),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The trip day by day ("Day 2 · Sat 28 Nov"), each with the places saved
/// that day and their bills; days with nothing say so quietly.
class _Plan extends ConsumerWidget {
  const _Plan({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final t = context.tokens;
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
      for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
        days.add(DateTime(d.year, d.month, d.day));
      }
    }
    final ordered = days.toList()..sort();
    if (ordered.isEmpty) {
      return EmptyState.inline(
        icon: AppIcons.place,
        title: 'Tap I’m here at each stop to build the trip',
        actionLabel: 'Add a place',
        onAction: () => showAddPlaceSheet(context, tripId: trip.id),
        tint: travelTint(context),
      );
    }
    // Days with places get their own heading and card. Runs of empty days
    // fold into one quiet line ("Day 4–9 · ahead"), so a long trip never
    // repeats the same words down the page.
    final blocks = <(DateTime, DateTime?)>[];
    for (final day in ordered) {
      final empty = byDay[day] == null;
      if (empty && blocks.isNotEmpty) {
        final (first, last) = blocks.last;
        final prev = last ?? first;
        final prevEmpty = byDay[prev] == null;
        final sameSide = prev.isAfter(now) == day.isAfter(now);
        if (prevEmpty &&
            sameSide &&
            prev != now &&
            day != now &&
            day.difference(prev).inDays == 1) {
          blocks[blocks.length - 1] = (first, day);
          continue;
        }
      }
      blocks.add((day, null));
    }
    String dayNo(DateTime d) => '${d.difference(start!).inDays + 1}';
    final fmt = DateFormat('EEE d MMM');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (day, until) in blocks)
          if (byDay[day] == null && day != now)
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.s4,
                bottom: AppSpace.s16,
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (start != null)
                      TextSpan(
                        text: until == null
                            ? 'Day ${dayNo(day)} · '
                            : 'Day ${dayNo(day)}–${dayNo(until)} · ',
                        style: TextStyle(color: travelTint(context)),
                      ),
                    TextSpan(
                      text: until == null
                          ? fmt.format(day)
                          : '${fmt.format(day)} – ${fmt.format(until)}',
                    ),
                    TextSpan(
                      text: day.isAfter(now) ? '  ahead' : '  nothing saved',
                      style: TextStyle(color: t.labelTertiary),
                    ),
                  ],
                ),
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.s4,
                bottom: AppSpace.s8,
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (start != null)
                      TextSpan(
                        text: 'Day ${day.difference(start).inDays + 1} · ',
                        style: TextStyle(color: travelTint(context)),
                      ),
                    TextSpan(text: DateFormat('EEE d MMM').format(day)),
                    if (day == now)
                      TextSpan(
                        text: '  Today',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                  ],
                ),
                style: AscentTextStyles.section.copyWith(
                  color: t.label,
                  fontSize: 17,
                ),
              ),
            ),
            if (byDay[day] case final list?)
              GlassCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s16,
                  vertical: AppSpace.s4,
                ),
                child: Column(
                  children: [
                    for (final (i, v) in list.indexed) ...[
                      if (i > 0) Divider(height: 1, color: g.line),
                      VisitRowTile(
                        key: ValueKey('trip_visit_${v.id}'),
                        visit: v,
                        trailing: billByVisit[v.id] == null
                            ? null
                            : rupees(billByVisit[v.id]),
                      ),
                    ],
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(left: AppSpace.s4),
                child: Text(
                  'Nothing saved yet today.',
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ),
            const SizedBox(height: AppSpace.s20),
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
    final g = context.glass;
    final settle = trip.settlements;
    final bills = trip.expenses;
    final cats = trip.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _Metric(label: 'Total', value: rupees(trip.total)),
            ),
            const SizedBox(width: AppSpace.s12),
            Expanded(
              child: _Metric(label: 'Your share', value: rupees(trip.myShare)),
            ),
          ],
        ),
        if (cats.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s16),
          _Categories(entries: cats, total: trip.total),
        ],
        const SizedBox(height: AppSpace.s20),
        if (trip.people.length > 1) ...[
          Text(
            'Settle up',
            style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
          ),
          const SizedBox(height: AppSpace.s8),
          GlassCard(
            padding: const EdgeInsets.all(AppSpace.s16),
            child: settle.isEmpty
                ? Row(
                    children: [
                      Icon(AppIcons.checkCircle, color: g.successInk),
                      const SizedBox(width: AppSpace.s8),
                      Expanded(
                        child: Text(
                          'Everyone is even.',
                          style: AscentTextStyles.body.copyWith(color: g.ink),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final s in settle)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.s8),
                          // Wraps on narrow screens or large text, so the
                          // button never pushes the amount off screen.
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: AppSpace.s8,
                            runSpacing: AppSpace.s4,
                            children: [
                              Text(
                                '${_who(trip, s.from)} pay${s.from == trip.me?.id ? '' : 's'} ${s.to == trip.me?.id ? 'you' : trip.nameOf(s.to)} ${rupees(s.amount)}',
                                style: AscentTextStyles.body.copyWith(
                                  color: g.ink,
                                ),
                              ),
                              AscentButton.tonal(
                                key: ValueKey('trip_paid_${s.from}_${s.to}'),
                                label: 'Mark paid',
                                compact: true,
                                onPressed: () async {
                                  final travel = ref.read(
                                    travelServiceProvider,
                                  );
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
                        style: AscentTextStyles.caption.copyWith(
                          color: g.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.s12),
                      AscentButton.outlined(
                        key: const ValueKey('trip_share_text'),
                        label: 'Share',
                        icon: AppIcons.iosShare,
                        expanded: true,
                        onPressed: () => showShareMenu(
                          context,
                          tripSummaryText(trip),
                          title: 'Share trip',
                        ),
                      ),
                      const SizedBox(height: AppSpace.s8),
                      AscentButton.primary(
                        key: const ValueKey('trip_settle'),
                        label: 'Mark all settled',
                        expanded: true,
                        onPressed: () async {
                          final travel = ref.read(travelServiceProvider);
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
                    ],
                  ),
          ),
          const SizedBox(height: AppSpace.s20),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                'Bills',
                style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
              ),
            ),
            AscentButton.ghost(
              key: const ValueKey('trip_add_bill'),
              label: 'Add bill',
              icon: AppIcons.add,
              compact: true,
              onPressed: () => showBillSheet(context, tripId: trip.id),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s8),
        if (bills.isEmpty)
          EmptyState.inline(
            icon: AppIcons.receiptLong,
            title: 'Add a bill and Ascent works out who owes whom',
            actionLabel: 'Add bill',
            onAction: () => showBillSheet(context, tripId: trip.id),
            tint: travelTint(context),
          )
        else
          GlassCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s16,
              vertical: AppSpace.s4,
            ),
            child: Column(
              children: [
                for (final (i, b) in bills.indexed) ...[
                  if (i > 0) Divider(height: 1, color: g.line),
                  _BillRow(key: ValueKey('bill_${b.id}'), trip: trip, bill: b),
                ],
              ],
            ),
          ),
      ],
    );
  }

  static String _who(TripView t, String id) =>
      id == t.me?.id ? 'You' : t.nameOf(id);
}

class _BillRow extends ConsumerWidget {
  const _BillRow({super.key, required this.trip, required this.bill});
  final TripView trip;
  final TripExpenseRow bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final settlement = bill.kind == 'settlement';
    final payer = bill.paidBy == trip.me?.id ? 'you' : trip.nameOf(bill.paidBy);
    return Dismissible(
      key: ValueKey('dismiss_${bill.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpace.s16),
        color: g.errorInk.withValues(alpha: .12),
        child: Icon(AppIcons.deleteOutline, color: g.errorInk),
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
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bill.title,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: settlement ? g.inkSecondary : g.ink,
                    ),
                  ),
                  Text(
                    settlement
                        ? 'Pay-back · ${humanWhen(bill.at)}'
                        : 'Paid by $payer · ${humanWhen(bill.at)}',
                    style: AscentTextStyles.caption.copyWith(
                      color: g.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              rupees(bill.amount),
              style: AscentTextStyles.tabular(
                AscentTextStyles.body,
              ).copyWith(color: settlement ? g.inkSecondary : g.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return GlassCard(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AscentTextStyles.caption.copyWith(color: g.inkSecondary),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            value,
            style: AscentTextStyles.tabular(
              AscentTextStyles.pageTitle,
            ).copyWith(color: g.ink),
          ),
        ],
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
    final g = context.glass;
    final photos = ref.watch(tripPhotosProvider(trip.id)).value ?? const [];
    if (photos.isEmpty) {
      return EmptyState.inline(
        icon: AppIcons.photoLibrary,
        title: trip.visits.isEmpty
            ? 'Add a place, then attach its photos'
            : 'Open a place and tap Photos to attach some',
        tint: travelTint(context),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: photos.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: AppSpace.s4,
        crossAxisSpacing: AppSpace.s4,
      ),
      itemBuilder: (_, i) => GestureDetector(
        onTap: () => showVisitSheet(context, photos[i].visitId),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            File(photos[i].path),
            fit: BoxFit.cover,
            cacheWidth: 360,
            errorBuilder: (_, _, _) => Container(
              color: g.recessed,
              child: Icon(AppIcons.image, color: g.inkMuted),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one suggested step, as a card with a real button.
class _NextStep extends StatelessWidget {
  const _NextStep({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final step = nextTripStep(trip, DateTime.now());
    if (step == null) return const SizedBox.shrink();
    final t = context.tokens;
    final (label, icon, VoidCallback go) = switch (step.kind) {
      NextStepKind.addPlace => (
        'I’m here',
        AppIcons.myLocation,
        () => showHereSheet(context),
      ),
      NextStepKind.addBill => (
        'Add bill',
        AppIcons.receiptLong,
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
        AppIcons.editNote,
        () => showVisitSheet(context, step.visitId!),
      ),
      NextStepKind.settle => ('See who pays', AppIcons.payments, () {}),
      NextStepKind.endTrip => ('End trip', AppIcons.flag, () {}),
    };
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: Container(
        key: const ValueKey('trip_next_step'),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: t.actionTint,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(AppIcons.autoAwesome, size: 18, color: t.action),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                step.label,
                style: AscentTextStyles.row.copyWith(color: t.label),
              ),
            ),
            if (step.kind != NextStepKind.settle &&
                step.kind != NextStepKind.endTrip)
              AscentButton.primary(
                key: const ValueKey('trip_next_go'),
                label: label,
                icon: icon,
                compact: true,
                onPressed: go,
              )
            else if (step.kind == NextStepKind.endTrip)
              _EndTripButton(trip: trip),
          ],
        ),
      ),
    );
  }
}

class _EndTripButton extends ConsumerWidget {
  const _EndTripButton({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AscentButton.primary(
    key: const ValueKey('trip_end'),
    label: 'End trip',
    icon: AppIcons.flag,
    compact: true,
    onPressed: () async {
      final travel = ref.read(travelServiceProvider);
      await travel.endTrip(trip.id);
      final ended = await travel.trip(trip.id);
      if (context.mounted && ended != null) {
        await showTripSummary(context, ended);
      }
    },
  );
}

/// Spent against the budget, with the daily pace in words.
class _BudgetBar extends StatelessWidget {
  const _BudgetBar({required this.spent, required this.budget});
  final double spent, budget;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final share = (spent / budget).clamp(0.0, 1.0);
    final over = spent > budget;
    final color = over ? t.danger : (share > .85 ? t.warning : t.success);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                over
                    ? 'Over budget by ${rupees(spent - budget)}'
                    : '${rupees(budget - spent)} left of ${rupees(budget)}',
                key: const ValueKey('trip_budget_line'),
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: LinearProgressIndicator(
              value: share,
              color: color,
              backgroundColor: t.lineFaint,
            ),
          ),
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
    final t = context.tokens;
    final dark = context.glass.isDark;
    return GlassCard(
      key: const ValueKey('trip_categories'),
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        children: [
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  IconTile(
                    icon: billIcon(e.key.name),
                    tint: KindTints.of(e.key.name, dark: dark),
                    size: 30,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.key.label,
                                style: AscentTextStyles.row.copyWith(
                                  color: t.label,
                                ),
                              ),
                            ),
                            Text(
                              rupees(e.value),
                              style: AscentTextStyles.row.copyWith(
                                color: t.label,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: SizedBox(
                            height: 5,
                            child: LinearProgressIndicator(
                              value: total <= 0 ? 0 : e.value / total,
                              color: KindTints.of(e.key.name, dark: dark),
                              backgroundColor: t.lineFaint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Everyone on the trip: food, drinks, what they paid and their share.
class _People extends StatelessWidget {
  const _People({required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in trip.people)
          Container(
            key: ValueKey('trip_person_${p.name}'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.separator),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: travelTint(context).withValues(alpha: .15),
                  child: Text(
                    p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
                    style: AscentTextStyles.label.copyWith(
                      color: travelTint(context),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                      Text(
                        [
                          Diet.from(p.diet)?.label ?? 'Eats anything',
                          if (p.drinks) 'drinks',
                          'paid ${rupees(trip.paidBy(p.id))}',
                        ].join(' · '),
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      rupees(trip.shareOf(p.id)),
                      style: AscentTextStyles.value.copyWith(
                        color: t.label,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'share',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpace.s8),
        AscentButton.tonal(
          key: const ValueKey('trip_edit_people'),
          label: 'Add people or change food and drinks',
          icon: AppIcons.groups,
          expanded: true,
          onPressed: () =>
              showTripSheet(context, editing: trip, initialStep: 1),
        ),
      ],
    );
  }
}
