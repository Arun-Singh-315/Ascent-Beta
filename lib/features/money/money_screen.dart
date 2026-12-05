import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/history_action.dart';
import 'add_transaction_sheet.dart';
import 'budgets_goals_screen.dart';
import 'money_activity.dart';
import 'money_data.dart';
import 'money_more_screens.dart';
import 'money_review.dart';
import 'money_sources_screen.dart';

/// Money: how much went out, where it went, what came in, and what Ascent
/// found on its own. Summary first; every part opens its detail.
class MoneyScreen extends ConsumerWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(moneyPeriodProvider);
    final range = MoneyRange.of(period, DateTime.now());
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    final budget = ref.watch(overallBudgetStreamProvider).value;
    final reviews = ref.watch(finReviewItemsProvider).value ?? const [];
    final o = MoneyOverview.build(
      period,
      range,
      txns,
      monthlyBudget: budget?.monthlyLimit,
    );
    var foundSpent = 0;
    for (final r in reviews) {
      if (r.found.direction == 'debit' && r.found.currency == 'INR') {
        foundSpent += r.found.amountMinor;
      }
    }
    return MoneyScaffold(
      title: 'Money',
      actions: [
        AscentButton.icon(
          key: const ValueKey('money_sources'),
          icon: AppIcons.inbox,
          tooltip: 'Automatic money',
          semanticLabel: 'Automatic money from bank SMS and payment apps',
          onPressed: () => openMoneySources(context),
        ),
        const HistoryAction(module: 'money'),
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
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [
          AscentSegmentedControl<MoneyPeriod>(
            key: const ValueKey('money_period'),
            segments: const [
              AscentSegment(value: MoneyPeriod.week, label: 'Week'),
              AscentSegment(value: MoneyPeriod.month, label: 'Month'),
              AscentSegment(value: MoneyPeriod.year, label: 'Year'),
            ],
            selected: period,
            onChanged: (p) {
              HapticFeedback.selectionClick();
              ref.read(moneyPeriodProvider.notifier).set(p);
            },
          ),
          const SizedBox(height: 24),
          _Hero(o: o, period: period),
          if (reviews.isNotEmpty) ...[
            const SizedBox(height: 20),
            _Found(count: reviews.length, spentMinor: foundSpent),
          ],
          const SizedBox(height: 28),
          if (txns.isEmpty && reviews.isEmpty)
            EmptyState(
              key: const ValueKey('money_empty'),
              icon: AppIcons.accountBalanceWallet,
              title: 'Your money, at a glance',
              subtitle:
                  'Add what you spend, or let Ascent read your bank SMS and payment apps for you.',
              actionLabel: 'Add an expense',
              onAction: () => AddTransactionSheet.show(context),
            )
          else ...[
            AscentCard.solid(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: _Chart(o: o, period: period),
            ),
            const SizedBox(height: 28),
            _Heading(
              'Where your money goes',
              action: 'All',
              actionKey: 'money_categories_all',
              onAction: () => pushMoney(context, const MoneyCategoriesScreen()),
            ),
            const SizedBox(height: 4),
            if (o.now.byCategory.isEmpty)
              const EmptyState.inline(
                icon: AppIcons.pieChartOutline,
                title: 'No spending in this period',
              )
            else
              CategoryBars(
                summary: o.now,
                limit: 4,
                onTap: (c) =>
                    pushMoney(context, MoneyTransactionsScreen(category: c)),
              ),
            const SizedBox(height: 24),
            _Heading(
              'Activity',
              action: 'See all',
              actionKey: 'money_activity_all',
              onAction: () =>
                  pushMoney(context, const MoneyTransactionsScreen()),
            ),
            if (o.current.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: EmptyState.inline(
                  icon: AppIcons.receiptLong,
                  title: 'Nothing in this period yet',
                ),
              )
            else
              MoneyDayGroups(txns: o.current, limit: 8),
          ],
          const SizedBox(height: 28),
          const _More(),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.o, required this.period});
  final MoneyOverview o;
  final MoneyPeriod period;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final words = switch (period) {
      MoneyPeriod.week => ('this week', 'last week'),
      MoneyPeriod.month => ('this month', 'last month'),
      MoneyPeriod.year => ('this year', 'last year'),
    };
    final trend = o.trend;
    final left = o.budgetLeftMinor;
    String? perDay;
    if (period == MoneyPeriod.month && left != null && left > 0) {
      final now = DateTime.now();
      final days = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
      perDay =
          'Up to ${money((left / days).floor())} a day keeps you on budget';
    }
    final nothing = o.now.spentMinor == 0 && o.now.incomeMinor == 0;
    // The trend as a small pill: down is good (green), up is a heads-up.
    Widget? pill;
    final change = o.changeMinor;
    if (o.prev.spentMinor > 0 && change != 0) {
      final down = change < 0;
      final c = down ? t.success : t.warning;
      pill = Container(
        key: const ValueKey('money_trend'),
        padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
        decoration: BoxDecoration(
          color: c.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              down ? AppIcons.arrowDownward : AppIcons.arrowUpward,
              size: 14,
              color: c,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${trend != null ? '${(trend.abs() * 100).round()}%' : money(change.abs())} vs ${words.$2}',
                style: AscentTextStyles.tabular(
                  AscentTextStyles.meta,
                ).copyWith(color: c, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    }
    return AscentCard.solid(
      key: const ValueKey('money_summary'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Side by side when there is room; the pill wraps under the
          // label on a narrow phone or with large text.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                'Spent ${words.$1}',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              ?pill,
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              o.now.spentMinor == 0 ? '–' : money(o.now.spentMinor),
              key: const ValueKey('money_spent'),
              style: AscentTextStyles.tabular(AscentTextStyles.heroNumber)
                  .copyWith(
                    color: t.label,
                    fontSize: 42,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.2,
                  ),
            ),
          ),
          if (perDay != null) ...[
            const SizedBox(height: 8),
            Text(
              perDay,
              key: const ValueKey('money_per_day'),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
          const SizedBox(height: 14),
          Divider(
            height: 1,
            thickness: 1,
            color: t.separator.withValues(alpha: .7),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Stat(
                    label: 'Income',
                    value: o.now.incomeMinor == 0
                        ? '–'
                        : money(o.now.incomeMinor),
                    k: 'money_income',
                    color: o.now.incomeMinor > 0 ? t.success : null,
                  ),
                ),
                VerticalDivider(
                  width: 24,
                  thickness: 1,
                  color: t.separator.withValues(alpha: .7),
                ),
                Expanded(
                  child: _Stat(
                    label: 'Net',
                    value: nothing
                        ? '–'
                        : '${o.now.netMinor < 0 ? '−' : '+'}${money(o.now.netMinor.abs())}',
                    k: 'money_net',
                    color: o.now.netMinor < 0 ? t.danger : null,
                  ),
                ),
                VerticalDivider(
                  width: 24,
                  thickness: 1,
                  color: t.separator.withValues(alpha: .7),
                ),
                Expanded(
                  child: left == null
                      ? _Stat(
                          label: 'Budget',
                          value: 'Set',
                          k: 'money_budget',
                          color: t.action,
                          onTap: () =>
                              pushMoney(context, const BudgetsGoalsScreen()),
                        )
                      : _Stat(
                          label: left < 0 ? 'Over budget' : 'Budget left',
                          value: money(left.abs()),
                          k: 'money_budget',
                          color: left < 0 ? t.danger : null,
                          onTap: () =>
                              pushMoney(context, const BudgetsGoalsScreen()),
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

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.k,
    this.color,
    this.onTap,
  });
  final String label, value, k;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              key: ValueKey(k),
              style: AscentTextStyles.tabular(AscentTextStyles.value).copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: color ?? t.label,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: t.labelTertiary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: body,
    );
  }
}

/// "4 payments to check · ₹2,450 found": opens the review.
class _Found extends StatelessWidget {
  const _Found({required this.count, required this.spentMinor});
  final int count, spentMinor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      key: const ValueKey('money_found'),
      onTap: () => openMoneyReview(context),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: t.actionTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(AppIcons.sparkleFill, color: t.action, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count ${count == 1 ? 'payment' : 'payments'} to check',
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
                Text(
                  spentMinor > 0
                      ? '${money(spentMinor)} found in your SMS and apps'
                      : 'Found in your SMS and apps',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(AppIcons.chevronRight, color: t.labelTertiary),
        ],
      ),
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({required this.o, required this.period});
  final MoneyOverview o;
  final MoneyPeriod period;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final maxV = o.bars.fold<int>(0, (a, b) => b > a ? b : a);
    final top = maxV == 0 ? 1.0 : maxV * 1.15;
    final now = DateTime.now();
    final current = switch (period) {
      MoneyPeriod.week => now.weekday - 1,
      MoneyPeriod.month => now.day - 1,
      MoneyPeriod.year => now.month - 1,
    };
    final every = o.bars.length > 12 ? 5 : 1;
    return Semantics(
      label: 'Spending chart',
      child: SizedBox(
        key: const ValueKey('money_chart'),
        height: 150,
        child: BarChart(
          BarChartData(
            maxY: top,
            alignment: BarChartAlignment.spaceBetween,
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              topTitles: const AxisTitles(),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  getTitlesWidget: (v, meta) {
                    final i = v.toInt();
                    if (i % every != 0 && i != o.bars.length - 1) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        o.barLabels[i],
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                          fontSize: 11,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => t.raised,
                getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                  money(rod.toY.round()),
                  AscentTextStyles.meta.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            barGroups: [
              for (final (i, v) in o.bars.indexed)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: v.toDouble(),
                      width: o.bars.length > 12 ? 6 : 14,
                      borderRadius: BorderRadius.circular(4),
                      color: i == current
                          ? t.action
                          : t.action.withValues(alpha: .35),
                      // Tracks only when bars are few (week, year); a
                      // month of empty tracks reads as noise.
                      backDrawRodData: BackgroundBarChartRodData(
                        show: o.bars.length <= 12,
                        toY: top,
                        color: t.recessed.withValues(alpha: .5),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.action, this.actionKey, this.onAction});
  final String title;
  final String? action, actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: AscentTextStyles.section.copyWith(color: t.label),
          ),
        ),
        if (action != null)
          AscentButton.ghost(
            key: actionKey == null ? null : ValueKey(actionKey),
            label: action!,
            compact: true,
            onPressed: onAction,
          ),
      ],
    );
  }
}

/// The rest of Money, one tap away.
class _More extends StatelessWidget {
  const _More();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rows = <(String, IconData, String, Widget Function())>[
      (
        'money_more_budgets',
        AppIcons.savings,
        'Budgets & goals',
        () => const BudgetsGoalsScreen(),
      ),
      (
        'money_more_subs',
        AppIcons.repeat,
        'Subscriptions & bills',
        () => const MoneySubscriptionsScreen(),
      ),
      (
        'money_more_accounts',
        AppIcons.accountBalance,
        'Accounts',
        () => const MoneyAccountsScreen(),
      ),
      (
        'money_more_sources',
        AppIcons.inbox,
        'Automatic money',
        () => const MoneySourcesScreen(),
      ),
    ];
    return AscentCard.solid(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, indent: 36, color: t.separator),
            InkWell(
              key: ValueKey(r.$1),
              onTap: () => pushMoney(context, r.$4()),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  children: [
                    Icon(r.$2, size: 20, color: t.labelSecondary),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        r.$3,
                        style: AscentTextStyles.row.copyWith(color: t.label),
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
          ],
        ],
      ),
    );
  }
}
