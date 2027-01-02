import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../bill_sheet.dart';
import '../money/settle_screens.dart';
import '../v3/metro_ticket_scan_screen.dart';
import 'travel_chrome.dart';

/// Scalable multi-bill ledger (`/travel/bills?id=`) designed for 2–60+ bills:
/// - Pinned compact summary strip (`Total`, `Budget`, `Settle` when crew > 1).
/// - Search (appears at 6+ bills) + purpose-aware category filter pills.
/// - Collapsible day-grouped ledger with flush-right tabular `₹amount`.
/// - Pinned footer: `Scan / Metro` + `+ Add bill`.
class TripBillsScreen extends ConsumerStatefulWidget {
  const TripBillsScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<TripBillsScreen> createState() => _TripBillsScreenState();
}

class _TripBillsScreenState extends ConsumerState<TripBillsScreen> {
  final _searchCtrl = TextEditingController();
  String _category = 'all';
  String _query = '';
  final Set<String> _collapsedDays = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    if (trip == null) {
      return const TravelPageShell(
        title: 'Bills',
        body: Center(child: Text('Trip not found.')),
      );
    }

    final allBills = trip.expenses.where((e) => e.kind != 'settlement').toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final total = allBills.fold<double>(0, (s, e) => s + e.amount);
    final budget = trip.trip.budget;
    final hasCrew = trip.people.length > 1;
    final categories = ['all', ...it.purpose.billCategories];

    final filtered = allBills.where((b) {
      final cat = (b.category ?? 'other').toLowerCase();
      final catOk = _category == 'all' || cat == _category.toLowerCase();
      final q = _query.trim().toLowerCase();
      final queryOk =
          q.isEmpty || b.title.toLowerCase().contains(q) || cat.contains(q);
      return catOk && queryOk;
    }).toList();

    final dayFmt = DateFormat('EEE, d MMM');
    final groups = <String, List<TripExpenseRow>>{};
    for (final b in filtered) {
      final key = dayFmt.format(b.at);
      (groups[key] ??= []).add(b);
    }

    final curCode = it.currencyCode;
    String money(double v) => formatTripMoney(v, currencyCode: curCode);
    final settlements = trip.settlements;

    return TravelPageShell(
      eyebrow: trip.trip.name,
      title: 'Bills & split',
      trailing: [
        TextButton(
          onPressed: () async {
            final picked = await showAscentFrostedDialog<String>(
              context: context,
              builder: (ctx) => AscentDialog(
                title: 'Trip currency',
                contentWidget: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final code in kTripCurrencySymbols.keys)
                      TravelQuickChip(
                        label: '$code (${tripCurrencySymbol(code).trim()})',
                        selected: curCode == code,
                        onTap: () => Navigator.pop(ctx, code),
                      ),
                  ],
                ),
                actions: [
                  AscentButton.outlined(
                    label: 'Cancel',
                    compact: true,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            );
            if (picked != null && picked != curCode) {
              await ref
                  .read(tripItineraryProvider(trip.id).notifier)
                  .setCurrency(picked);
            }
          },
          child: Text(
            curCode,
            style: AscentTextStyles.meta.copyWith(
              color: t.action,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (hasCrew)
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettleScreen(id: trip.id),
              ),
            ),
            child: Text(
              'Settle',
              style: AscentTextStyles.label.copyWith(color: t.action),
            ),
          ),
      ],
      footer: Row(
        children: [
          Expanded(
            child: AscentButton.tonal(
              label: hasCrew && settlements.isNotEmpty
                  ? 'Settle'
                  : 'Scan receipt',
              onPressed: () {
                if (hasCrew && settlements.isNotEmpty) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SettleScreen(id: trip.id),
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MetroTicketScanScreen(
                        tripId: trip.id,
                        initialKind: TripTransitKind.cab,
                      ),
                    ),
                  );
                }
              },
            ),
          ),
          const SizedBox(width: AppSpace.s8),
          Expanded(
            child: AscentButton.primary(
              label: '+ Add bill',
              onPressed: () => showBillSheet(context, tripId: trip.id),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),
          // Harbor Navy spend hero card on pure Apple white.
          TravelHeroCard(
            padding: const EdgeInsets.all(AppSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL SPENT',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: context.travel.heroMuted,
                              letterSpacing: 0.9,
                            ),
                          ),
                          Text(
                            money(total),
                            style: AscentTextStyles.tabular(
                              AscentTextStyles.bigNumber,
                            ).copyWith(color: context.travel.heroInk),
                          ),
                        ],
                      ),
                    ),
                    TravelHeroPill(
                      label:
                          '${allBills.length} ${allBills.length == 1 ? 'bill' : 'bills'}',
                    ),
                  ],
                ),
                if (budget != null && budget > 0) ...[
                  const SizedBox(height: AppSpace.s10),
                  TravelMiniProgress(
                    value: (total / budget).clamp(0.0, 1.0),
                    color: total > budget ? t.danger : context.travel.heroInk,
                    trackColor: context.travel.heroInk.withValues(alpha: 0.2),
                    height: 6,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    total > budget
                        ? '${money(total - budget)} over ${money(budget)} budget'
                        : '${money(budget - total)} left of ${money(budget)} budget',
                    style: AscentTextStyles.meta.copyWith(
                      color: context.travel.heroMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Upfront Group Split Balance card (surfaces existing `settleUp()`!).
          if (hasCrew && settlements.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s10),
            TravelWhiteCard(
              tinted: true,
              borderColor: t.action.withValues(alpha: 0.35),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s12,
                vertical: AppSpace.s10,
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SettleScreen(id: trip.id),
                ),
              ),
              child: Row(
                children: [
                  Icon(AppIcons.swapHoriz, size: 18, color: t.action),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${settlements.length} group balance${settlements.length == 1 ? '' : 's'} to settle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TravelTag(label: 'Settle', tone: TravelTagTone.accent),
                ],
              ),
            ),
          ],

          if (allBills.length >= 6) ...[
            const SizedBox(height: AppSpace.s10),
            AppTextField(
              controller: _searchCtrl,
              hintText: 'Search bills',
              prefixIcon: const Icon(AppIcons.search),
              onChanged: (v) => setState(() => _query = v),
            ),
          ],

          // Purpose-tailored category filter strip.
          if (allBills.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s10),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final c = categories[i];
                  final selected = _category == c;
                  final label = c == 'all'
                      ? 'All'
                      : c[0].toUpperCase() + c.substring(1);
                  return TravelQuickChip(
                    label: label,
                    selected: selected,
                    onTap: () {
                      AscentHaptics.selectionClick();
                      setState(() => _category = c);
                    },
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: AppSpace.s10),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: TravelWhiteCard(
                        tinted: true,
                        padding: const EdgeInsets.all(AppSpace.s20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              AppIcons.receiptLong,
                              color: t.action,
                              size: 32,
                            ),
                            const SizedBox(height: AppSpace.s10),
                            Text(
                              allBills.isEmpty
                                  ? 'No bills logged yet'
                                  : 'No matching bills',
                              textAlign: TextAlign.center,
                              style: AscentTextStyles.cardTitle.copyWith(
                                color: t.label,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              allBills.isEmpty
                                  ? 'Track cabs, metro fares, stays, and meals as you go.'
                                  : 'Try clearing your filter or search.',
                              textAlign: TextAlign.center,
                              style: AscentTextStyles.body.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: AppSpace.s16),
                    itemCount: groups.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpace.s10),
                    itemBuilder: (_, idx) {
                      final entry = groups.entries.elementAt(idx);
                      final collapsed = _collapsedDays.contains(entry.key);
                      final daySum = entry.value.fold<double>(
                        0,
                        (s, b) => s + b.amount,
                      );
                      return TravelWhiteCard(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.s4,
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() {
                                  if (!_collapsedDays.add(entry.key)) {
                                    _collapsedDays.remove(entry.key);
                                  }
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.s12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        entry.key,
                                        style: AscentTextStyles.label.copyWith(
                                          color: t.labelSecondary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      money(daySum),
                                      style: AscentTextStyles.tabular(
                                        AscentTextStyles.label,
                                      ).copyWith(color: t.label),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      collapsed
                                          ? AppIcons.chevronRight
                                          : AppIcons.expandMore,
                                      size: 18,
                                      color: t.labelTertiary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (!collapsed)
                              for (final bill in entry.value) ...[
                                Divider(height: 1, color: context.travel.line),
                                InkWell(
                                  onTap: () => showBillSheet(
                                    context,
                                    tripId: trip.id,
                                    editing: bill,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpace.s12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                bill.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AscentTextStyles.label
                                                    .copyWith(color: t.label),
                                              ),
                                              Text(
                                                bill.category ?? 'other',
                                                style: AscentTextStyles.meta
                                                    .copyWith(
                                                      color: t.labelSecondary,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: AppSpace.s8),
                                        Text(
                                          money(bill.amount),
                                          style: AscentTextStyles.tabular(
                                            AscentTextStyles.label,
                                          ).copyWith(color: t.label),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
