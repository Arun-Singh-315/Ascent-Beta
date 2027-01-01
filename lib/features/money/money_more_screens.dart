import '../../core/services/haptics.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_summary.dart';
import '../../core/finance/fin_types.dart';
import '../../core/finance/people_ledger.dart';
import '../../core/finance/scheduled_payment.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/motion/ascent_motion.dart';
import '../../app/theme/surface_tokens.dart';
import '../../core/utils/time_groups.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'money_activity.dart';
import 'money_data.dart';
import 'money_leaving.dart';
import 'people_ledger_sheet.dart';
import 'scheduled_payments_sheet.dart';

Future<void> pushMoney(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

/// Every transaction ever recorded (newest first).
final allTxnsProvider = StreamProvider.autoDispose<List<FinanceTransaction>>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.financeTransactionTable)..orderBy([
        (t) => drift.OrderingTerm.desc(t.date),
        (t) => drift.OrderingTerm.desc(t.id),
      ]))
      .watch();
});

enum _Filter { all, spent, income, refunds, moved }

/// All transactions: search, a filter, day groups.
class MoneyTransactionsScreen extends ConsumerStatefulWidget {
  const MoneyTransactionsScreen({super.key, this.category, this.search});

  /// Only this category (opened from Categories).
  final String? category;

  /// Starts with this search (opened from a subscription).
  final String? search;

  @override
  ConsumerState<MoneyTransactionsScreen> createState() =>
      _MoneyTransactionsScreenState();
}

class _MoneyTransactionsScreenState
    extends ConsumerState<MoneyTransactionsScreen> {
  _Filter _filter = _Filter.all;
  late String _q = widget.search ?? '';
  late final _search = TextEditingController(text: widget.search ?? '');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _keep(FinanceTransaction t) {
    final l = FinEngine.lineOf(t);
    if (widget.category != null && l.category != widget.category) return false;
    final ok = switch (_filter) {
      _Filter.all => true,
      _Filter.spent => l.kind.isSpending,
      _Filter.income => l.kind == FinKind.income,
      _Filter.refunds => l.kind.reducesSpending,
      _Filter.moved =>
        l.kind == FinKind.transfer ||
            l.kind == FinKind.cardBillPayment ||
            l.kind == FinKind.investment,
    };
    if (!ok) return false;
    if (_q.isEmpty) return true;
    final q = _q.toLowerCase();
    return t.title.toLowerCase().contains(q) ||
        t.category.toLowerCase().contains(q) ||
        (t.notes ?? '').toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allTxnsProvider).value ?? const [];
    final shown = all.where(_keep).toList();
    var spent = 0, income = 0;
    for (final x in shown) {
      final l = FinEngine.lineOf(x);
      if (l.currency != 'INR') continue;
      if (l.kind.isSpending) spent += l.amountMinor;
      if (l.kind.reducesSpending) spent -= l.amountMinor;
      if (l.kind == FinKind.income) income += l.amountMinor;
    }
    final now = DateTime.now();
    final groups = groupByTime(shown, (x) => x.date, now);
    return MoneyScaffold(
      title: widget.category ?? 'Transactions',
      body: CustomScrollView(
        key: const ValueKey('money_transactions'),
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: AppTextField(
                    key: const ValueKey('money_search'),
                    controller: _search,
                    hintText: 'Search, e.g. Swiggy',
                    prefixIcon: const Icon(AppIcons.search),
                    onChanged: (v) => setState(() => _q = v.trim()),
                  ),
                ),
                if (widget.category == null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpace.s12),
                      child: Wrap(
                        spacing: AppSpace.s8,
                        runSpacing: AppSpace.s8,
                        children: [
                          for (final (f, label) in const [
                            (_Filter.all, 'All'),
                            (_Filter.spent, 'Debits'),
                            (_Filter.income, 'Credits'),
                            (_Filter.refunds, 'Refunds'),
                            (_Filter.moved, 'Transfers'),
                          ])
                            AppChip(
                              key: ValueKey('money_filter_${f.name}'),
                              label: label,
                              height: 44,
                              isSelected: _filter == f,
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() => _filter = f);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
                if (shown.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: AppSpace.s32),
                      child: EmptyState.inline(
                        icon: AppIcons.search,
                        title: 'Nothing here',
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: _StatementHeroCard(
                      count: shown.length,
                      spentMinor: spent,
                      incomeMinor: widget.category == null ? income : null,
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpace.s16),
                  ),
                ],
                CalmGroups(
                  groups: [
                    for (final (i, g) in groups.indexed)
                      CalmGroup(
                        id: g.id,
                        title: g.title,
                        count: g.items.length,
                        trailing: _spent(g.items),
                        // Older months wait folded, unless searched for.
                        folded: i > 3 && _q.isEmpty,
                        row: (_, i) => MoneyTxnRow(
                          tx: g.items[i],
                          showDate: g.id != 'today' && g.id != 'yesterday',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "₹1,240 spent", or nothing when more came back than went out.
  static String _spent(List<FinanceTransaction> txns) {
    var spent = 0;
    for (final x in txns) {
      final l = FinEngine.lineOf(x);
      if (l.currency != 'INR') continue;
      if (l.kind.isSpending) spent += l.amountMinor;
      if (l.kind.reducesSpending) spent -= l.amountMinor;
    }
    return spent > 0 ? '${money(spent)} spent' : '';
  }
}

/// Monetary bank-statement summary card for Transactions: clear Net Flow,
/// semantic Outflow / Inflow colors, hairline dividers, and generous breathing
/// room above the grouped statement rows.
class _StatementHeroCard extends StatelessWidget {
  const _StatementHeroCard({
    required this.count,
    required this.spentMinor,
    this.incomeMinor,
  });

  final int count;
  final int spentMinor;
  final int? incomeMinor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasIncome = incomeMinor != null;
    final netMinor = (incomeMinor ?? 0) - spentMinor;
    final primaryValue = hasIncome
        ? (netMinor >= 0 ? '+${money(netMinor)}' : '-${money(netMinor.abs())}')
        : money(spentMinor);
    final primaryLabel = hasIncome ? 'NET FLOW' : 'TOTAL SPENT';
    final primaryColor = hasIncome
        ? (netMinor >= 0 ? t.success : t.danger)
        : t.label;

    return Container(
      key: const ValueKey('money_statement_hero'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  primaryLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: t.recessed,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count ${count == 1 ? 'entry' : 'entries'}',
                  style: AscentTextStyles.caption.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              primaryValue,
              style: AscentTextStyles.tabular(AscentTextStyles.bigNumber)
                  .copyWith(
                    color: primaryColor,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
            ),
          ),
          if (hasIncome) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: t.separator),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Spent',
                          style: AscentTextStyles.caption.copyWith(
                            color: t.labelTertiary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            spentMinor > 0 ? '-${money(spentMinor)}' : '₹0',
                            style:
                                AscentTextStyles.tabular(
                                  AscentTextStyles.label,
                                ).copyWith(
                                  color: spentMinor > 0 ? t.danger : t.label,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(width: 24, thickness: 1, color: t.separator),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Income',
                          style: AscentTextStyles.caption.copyWith(
                            color: t.labelTertiary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            incomeMinor! > 0 ? '+${money(incomeMinor!)}' : '₹0',
                            style:
                                AscentTextStyles.tabular(
                                  AscentTextStyles.label,
                                ).copyWith(
                                  color: incomeMinor! > 0 ? t.success : t.label,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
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
        ],
      ),
    );
  }
}

/// Categories in one card: each with its coloured tile, name and share,
/// the amount bold at the end, and a slim bar in its colour.
class CategoryBars extends StatelessWidget {
  const CategoryBars({
    super.key,
    required this.summary,
    this.limit,
    this.onTap,
    this.embedded = false,
  });
  final FinSummary summary;
  final int? limit;
  final ValueChanged<String>? onTap;

  /// When true, renders rows directly without an inner card (avoids card-in-card nesting).
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final entries = summary.byCategory.entries.toList();
    final shown = limit == null ? entries : entries.take(limit!).toList();
    final top = entries.isEmpty ? 1 : entries.first.value;
    final total = summary.byCategory.values.fold<int>(0, (a, b) => a + b);
    final rows = [
      for (final e in shown)
        GroupedRow(
          key: ValueKey('money_category_${e.key}'),
          leading: CategoryTile(e.key, size: 36),
          title: e.key,
          subtitle:
              '${(e.value * 100 / (total == 0 ? 1 : total)).round()}% of spending',
          onTap: onTap == null ? null : () => onTap!(e.key),
          below: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: e.value / top,
              minHeight: 5,
              backgroundColor: t.recessed,
              color: categoryTint(context, e.key),
            ),
          ),
          trailing: GroupedRow.value(context, money(e.value)),
        ),
    ];
    if (embedded) {
      return Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 52,
                color: t.separator.withValues(alpha: 0.7),
              ),
            rows[i],
          ],
        ],
      );
    }
    return GroupedList(indent: 64, rows: rows);
  }
}

/// Recurring payments found in the last year, with what they cost a month
/// and a reminder before the next one.
class MoneySubscriptionsScreen extends ConsumerWidget {
  const MoneySubscriptionsScreen({super.key});

  static String _due(DateTime next) {
    final now = DateTime.now();
    final days = DateTime(
      next.year,
      next.month,
      next.day,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (days < 0) return 'due';
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days < 7) return 'in $days days';
    return DateFormat('d MMM').format(next);
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, Recurring r) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: '${r.title} · ${money(r.amountMinor)}',
      actions: const [
        AscentAction(
          'remind',
          'Remind me a day before',
          AppIcons.notificationsNone,
        ),
        AscentAction('payments', 'See its payments', AppIcons.receiptLong),
        AscentAction(
          'stop',
          'Not a bill · Remove',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!context.mounted || pick == null) return;
    if (pick == 'remind') return _remind(context, ref, r);
    if (pick == 'stop') {
      final choices = ref.read(leavingChoicesProvider.notifier);
      final prev = ref.read(leavingChoicesProvider);
      final key = (r.latest.merchantKey ?? r.title).trim().toLowerCase();
      final synthetic = Leaving(
        key: key,
        name: r.title,
        on: r.next,
        kind: LeaveKind.bill,
        amountMinor: r.amountMinor,
        everyDays: r.everyDays,
      );
      await choices.stop(synthetic);
      if (!context.mounted) return;
      showUndoSnackbar(
        context,
        message: 'Removed ${r.title} from bills',
        onUndo: () => choices.restore(prev),
      );
      return;
    }
    await pushMoney(context, MoneyTransactionsScreen(search: r.title));
  }

  Future<void> _remind(BuildContext context, WidgetRef ref, Recurring r) async {
    AscentHaptics.lightImpact();
    final at = DateTime(
      r.next.year,
      r.next.month,
      r.next.day,
      10,
    ).subtract(const Duration(days: 1));
    await ref
        .read(databaseProvider)
        .reminderDao
        .insertReminder(
          ReminderTableCompanion.insert(
            title: '${r.title} due tomorrow (${money(r.amountMinor)})',
            scheduledAt: at.isBefore(DateTime.now())
                ? DateTime.now().add(const Duration(hours: 1))
                : at,
            isActive: const drift.Value(true),
            alertSyncPending: const drift.Value(true),
          ),
        );
    if (context.mounted) {
      AscentSnackBar.show(
        context,
        message: 'Reminder set for ${DateFormat('d MMM').format(at)}',
        icon: AppIcons.notificationsActive,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final now = DateTime.now();
    final scheduled = ref.watch(scheduledPaymentsProvider);
    final activeScheduled = scheduled.where((p) => !p.settled).toList();
    final settledScheduled = scheduled.where((p) => p.settled).toList();
    final totals = scheduledMonthlyTotals(scheduled);

    final all = ref.watch(allTxnsProvider).value ?? const [];
    final from = now.subtract(const Duration(days: 400));
    final choices = ref.watch(leavingChoicesProvider);
    final autoDetectedBills = ref
        .watch(leavingNowProvider)
        .where((l) => !l.key.startsWith('sched:'))
        .toList();
    final found =
        detectRecurring([
          for (final x in all)
            if (x.date.isAfter(from)) x,
        ], now).where((r) {
          final k = (r.latest.merchantKey ?? r.title).trim().toLowerCase();
          return !choices.stopped.containsKey(k);
        }).toList();
    final monthly = found.fold<int>(0, (a, r) => a + r.monthlyMinor);

    return MoneyScaffold(
      title: 'Bills & SIPs',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
        children: [
          // ── Scheduled Commitments Summary + Quick-Add Strip ─────────────
          AscentEntrance(
            index: 0,
            child: AscentTonalCard(
              radius: 22,
              padding: const EdgeInsets.all(16),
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
                              'SCHEDULED COMMITMENTS',
                              style: AscentTextStyles.eyebrow.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              totals.totalMinor > 0
                                  ? '${money(totals.totalMinor)} / mo'
                                  : 'Track SIPs, cards & dues',
                              key: const ValueKey('money_sched_total'),
                              style: AscentTextStyles.tabular(
                                AscentTextStyles.nowTitle,
                              ).copyWith(color: t.label),
                            ),
                          ],
                        ),
                      ),
                      AscentButton.primary(
                        key: const ValueKey('money_sched_add'),
                        label: 'Add',
                        icon: AppIcons.add,
                        compact: true,
                        onPressed: () => showScheduledPaymentSheet(context),
                      ),
                    ],
                  ),
                  if (totals.totalMinor > 0) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _CommitMetric(
                            label: 'SIPs',
                            value: totals.sipMinor > 0
                                ? money(totals.sipMinor)
                                : '–',
                            color: t.money,
                          ),
                        ),
                        Expanded(
                          child: _CommitMetric(
                            label: 'Cards & Bills',
                            value: totals.billsMinor > 0
                                ? money(totals.billsMinor)
                                : '–',
                            color: t.warning,
                          ),
                        ),
                        Expanded(
                          child: _CommitMetric(
                            label: 'People',
                            value: totals.peopleMinor > 0
                                ? money(totals.peopleMinor)
                                : '–',
                            color: t.action,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),

          if (activeScheduled.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'UPCOMING (${activeScheduled.length})',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 8),
            for (final item in activeScheduled)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ScheduledPaymentRow(item: item, now: now),
              ),
          ],

          if (settledScheduled.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'SETTLED (${settledScheduled.length})',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 8),
            for (final item in settledScheduled.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ScheduledPaymentRow(item: item, now: now),
              ),
          ],

          const SizedBox(height: 20),
          _PeopleLedgerSection(now: now),

          if (autoDetectedBills.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'AUTO-DETECTED & SMS (${autoDetectedBills.length})',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'Found from bank messages or past payments. Remove any wrong entry anytime.',
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
            const SizedBox(height: 8),
            for (final bill in autoDetectedBills)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _AutoDetectedBillRow(bill: bill, now: now),
              ),
          ],

          const SizedBox(height: 20),
          Text(
            'DETECTED FROM HISTORY',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 8),
          if (found.isEmpty)
            const EmptyState.inline(
              icon: AppIcons.repeat,
              title: 'No repeating payments found yet',
            )
          else ...[
            Text(
              '${money(monthly)} a month across ${found.length} ${found.length == 1 ? 'payment' : 'payments'}',
              key: const ValueKey('money_subs_total'),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 10),
            GroupedList(
              rows: [
                for (final r in found)
                  GroupedRow(
                    key: ValueKey('money_sub_${r.title}'),
                    leading: CategoryTile(r.category, size: 36),
                    title: r.title,
                    subtitle: r.cadence,
                    onTap: () => _menu(context, ref, r),
                    trailing: GroupedRow.value(
                      context,
                      money(r.amountMinor),
                      caption: _due(r.next),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AutoDetectedBillRow extends ConsumerWidget {
  const _AutoDetectedBillRow({required this.bill, required this.now});
  final Leaving bill;
  final DateTime now;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    AscentHaptics.mediumImpact();
    final notifier = ref.read(leavingChoicesProvider.notifier);
    final prev = ref.read(leavingChoicesProvider);
    await notifier.stop(bill);
    if (!context.mounted) return;
    showUndoSnackbar(
      context,
      message: 'Removed ${bill.name}',
      onUndo: () => notifier.restore(prev),
    );
  }

  Future<void> _markPaid(BuildContext context, WidgetRef ref) async {
    AscentHaptics.lightImpact();
    final notifier = ref.read(leavingChoicesProvider.notifier);
    final prev = ref.read(leavingChoicesProvider);
    await notifier.markDone(bill);
    if (!context.mounted) return;
    showUndoSnackbar(
      context,
      message: 'Marked ${bill.name} done',
      onUndo: () => notifier.restore(prev),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final failed = bill.kind == LeaveKind.failed;
    final tint = failed ? t.danger : (bill.fromSms ? t.warning : t.action);
    final source = bill.fromSms ? 'From SMS' : 'Auto-detected';
    final when = leavingWhen(bill, now);
    final what = leavingWhat(bill);
    return AscentTonalCard(
      key: ValueKey('auto_bill_${bill.id}'),
      radius: 18,
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      onTap: () async {
        final pick = await showAscentActionMenu<String>(
          context: context,
          title:
              '${bill.name}${bill.amountMinor != null ? ' · ${money(bill.amountMinor!)}' : ''}',
          actions: [
            const AscentAction('paid', 'Mark paid / Skip once', AppIcons.check),
            const AscentAction(
              'payments',
              'See matching payments',
              AppIcons.receiptLong,
            ),
            const AscentAction(
              'remove',
              'Wrong entry · Remove',
              AppIcons.deleteOutline,
              destructive: true,
            ),
          ],
        );
        if (!context.mounted || pick == null) return;
        if (pick == 'paid') return _markPaid(context, ref);
        if (pick == 'remove') return _remove(context, ref);
        await pushMoney(context, MoneyTransactionsScreen(search: bill.name));
      },
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              failed ? AppIcons.warningAmber : AppIcons.receiptLong,
              size: 18,
              color: tint,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bill.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.label.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '$source · $what · $when',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: failed ? t.danger : t.labelSecondary,
                    fontSize: 11.8,
                  ),
                ),
                if (bill.amountMinor != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    money(bill.amountMinor!),
                    style: AscentTextStyles.tabular(AscentTextStyles.label)
                        .copyWith(
                          color: failed ? t.danger : t.label,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: ValueKey('auto_bill_paid_${bill.id}'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => _markPaid(context, ref),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: t.success.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Paid',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.success,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: ValueKey('auto_bill_delete_${bill.id}'),
                tooltip: 'Remove wrong bill',
                icon: Icon(AppIcons.deleteOutline, size: 19, color: t.danger),
                onPressed: () => _remove(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CommitMetric extends StatelessWidget {
  const _CommitMetric({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            color: t.labelTertiary,
            fontSize: 11.5,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.tabular(AscentTextStyles.label).copyWith(
            color: value == '–' ? t.labelTertiary : color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ScheduledPaymentRow extends ConsumerWidget {
  const _ScheduledPaymentRow({required this.item, required this.now});
  final ScheduledPayment item;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final tint = scheduledKindColor(context, item.kind);
    final days = daysUntilPayment(item, now);
    final urgent = !item.settled && days <= 1;
    final dueColor = item.settled
        ? t.labelTertiary
        : days < 0
        ? t.danger
        : urgent
        ? t.warning
        : t.labelSecondary;

    return AscentTonalCard(
      key: ValueKey('sched_row_${item.id}'),
      radius: 18,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      onTap: () => showScheduledPaymentSheet(context, editing: item),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: item.settled ? 0.08 : 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              scheduledKindIcon(item.kind),
              size: 18,
              color: item.settled ? t.labelTertiary : tint,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.label.copyWith(
                    color: item.settled ? t.labelTertiary : t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${item.kind.shortLabel} · ${item.repeat.label} · ${formatDueShort(item, now)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: dueColor,
                    fontSize: 12,
                    fontWeight: urgent ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                item.amountMinor > 0 ? money(item.amountMinor) : '–',
                style: AscentTextStyles.tabular(AscentTextStyles.label)
                    .copyWith(
                      color: item.settled ? t.labelTertiary : t.label,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              if (!item.settled) ...[
                const SizedBox(height: 4),
                InkWell(
                  key: ValueKey('sched_paid_${item.id}'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () async {
                    AscentHaptics.lightImpact();
                    final notifier = ref.read(
                      scheduledPaymentsProvider.notifier,
                    );
                    final (prev, txId) = await notifier.markPaid(item);
                    if (!context.mounted) return;
                    showUndoSnackbar(
                      context,
                      message: item.repeat == ScheduledRepeat.once
                          ? '${item.title} marked paid & logged'
                          : '${item.title} paid · moved to next cycle',
                      onUndo: () => notifier.undoPaid(prev, txId),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: t.success.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Paid',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.success,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The accounts and cards Ascent has seen, with this month's spending on
/// each.
class MoneyAccountsScreen extends ConsumerWidget {
  const MoneyAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(_accountsProvider).value ?? const [];
    final range = MoneyRange.of(MoneyPeriod.month, DateTime.now());
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    int spentOn(String last4) {
      var v = 0;
      for (final x in txns) {
        if (x.accountLast4 != last4 || x.date.isBefore(range.from)) continue;
        final l = FinEngine.lineOf(x);
        if (l.kind.isSpending) v += l.amountMinor;
        if (l.kind.reducesSpending) v -= l.amountMinor;
      }
      return v < 0 ? 0 : v;
    }

    return MoneyScaffold(
      title: 'Accounts',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          if (accounts.isEmpty)
            const EmptyState.inline(
              icon: AppIcons.accountBalance,
              title: 'Accounts appear once bank SMS or alerts are on',
            )
          else
            GroupedList(
              rows: [
                for (final a in accounts)
                  GroupedRow(
                    key: ValueKey('money_account_${a.key}'),
                    leading: GroupedRow.tile(context, switch (a.type) {
                      'card' => AppIcons.creditCard,
                      'wallet' => AppIcons.accountBalanceWallet,
                      _ => AppIcons.accountBalance,
                    }),
                    title: a.last4 == 'WLT'
                        ? (a.bank ?? 'Wallet')
                        : '${a.bank ?? 'Account'} ••${a.last4}',
                    subtitle: switch (a.type) {
                      'card' => 'Card',
                      'wallet' => 'Wallet',
                      _ => 'Bank account',
                    },
                    trailing: GroupedRow.value(
                      context,
                      money(spentOn(a.last4)),
                      caption: 'this month',
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

final _accountsProvider = StreamProvider.autoDispose<List<FinAccount>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.finAccountTable,
  )..orderBy([(a) => drift.OrderingTerm.asc(a.bank)])).watch();
});

class _PeopleLedgerSection extends ConsumerWidget {
  const _PeopleLedgerSection({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final entries = ref.watch(peopleLedgerProvider);
    final open = entries.where((e) => !e.isSettled).toList();
    final net = peopleNetSummary(entries);
    final bigText = MediaQuery.textScalerOf(context).scale(1) > 1.35;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'LENT & BORROWED',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.labelSecondary,
                ),
              ),
            ),
            AscentButton.secondary(
              key: const ValueKey('ledger_add_btn'),
              label: 'Add',
              icon: AppIcons.add,
              compact: true,
              onPressed: () => showPeopleLedgerSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (open.isEmpty)
          AscentTonalCard(
            padding: const EdgeInsets.all(14),
            onTap: () => showPeopleLedgerSheet(context),
            child: Row(
              children: [
                Icon(AppIcons.personOutline, size: 18, color: t.labelSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Track money lent or borrowed with due-date reminders.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ),
              ],
            ),
          )
        else ...[
          AscentTonalCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: bigText
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        'Owed to me: ${money(net.owedToMeMinor)}',
                        style: AscentTextStyles.body.copyWith(
                          color: t.success,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'I owe: ${money(net.iOweMinor)}',
                        style: AscentTextStyles.body.copyWith(
                          color: t.warning,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Owed to me · ${money(net.owedToMeMinor)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.success,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'I owe · ${money(net.iOweMinor)}',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.warning,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 8),
          for (final e in open)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AscentTonalCard(
                key: ValueKey('ledger_row_${e.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                onTap: () => showPeopleLedgerSheet(context, editing: e),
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
                                e.person,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.body.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                [
                                  e.direction.label,
                                  if (e.dueDate != null)
                                    formatLedgerDueShort(e.dueDate!, now),
                                  if (e.note.isNotEmpty) e.note,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          money(e.remainingMinor),
                          style: AscentTextStyles.body.copyWith(
                            color: e.direction == LedgerDirection.lent
                                ? t.success
                                : t.warning,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: AscentButton.outlined(
                        label: e.direction == LedgerDirection.lent
                            ? 'Mark received'
                            : 'Mark paid',
                        compact: true,
                        onPressed: () => showLedgerSettleSheet(context, ref, e),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
