import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../core/reminders/reminder_repeat.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/features/feature_registry.dart';
import '../../core/finance/fin_types.dart';
import '../../core/providers/database_provider.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/trip_money.dart' show inr;
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/history_action.dart';
import '../../shared/widgets/scroll_card.dart';
import 'add_transaction_sheet.dart';
import 'budgets_goals_screen.dart';
import 'money_activity.dart';
import 'money_chart.dart';
import 'money_data.dart';
import 'package:intl/intl.dart';
import 'money_more_screens.dart';
import 'money_review.dart';
import 'money_sources_screen.dart';
import 'money_tips.dart';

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
      // The summary (big number, the line, the pace) stays put;
      // Categories and Activity live in one card that fills the rest of the
      // screen and scrolls inside (no endless page).
      body: LayoutBuilder(
        builder: (context, box) {
          final tips = moneyTips(txns, DateTime.now(), overview: o);
          final upcoming = upcomingPayments(txns, DateTime.now());
          final saving = monthlySaving(txns, DateTime.now());
          final trips =
              !ref
                  .watch(unlockedFeaturesProvider)
                  .contains(AscentFeature.travel)
              ? const <TripView>[]
              : tripsIn(ref.watch(tripsProvider).value ?? const [], range);
          final top = <Widget>[
            AscentSegmentedControl<MoneyPeriod>(
              key: const ValueKey('money_period'),
              segments: const [
                AscentSegment(value: MoneyPeriod.week, label: 'Week'),
                AscentSegment(value: MoneyPeriod.month, label: 'Month'),
                AscentSegment(value: MoneyPeriod.year, label: 'Year'),
              ],
              selected: period,
              onChanged: (p) {
                AscentHaptics.selectionClick();
                ref.read(moneyPeriodProvider.notifier).set(p);
              },
            ),
            const SizedBox(height: 12),
            _Hero(o: o, period: period),
            const SizedBox(height: 12),
            const _Shortcuts(),
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: 12),
              _ComingUp(upcoming: upcoming, savingMinor: saving),
            ],
            if (trips.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Trips(trips: trips),
            ],
            if (tips.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Tips(tips: tips),
            ],
            if (reviews.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Found(count: reviews.length, spentMinor: foundSpent),
            ],
            const SizedBox(height: 12),
          ];
          final empty = txns.isEmpty && reviews.isEmpty;
          const pad = EdgeInsets.fromLTRB(16, 4, 16, 96);
          if (empty) {
            return ListView(
              key: const ValueKey('money_scroll'),
              physics: const BouncingScrollPhysics(),
              padding: pad,
              children: [
                ...top,
                const SizedBox(height: 12),
                EmptyState(
                  key: const ValueKey('money_empty'),
                  icon: AppIcons.accountBalanceWallet,
                  title: 'Your money, at a glance',
                  subtitle:
                      'Add what you spend, or let Ascent read your bank SMS and payment apps for you.',
                  actionLabel: 'Add an expense',
                  onAction: () => AddTransactionSheet.show(context),
                ),
              ],
            );
          }
          // Tall screens: the card takes the rest and scrolls inside. Short
          // screens or big text: the page scrolls and the card is capped.
          // With tips on top there isn't room for a fixed summary: the
          // whole page scrolls instead.
          final roomy =
              tips.isEmpty &&
              upcoming.isEmpty &&
              trips.isEmpty &&
              box.maxHeight >= 640 &&
              MediaQuery.textScalerOf(context).scale(1) < 1.4;
          final card = _MoneyLists(o: o, fill: roomy);
          if (roomy) {
            return Padding(
              key: const ValueKey('money_scroll'),
              padding: pad.copyWith(bottom: 88),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...top,
                  Expanded(child: card),
                ],
              ),
            );
          }
          return ListView(
            key: const ValueKey('money_scroll'),
            physics: const BouncingScrollPhysics(),
            padding: pad,
            children: [...top, card],
          );
        },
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
    final pace = projectedSpend(o.now.spentMinor, o.today + 1, o.bars.length);
    if (left == null && pace != null && o.today + 1 < o.bars.length) {
      perDay = 'On pace for ${money(pace)} ${words.$1}';
    }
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
            const SizedBox(height: 4),
            Text(
              perDay,
              key: const ValueKey('money_per_day'),
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
          if (!nothing || o.prev.spentMinor > 0) ...[
            const SizedBox(height: 14),
            MoneyChart(
              o: o,
              lastWord: words.$2,
              labelOf: (i) => switch (period) {
                MoneyPeriod.week => const [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ][i],
                MoneyPeriod.month => DateFormat('d MMM').format(
                  DateTime(o.range.from.year, o.range.from.month, i + 1),
                ),
                MoneyPeriod.year => DateFormat(
                  'MMM',
                ).format(DateTime(o.range.from.year, i + 1)),
              },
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
                    label: o.now.netMinor < 0 ? 'Over by' : 'Saved',
                    value: nothing ? '–' : money(o.now.netMinor.abs()),
                    k: 'money_net',
                    color: o.now.netMinor < 0
                        ? t.danger
                        : o.now.netMinor > 0
                        ? t.success
                        : null,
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

/// Budgets, bills, accounts and automatic money: four even shortcuts, so
/// they are one tap away without scrolling to the bottom.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = <(String, IconData, String, Widget Function())>[
      (
        'money_more_budgets',
        AppIcons.savings,
        'Budgets',
        () => const BudgetsGoalsScreen(),
      ),
      (
        'money_more_subs',
        AppIcons.repeat,
        'Bills',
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
        'Automatic',
        () => const MoneySourcesScreen(),
      ),
    ];
    return Row(
      children: [
        for (final (i, it) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              label: it.$3,
              excludeSemantics: true,
              child: AscentCard.solid(
                key: ValueKey(it.$1),
                padding: const EdgeInsets.symmetric(vertical: 10),
                onTap: () => pushMoney(context, it.$4()),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(it.$2, size: 20, color: t.action),
                    const SizedBox(height: 4),
                    Text(
                      it.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Trips with a bill in [r], the latest first.
List<TripView> tripsIn(List<TripView> all, MoneyRange r) {
  DateTime last(TripView t) =>
      t.expenses.map((e) => e.at).reduce((a, b) => a.isAfter(b) ? a : b);
  return [
    for (final t in all)
      if (t.expenses.any(
        (e) =>
            e.kind == 'expense' &&
            !e.at.isBefore(r.from) &&
            e.at.isBefore(r.to),
      ))
        t,
  ]..sort((a, b) => last(b).compareTo(last(a)));
}

/// What each trip cost you, and what is still owed. What you paid on a trip
/// is already in the totals above.
class _Trips extends StatelessWidget {
  const _Trips({required this.trips});
  final List<TripView> trips;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Trips',
            style: AscentTextStyles.label.copyWith(color: t.labelSecondary),
          ),
        ),
        GroupedList(
          key: const ValueKey('money_trips'),
          rows: [
            for (final trip in trips.take(3))
              GroupedRow(
                key: ValueKey('money_trip_${trip.id}'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.luggage,
                  color: t.think,
                ),
                title: '${trip.trip.name} · ${inr(trip.myShare)}',
                subtitle: [
                  'Your own cost',
                  if (trip.myNet > .5) 'you owe ${inr(trip.myNet)}',
                  if (trip.myNet < -.5) '${inr(-trip.myNet)} owed to you',
                ].join(' · '),
                onTap: () =>
                    context.open('/travel/trip?id=${trip.id}&tab=money'),
              ),
          ],
        ),
      ],
    );
  }
}

enum _ListMode { categories, activity }

/// One card, two views: spending by category (tap a category to open its
/// payments right there) and every payment by day. Scrolls inside.
class _MoneyLists extends StatefulWidget {
  const _MoneyLists({required this.o, required this.fill});
  final MoneyOverview o;
  final bool fill;

  @override
  State<_MoneyLists> createState() => _MoneyListsState();
}

class _MoneyListsState extends State<_MoneyLists> {
  var _mode = _ListMode.categories;
  final _open = <String>{};

  List<Widget Function()> _categoryRows(BuildContext context) {
    final o = widget.o;
    final byCat = <String, List<FinanceTransaction>>{};
    for (final x in o.current) {
      final l = FinEngine.lineOf(x);
      if (!l.kind.isSpending) continue;
      (byCat[l.category] ??= []).add(x);
    }
    final total = o.now.byCategory.values.fold<int>(0, (a, b) => a + b);
    final rows = <Widget Function()>[];
    for (final e in o.now.byCategory.entries) {
      final list = byCat[e.key] ?? const <FinanceTransaction>[];
      final open = _open.contains(e.key);
      rows.add(
        () => _CategoryHeader(
          key: ValueKey('money_category_${e.key}'),
          category: e.key,
          amountMinor: e.value,
          share: total == 0 ? 0 : (e.value * 100 / total).round(),
          change: switch (o.prev.byCategory[e.key]) {
            final int before when before >= 10000 =>
              (e.value - before) / before,
            _ => null,
          },
          count: list.length,
          open: open,
          onTap: () {
            AscentHaptics.selectionClick();
            setState(() => open ? _open.remove(e.key) : _open.add(e.key));
          },
        ),
      );
      if (open) {
        for (final x in list.take(6)) {
          rows.add(() => MoneyTxnRow(tx: x, showDate: true));
        }
        if (list.length > 6) {
          rows.add(
            () => _SeeAll(
              label: 'All ${list.length} in ${e.key}',
              onTap: () =>
                  pushMoney(context, MoneyTransactionsScreen(category: e.key)),
            ),
          );
        }
      }
    }
    return rows;
  }

  List<Widget Function()> _activityRows(BuildContext context) {
    final now = DateTime.now();
    final days = <DateTime, List<FinanceTransaction>>{};
    for (final x in widget.o.current) {
      (days[DateTime(x.date.year, x.date.month, x.date.day)] ??= []).add(x);
    }
    return [
      for (final d in days.entries) ...[
        () => ScrollCardSection(
          title: dayLabel(d.key, now),
          count: d.value.length,
        ),
        for (final x in d.value) () => MoneyTxnRow(tx: x),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rows = _mode == _ListMode.categories
        ? _categoryRows(context)
        : _activityRows(context);
    final list = ScrollCard(
      key: ValueKey('money_list_${_mode.name}'),
      bare: true,
      fill: widget.fill,
      maxHeight: widget.fill ? null : 460,
      dividerIndent: 66,
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i](),
      empty: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Nothing in this period yet',
          textAlign: TextAlign.center,
          style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
        ),
      ),
    );
    return AscentCard.solid(
      key: const ValueKey('money_lists'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        mainAxisSize: widget.fill ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: AscentSegmentedControl<_ListMode>(
                    key: const ValueKey('money_list_mode'),
                    segments: const [
                      AscentSegment(
                        value: _ListMode.categories,
                        label: 'Categories',
                      ),
                      AscentSegment(
                        value: _ListMode.activity,
                        label: 'Activity',
                      ),
                    ],
                    selected: _mode,
                    onChanged: (m) {
                      AscentHaptics.selectionClick();
                      setState(() => _mode = m);
                    },
                  ),
                ),
                const SizedBox(width: 4),
                AscentButton.icon(
                  key: ValueKey(
                    _mode == _ListMode.categories
                        ? 'money_categories_all'
                        : 'money_activity_all',
                  ),
                  icon: AppIcons.openInNew,
                  tooltip: _mode == _ListMode.categories
                      ? 'All categories'
                      : 'All payments, with search',
                  onPressed: () => pushMoney(
                    context,
                    _mode == _ListMode.categories
                        ? const MoneyCategoriesScreen()
                        : const MoneyTransactionsScreen(),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.separator),
          if (widget.fill) Expanded(child: list) else list,
        ],
      ),
    );
  }
}

/// A category in the list: tile, name, how many payments and its share,
/// the amount, and a chevron that opens its payments.
class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({
    super.key,
    required this.category,
    required this.amountMinor,
    required this.share,
    required this.count,
    required this.open,
    required this.onTap,
    this.change,
  });
  final String category;
  final int amountMinor, share, count;

  /// Against the same stretch of last period (0.12 = 12% more), when
  /// there is enough to compare with.
  final double? change;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GroupedRow(
      leading: CategoryTile(category, size: 38),
      title: category,
      subtitle:
          '$count ${count == 1 ? 'payment' : 'payments'} · $share% of spending',
      semanticLabel: '$category, ${money(amountMinor)}, $share%',
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              GroupedRow.value(context, money(amountMinor)),
              if (change case final c? when (c * 100).round() != 0)
                Text(
                  '${c > 0 ? '▲' : '▼'} ${(c.abs() * 100).round().clamp(1, 999)}%',
                  key: ValueKey('money_change_$category'),
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        color: c > 0 ? t.warning : t.success,
                        fontWeight: FontWeight.w600,
                      ),
                ),
            ],
          ),
          const SizedBox(width: 4),
          AnimatedRotation(
            turns: open ? .25 : 0,
            duration: const Duration(milliseconds: 200),
            child: Icon(
              AppIcons.chevronRight,
              size: 18,
              color: t.labelTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SeeAll extends StatelessWidget {
  const _SeeAll({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Center(
      child: AscentButton.ghost(label: label, onPressed: onTap),
    ),
  );
}

/// Ways to save: up to three tips from your own payments, each a tap from
/// the payments it is about.
class _Tips extends StatelessWidget {
  const _Tips({required this.tips});
  final List<MoneyTip> tips;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Ways to save',
            style: AscentTextStyles.label.copyWith(color: t.labelSecondary),
          ),
        ),
        GroupedList(
          key: const ValueKey('money_tips'),
          rows: [
            for (final tip in tips)
              GroupedRow(
                key: ValueKey('money_tip_${tip.kind.name}'),
                leading: GroupedRow.tile(context, switch (tip.kind) {
                  TipKind.food => AppIcons.restaurant,
                  TipKind.subscriptions => AppIcons.repeat,
                  TipKind.category => AppIcons.savings,
                }, color: t.money),
                title: tip.title,
                subtitle: tip.detail,
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 18,
                  color: t.labelTertiary,
                ),
                onTap: () {
                  AscentHaptics.selectionClick();
                  pushMoney(
                    context,
                    tip.kind == TipKind.subscriptions
                        ? const MoneySubscriptionsScreen()
                        : MoneyTransactionsScreen(category: tip.category),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Repeating payments due in the next ten days, each with "Remind me"
/// (a reminder that repeats with it), and what SIPs come to a month.
class _ComingUp extends ConsumerWidget {
  const _ComingUp({required this.upcoming, required this.savingMinor});
  final List<Upcoming> upcoming;
  final int savingMinor;

  Future<void> _remind(BuildContext context, WidgetRef ref, Upcoming u) async {
    final db = ref.read(databaseProvider);
    final p = u.payment;
    final title = u.kind == PaymentKind.sip
        ? 'SIP: ${p.title} ${money(p.amountMinor)}'
        : 'Pay ${p.title} ${money(p.amountMinor)}';
    final existing = await (db.select(
      db.reminderTable,
    )..where((r) => r.title.equals(title) & r.isActive.equals(true))).get();
    if (!context.mounted) return;
    if (existing.isNotEmpty) {
      AscentSnackBar.show(context, message: 'Already reminding you');
      return;
    }
    final now = DateTime.now();
    var at = DateTime(u.on.year, u.on.month, u.on.day, 10);
    if (!at.isAfter(now)) at = now.add(const Duration(hours: 1));
    final rule = switch (p.everyDays) {
      7 => 'weekly:${u.on.weekday}',
      30 => 'monthly:${u.on.day}',
      _ => null,
    };
    final id = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: title,
        scheduledAt: at,
        alertSyncPending: const drift.Value(true),
        repeatRule: drift.Value(rule),
      ),
    );
    try {
      await ReminderAlertSync.device(db).sync(ids: [id], onlyPending: true);
    } catch (_) {}
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: rule == null
          ? 'I’ll remind you on the day'
          : 'I’ll remind you ${repeatName(rule)!.toLowerCase()}',
      onUndo: () => db.reminderDao.deleteReminder(id),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Coming up',
                  style: AscentTextStyles.label.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ),
              if (savingMinor > 0)
                Text(
                  'SIPs ${money(savingMinor)} a month',
                  key: const ValueKey('money_sips'),
                  style: AscentTextStyles.meta.copyWith(color: t.success),
                ),
            ],
          ),
        ),
        GroupedList(
          key: const ValueKey('money_coming_up'),
          rows: [
            for (final u in upcoming.take(4))
              GroupedRow(
                key: ValueKey('money_upcoming_${u.payment.title}'),
                leading: GroupedRow.tile(context, switch (u.kind) {
                  PaymentKind.sip => AppIcons.savings,
                  PaymentKind.subscription => AppIcons.playCircleOutline,
                  PaymentKind.bill => AppIcons.repeat,
                }, color: u.kind == PaymentKind.sip ? t.success : t.money),
                title:
                    '${u.kind == PaymentKind.sip ? 'SIP · ' : ''}${u.payment.title} · ${money(u.payment.amountMinor)}',
                subtitle: upcomingWhen(u),
                trailing: AscentButton.ghost(
                  key: ValueKey('money_remind_${u.payment.title}'),
                  compact: true,
                  label: 'Remind me',
                  onPressed: () => _remind(context, ref, u),
                ),
                onTap: () => pushMoney(
                  context,
                  MoneyTransactionsScreen(search: u.payment.title),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
