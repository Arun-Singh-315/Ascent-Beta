import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/finance/fin_types.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import 'add_transaction_sheet.dart';
import 'budgets_goals_screen.dart';
import 'money_activity.dart';
import 'money_charts_screen.dart';
import 'money_data.dart';
export 'money_data.dart' show tripsIn;
import 'money_leaving.dart';
import 'money_more_screens.dart';
import 'money_payment_screen.dart';
import 'money_review.dart';
import 'money_sort_screen.dart';
import 'money_sources_screen.dart';

enum _LedgerTab { all, sorted, unsorted }

/// Money — Bank-style clean ledger (23 Dec 2026):
/// - Compact summary card upfront (no wasted half-screen big number)
/// - Period (`This week / This month / This year`) tucked behind dropdown pill
/// - 3-way filter: `All` (transactions + SIPs/repeats inline), `Sorted`
///   (smart defaults + active categories), `Unsorted (N)` (1-tap quick tag)
/// - Zero stock charts on main screen; Analytics lives on `MoneyChartsScreen`.
class MoneyScreen extends ConsumerStatefulWidget {
  const MoneyScreen({super.key});

  @override
  ConsumerState<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends ConsumerState<MoneyScreen> {
  _LedgerTab _tab = _LedgerTab.all;
  bool _showAllRows = false;

  String _periodLabel(MoneyPeriod p) => switch (p) {
    MoneyPeriod.week => 'This week',
    MoneyPeriod.month => 'This month',
    MoneyPeriod.year => 'This year',
  };

  Future<void> _pickPeriod(MoneyPeriod current) async {
    final choice = await showAscentActionMenu<MoneyPeriod>(
      context: context,
      title: 'Timeline',
      actions: const [
        AscentAction(MoneyPeriod.week, 'This week', AppIcons.calendarToday),
        AscentAction(MoneyPeriod.month, 'This month', AppIcons.calendarMonth),
        AscentAction(MoneyPeriod.year, 'This year', AppIcons.calendarMonth),
      ],
    );
    if (choice == null || choice == current) return;
    AscentHaptics.selectionClick();
    ref.read(moneyPeriodProvider.notifier).set(choice);
  }

  Future<void> _openMenu() async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Money',
      actions: const [
        AscentAction('charts', 'Charts & insights', AppIcons.barChart),
        AscentAction('budgets', 'Budgets & goals', AppIcons.savings),
        AscentAction('subs', 'Bills & SIPs', AppIcons.repeat),
        AscentAction('accounts', 'Accounts', AppIcons.accountBalance),
        AscentAction('sources', 'Automatic (SMS & alerts)', AppIcons.inbox),
        AscentAction('history', 'Full history', AppIcons.history),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'charts':
        pushMoney(context, const MoneyChartsScreen());
      case 'budgets':
        pushMoney(context, const BudgetsGoalsScreen());
      case 'subs':
        pushMoney(context, const MoneySubscriptionsScreen());
      case 'accounts':
        pushMoney(context, const MoneyAccountsScreen());
      case 'sources':
        pushMoney(context, const MoneySourcesScreen());
      case 'history':
        context.push('/history?module=money');
    }
  }

  Future<void> _quickCategorize(FinanceTransaction tx, String category) async {
    AscentHaptics.selectionClick();
    final engine = await ref.read(finEngineProvider.future);
    await engine.setCategory(tx.id, category);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: 'Sorted ${tx.title} → $category',
      actionLabel: 'Undo',
      onAction: () => engine.unsort([tx.id]),
    );
  }

  /// Smart top 3 quick-sort categories: 3 necessary starter defaults plus
  /// promoting the user's most-used recent categories automatically.
  List<String> _smartQuickCategories(List<FinanceTransaction> txns) {
    const defaults = [
      FinCategory.groceries,
      FinCategory.food,
      FinCategory.bills,
    ];
    final counts = <String, int>{};
    for (final x in txns) {
      final c = x.category;
      if (c.isNotEmpty &&
          c != FinCategory.other &&
          c != FinCategory.income &&
          c != FinCategory.refunds &&
          c != FinCategory.transfers) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final ranked = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <String>[];
    for (final e in ranked.take(2)) {
      out.add(e.key);
    }
    for (final d in defaults) {
      if (out.length >= 3) break;
      if (!out.contains(d)) out.add(d);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final period = ref.watch(moneyPeriodProvider);
    final now = DateTime.now();
    final range = MoneyRange.of(period, now);
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    final budget = ref.watch(overallBudgetStreamProvider).value;
    final reviews = ref.watch(finReviewItemsProvider).value ?? const [];
    final o = MoneyOverview.build(
      period,
      range,
      txns,
      monthlyBudget: budget?.monthlyLimit,
    );
    final year = [
      for (final x in ref.watch(allTxnsProvider).value ?? const [])
        if (x.date.isAfter(now.subtract(const Duration(days: 400))))
          x as FinanceTransaction,
    ];
    final toSort = unsorted(o.current);
    final unsortedCount = toSort.length + reviews.length;
    final quickCats = _smartQuickCategories(year);
    final verdict = moneyVerdict(o, period, money);

    return MoneyScaffold(
      title: 'Money',
      actions: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AscentButton.secondary(
            key: const ValueKey('money_period_picker'),
            label: '${_periodLabel(period)} ▾',
            compact: true,
            onPressed: () => _pickPeriod(period),
          ),
        ),
        AscentButton.icon(
          key: const ValueKey('money_menu'),
          icon: AppIcons.moreHoriz,
          tooltip: 'Money options',
          onPressed: _openMenu,
        ),
      ],
      floatingActionButton: AscentButton.primary(
        key: const ValueKey('money_add'),
        label: 'Add',
        icon: AppIcons.add,
        onPressed: () => AddTransactionSheet.show(context),
      ),
      body: ListView(
        key: const ValueKey('money_scroll'),
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          96,
        ),
        children: [
          // 1. Compact bank-style summary card (100% on-card, no wasted space)
          AscentCard(
            key: const ValueKey('money_summary'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _MetricPair(
                        keyName: const ValueKey('money_spent'),
                        label: 'Spent',
                        value: o.now.spentMinor == 0
                            ? '–'
                            : money(o.now.spentMinor),
                        color: t.label,
                      ),
                    ),
                    Container(width: 1, height: 34, color: t.separator),
                    const SizedBox(width: 14),
                    Expanded(
                      child: o.budgetLeftMinor != null
                          ? _MetricPair(
                              label: o.budgetLeftMinor! >= 0 ? 'Left' : 'Over',
                              value: money(o.budgetLeftMinor!.abs()),
                              color: o.budgetLeftMinor! >= 0
                                  ? t.success
                                  : t.danger,
                            )
                          : _MetricPair(
                              label: 'In',
                              value: o.now.incomeMinor == 0
                                  ? '–'
                                  : money(o.now.incomeMinor),
                              color: t.success,
                            ),
                    ),
                  ],
                ),
                if (verdict != null || o.now.incomeMinor > 0) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: t.separator),
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (verdict != null)
                        '${verdict.before}${verdict.change}${verdict.after}',
                      if (o.now.incomeMinor > 0)
                        'Net ${money(o.now.netMinor)} after spending',
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),

          // 2. Clean 3-way filter: All | Sorted | Unsorted (N)
          AscentSegmentedControl<_LedgerTab>(
            key: const ValueKey('money_ledger_tabs'),
            selected: _tab,
            onChanged: (next) {
              AscentHaptics.selectionClick();
              setState(() => _tab = next);
            },
            segments: [
              const AscentSegment(value: _LedgerTab.all, label: 'All'),
              const AscentSegment(value: _LedgerTab.sorted, label: 'Sorted'),
              AscentSegment(
                value: _LedgerTab.unsorted,
                label: unsortedCount > 0
                    ? 'Unsorted ($unsortedCount)'
                    : 'Unsorted',
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s12),

          // 3. Unified bank-style card content
          if (txns.isEmpty && reviews.isEmpty && year.isEmpty)
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: EmptyState.inline(
                key: const ValueKey('money_empty'),
                icon: AppIcons.accountBalanceWallet,
                title: 'No transactions yet',
                actionLabel: 'Add an expense',
                onAction: () => AddTransactionSheet.show(context),
              ),
            )
          else
            switch (_tab) {
              _LedgerTab.all => _buildAllCard(context, o, year),
              _LedgerTab.sorted => _buildSortedCard(context, o),
              _LedgerTab.unsorted => _buildUnsortedCard(
                context,
                toSort,
                reviews,
                quickCats,
              ),
            },
        ],
      ),
    );
  }

  Widget _buildAllCard(
    BuildContext context,
    MoneyOverview o,
    List<FinanceTransaction> year,
  ) {
    final t = context.tokens;
    final list = _showAllRows ? o.current : o.current.take(20).toList();
    final repeats = ref.watch(leavingNowProvider).take(3).toList();

    return AscentCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (repeats.isNotEmpty) ...[
            Text(
              'UPCOMING · SIP & BILLS',
              style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < repeats.length; i++) ...[
              if (i > 0) Divider(height: 1, color: t.separator),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            repeats[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            '${repeats[i].kind == LeaveKind.sip ? 'SIP' : 'Repeat'} · ${DateFormat('d MMM').format(repeats[i].on)}',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (repeats[i].amountMinor != null)
                      Text(
                        money(repeats[i].amountMinor!),
                        style: AscentTextStyles.tabular(
                          AscentTextStyles.label,
                        ).copyWith(color: t.labelSecondary),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Divider(height: 1, color: t.separator),
            const SizedBox(height: 12),
          ],
          Text(
            'TRANSACTIONS',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s16),
              child: Text(
                'No transactions in this period.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            )
          else
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) Divider(height: 1, color: t.separator),
              _LedgerRow(
                tx: list[i],
                onTap: () =>
                    pushMoney(context, MoneyPaymentScreen(id: list[i].id)),
              ),
            ],
          if (o.current.length > 20) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: AscentButton.ghost(
                label: _showAllRows
                    ? 'Show less'
                    : 'View all ${o.current.length}',
                compact: true,
                onPressed: () => setState(() => _showAllRows = !_showAllRows),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: t.separator),
          InkWell(
            key: const ValueKey('money_open_charts'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => pushMoney(context, const MoneyChartsScreen()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'View charts & insights',
                      style: AscentTextStyles.label.copyWith(color: t.action),
                    ),
                  ),
                  Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortedCard(BuildContext context, MoneyOverview o) {
    final t = context.tokens;
    final byCat = <String, int>{};
    for (final tx in o.current) {
      final line = FinEngine.lineOf(tx);
      if (line.kind == FinKind.income || tx.category == FinCategory.other) {
        continue;
      }
      byCat[tx.category] = (byCat[tx.category] ?? 0) + line.amountMinor;
    }
    // Always keep necessary starter categories visible when empty so users
    // see the clean structure; otherwise show active categories sorted high→low.
    final entries = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return AscentCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'BY CATEGORY',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 6),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s16),
              child: Text(
                'Categorised spending will appear here once you sort your payments.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            )
          else
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) Divider(height: 1, color: t.separator),
              InkWell(
                onTap: () => pushMoney(
                  context,
                  MoneyTransactionsScreen(category: entries[i].key),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          entries[i].key,
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ),
                      Text(
                        money(entries[i].value),
                        style: AscentTextStyles.tabular(
                          AscentTextStyles.label,
                        ).copyWith(color: t.label),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        AppIcons.chevronRight,
                        size: 16,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildUnsortedCard(
    BuildContext context,
    List<FinanceTransaction> toSort,
    List<FinReviewItem> reviews,
    List<String> quickCats,
  ) {
    final t = context.tokens;
    if (toSort.isEmpty && reviews.isEmpty) {
      return AscentCard(
        padding: const EdgeInsets.all(AppSpace.s16),
        child: Text(
          'Everything is sorted. New or uncategorised payments will show here.',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      );
    }
    return AscentCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reviews.isNotEmpty) ...[
            InkWell(
              key: const ValueKey('money_found'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => openMoneyReview(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${reviews.length} detected in SMS & apps',
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            'Tap to confirm or dismiss',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      AppIcons.chevronRight,
                      size: 18,
                      color: t.labelTertiary,
                    ),
                  ],
                ),
              ),
            ),
            if (toSort.isNotEmpty) Divider(height: 1, color: t.separator),
          ],
          for (var i = 0; i < toSort.length; i++) ...[
            if (i > 0) Divider(height: 1, color: t.separator),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          toSort[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        money(FinEngine.lineOf(toSort[i]).amountMinor),
                        style: AscentTextStyles.tabular(
                          AscentTextStyles.label,
                        ).copyWith(color: t.label),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in quickCats)
                        AscentButton.secondary(
                          label: c.split(' ').first,
                          compact: true,
                          onPressed: () => _quickCategorize(toSort[i], c),
                        ),
                      AscentButton.ghost(
                        label: 'More…',
                        compact: true,
                        onPressed: () =>
                            pushMoney(context, const MoneySortScreen()),
                      ),
                    ],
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

class _MetricPair extends StatelessWidget {
  const _MetricPair({
    this.keyName,
    required this.label,
    required this.value,
    required this.color,
  });

  final Key? keyName;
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
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            key: keyName,
            style: AscentTextStyles.tabular(
              AscentTextStyles.bigNumber,
            ).copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.tx, required this.onTap});
  final FinanceTransaction tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final line = FinEngine.lineOf(tx);
    final isIncome = line.kind == FinKind.income;
    final sign = isIncome ? '+' : '−';
    final date = DateFormat('d MMM').format(tx.date);
    final cat = tx.category.isEmpty ? 'Unsorted' : tx.category;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  Text(
                    '$cat · $date',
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
              '$sign${money(line.amountMinor)}',
              style: AscentTextStyles.tabular(
                AscentTextStyles.label,
              ).copyWith(color: isIncome ? t.success : t.label),
            ),
          ],
        ),
      ),
    );
  }
}
