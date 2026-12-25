import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/database/app_database.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_money.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../bill_sheet.dart';
import '../booking/travel_look.dart';
import '../plan/plan_look.dart' show countOf;
import '../travel_ui.dart';

const _hiddenKey = 'travel_not_for_trip';

/// Payments Money keeps, newest first. Only read here.
final moneySeenProvider = StreamProvider.autoDispose<List<FinanceTransaction>>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.financeTransactionTable)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.date)])
        ..limit(400))
      .watch();
});

/// The Money tab of a trip: your own cost first, what is coming back, then
/// every bill by day.
class MoneyTab extends ConsumerStatefulWidget {
  const MoneyTab({super.key, required this.trip});
  final TripView trip;

  @override
  ConsumerState<MoneyTab> createState() => _MoneyTabState();
}

class _MoneyTabState extends ConsumerState<MoneyTab> {
  bool _mine = false;

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    final t = widget.trip;
    final bills = t.expenses.toList()..sort((a, b) => b.at.compareTo(a.at));
    final group = t.people.length > 1;
    final settle = t.settlements;
    if (bills.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            group
                ? 'Add the first bill. Everyone’s part is worked out for you.'
                : 'Add what you spend and see where it goes.',
            style: travelBody(context),
          ),
          _Seen(trip: t),
          const SizedBox(height: 14),
          TravelButton(
            'Add a bill',
            key: const ValueKey('money_add'),
            look: TravelButtonLook.honey,
            onTap: () => showBillSheet(context, tripId: t.id),
          ),
        ],
      );
    }
    final net = t.myNet;
    final days = <DateTime, List<TripExpenseRow>>{};
    for (final b in bills) {
      (days[DateTime(b.at.year, b.at.month, b.at.day)] ??= []).add(b);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your own cost', style: travelSmall(context)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            inr(t.myShare),
            key: const ValueKey('money_own'),
            style: travelHead(context, size: 46),
          ),
        ),
        Text(
          group ? 'of ${inr(t.total)} spent together' : 'on this trip so far',
          style: travelBody(context),
        ),
        const SizedBox(height: 14),
        _Where(cost: ownCost(t)),
        if (group) ...[
          const SizedBox(height: 14),
          TravelNote(
            tone: TravelTone.honey,
            child: Wrap(
              spacing: 28,
              runSpacing: 8,
              children: [
                for (final (a, v) in [
                  if (t.me != null) ('You paid out', t.paidBy(t.me!.id)),
                  if (net > .5) ('You still owe', net),
                  if (net < -.5) ('Coming back to you', -net),
                ])
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a, style: travelSmall(context)),
                      Text(inr(v), style: travelHead(context, size: 21)),
                    ],
                  ),
                if (net.abs() <= .5 && settle.isEmpty)
                  Text('Everyone is even.', style: travelStrong(context)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              key: const ValueKey('money_people_strip'),
              children: [
                for (final (i, p) in t.people.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _PersonNetPill(
                    name: p.isMe ? 'You' : p.name,
                    share: t.shareOf(p.id),
                    // Use t.balances so settlements/pay-backs are reflected live.
                    net: t.balances[p.id] ?? 0,
                    onTap: () => context.open(
                      '/travel/plan/bills?id=${t.id}&who=${p.id}',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        _Seen(trip: t),
        const SizedBox(height: 14),
        TravelButtons([
          TravelButton(
            'Add a bill',
            key: const ValueKey('money_add'),
            look: TravelButtonLook.honey,
            onTap: () => showBillSheet(context, tripId: t.id),
          ),
          if (group)
            TravelButton(
              settle.isEmpty ? 'Send the bills' : 'Settle up',
              key: const ValueKey('money_settle'),
              onTap: () => context.open(
                '/travel/plan/${settle.isEmpty ? 'bills' : 'settle'}?id=${t.id}',
              ),
            ),
        ]),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(child: Text('Every rupee', style: travelHead(context))),
            if (group)
              TravelRoundButton(
                key: const ValueKey('money_share_breakdown'),
                icon: AppIcons.share,
                label: 'Share breakdown',
                onTap: () => showShareMenu(
                  context,
                  _tripSplitSummary(t),
                  title: 'Share trip expenses',
                ),
              ),
          ],
        ),
        if (group) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (v, name) in const [
                (false, 'Full bills'),
                (true, 'My share'),
              ])
                TravelChip(
                  name,
                  key: ValueKey('money_mine_$v'),
                  on: _mine == v,
                  onTap: () => setState(() => _mine = v),
                ),
            ],
          ),
        ],
        for (final e in days.entries) ...[
          const SizedBox(height: 16),
          Text(
            DateFormat('EEE d MMM').format(e.key),
            style: travelSmall(context),
          ),
          for (final (i, b) in e.value.indexed)
            _Bill(
              key: ValueKey('bill_${b.id}'),
              trip: t,
              bill: b,
              mine: _mine,
              line: i < e.value.length - 1,
            ),
        ],
        const SizedBox(height: 8),
        Text(
          '${countOf(bills.where((b) => b.kind == 'expense').length, 'bill')}. Tap one to change it, swipe to remove.',
          style: travelSmall(context).copyWith(color: c.soft),
        ),
      ],
    );
  }
}

/// Your cost as one bar with its parts named under it.
class _Where extends StatelessWidget {
  const _Where({required this.cost});
  final Map<CostKind, double> cost;

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    Color of(CostKind k) => switch (k) {
      CostKind.travel => c.river,
      CostKind.stay => c.leaf,
      CostKind.food => c.honey,
      CostKind.rest => c.clay,
    };
    final parts = [
      for (final k in CostKind.values)
        if ((cost[k] ?? 0) > .5) (k, cost[k]!),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('trip_categories'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 14,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (k, v)) in parts.indexed) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    flex: (v * 100).round(),
                    child: ColoredBox(color: of(k)),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 22,
          runSpacing: 8,
          children: [
            for (final (k, v) in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: of(k),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text('${k.label}  ', style: travelBody(context)),
                  Text(inr(v), style: travelStrong(context)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// A payment Money saw that no bill covers: was it for the trip?
class _Seen extends ConsumerStatefulWidget {
  const _Seen({required this.trip});
  final TripView trip;

  @override
  ConsumerState<_Seen> createState() => _SeenState();
}

class _SeenState extends ConsumerState<_Seen> {
  @override
  Widget build(BuildContext context) {
    final prefs = ref.read(sharedPreferencesProvider);
    final hidden = {
      for (final x in prefs.getStringList(_hiddenKey) ?? const <String>[])
        ?int.tryParse(x),
    };
    final left = unbilled(
      widget.trip,
      ref.watch(moneySeenProvider).value ?? const [],
      hidden: hidden,
    );
    if (left.isEmpty) return const SizedBox.shrink();
    final x = left.first;
    Future<void> hide(Set<int> ids) async {
      await prefs.setStringList(_hiddenKey, [for (final i in ids) '$i']);
      if (mounted) setState(() {});
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TravelNote(
        key: const ValueKey('money_seen'),
        tone: TravelTone.sky,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${inr(x.amount)}, ${x.title}', style: travelStrong(context)),
            const SizedBox(height: 2),
            Text(
              [
                DateFormat('EEE d MMM, h:mm a').format(x.date),
                'seen by Money. Was it for the trip?',
                if (left.length > 1) '${left.length - 1} more after this',
              ].join(' · '),
              style: travelSmall(context),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TravelChip(
                  'Add it',
                  key: const ValueKey('money_seen_add'),
                  on: true,
                  onTap: () =>
                      showBillSheet(context, tripId: widget.trip.id, from: x),
                ),
                TravelChip(
                  'Not for the trip',
                  key: const ValueKey('money_seen_no'),
                  onTap: () async {
                    AscentHaptics.selectionClick();
                    await hide({...hidden, x.id});
                    if (!context.mounted) return;
                    AscentSnackBar.undo(
                      context,
                      message: 'Left out of the trip',
                      onUndo: () => hide(hidden),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Bill extends ConsumerWidget {
  const _Bill({
    super.key,
    required this.trip,
    required this.bill,
    required this.mine,
    required this.line,
  });
  final TripView trip;
  final TripExpenseRow bill;
  final bool mine, line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.travel;
    final back = bill.kind != 'expense';
    final part = trip.shares
        .where((s) => s.expenseId == bill.id && s.personId == trip.me?.id)
        .fold<double>(0, (a, s) => a + s.amount);
    final payer = bill.paidBy == trip.me?.id ? 'You' : trip.nameOf(bill.paidBy);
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
          message: back ? 'Payment removed' : 'Bill removed',
          onUndo: () => travel.deleteBill(bill.id, undo: true),
        );
      },
      child: TravelRow(
        line: line,
        leading: TravelIcon(
          back ? AppIcons.payments : billIcon(bill.category),
          tone: back
              ? TravelTone.leaf
              : switch (CostKind.of(bill.category)) {
                  CostKind.travel => TravelTone.sky,
                  CostKind.stay => TravelTone.leaf,
                  CostKind.food => TravelTone.honey,
                  CostKind.rest => TravelTone.clay,
                },
        ),
        title: bill.title,
        sub: back
            ? 'Pay-back'
            : trip.people.length < 2
            ? null
            : onlyFor(trip, bill, trip.me?.id)
            ? 'Only you'
            : '$payer paid',
        end: Text(
          back || !mine ? inr(bill.amount) : rupees(part),
          style: travelHead(
            context,
            size: 17.5,
          ).copyWith(color: back || (mine && part < .5) ? c.soft : c.ink),
        ),
        // A pay-back is a fact between two people; swipe takes it away.
        onTap: back ? null : () => showBillSheet(context, editing: bill),
      ),
    );
  }
}

/// Compact per-friend balance pill on the trip Money tab.
class _PersonNetPill extends StatelessWidget {
  const _PersonNetPill({
    required this.name,
    required this.share,
    required this.net,
    required this.onTap,
  });

  final String name;
  final double share;
  final double net;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    final even = net.abs() <= 0.5;
    final label = even
        ? 'Even'
        : net > 0
        ? '+${inr(net)}'
        : '-${inr(-net)}';
    final tone = even ? c.soft : (net > 0 ? c.leafInk : c.clay);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: travelStrong(context)),
            Text(
              '${inr(share)} · $label',
              style: travelSmall(context).copyWith(color: tone),
            ),
          ],
        ),
      ),
    );
  }
}

String _tripSplitSummary(TripView t) {
  String who(String? id) {
    if (id == null) return 'Someone';
    if (id == t.me?.id) return 'Me';
    return t.nameOf(id);
  }

  final lines = <String>[
    '*${t.trip.name} — Expense split*',
    'Total spent: ${inr(t.total)}',
    '',
    '*Per person*',
    for (final p in t.people)
      '• ${p.isMe ? 'Me' : p.name}: share ${inr(t.shareOf(p.id))}, paid ${inr(t.paidBy(p.id))}',
    if (t.settlements.isNotEmpty) ...[
      '',
      '*To settle*',
      for (final s in t.settlements)
        '• ${who(s.from)} pays ${who(s.to)} ${inr(s.amount)}',
    ] else ...[
      '',
      'Everyone is even.',
    ],
  ];
  return lines.join('\n');
}
