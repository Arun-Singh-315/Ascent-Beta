import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../core/reminders/reminder_repeat.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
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
import 'add_transaction_sheet.dart';
import 'budgets_goals_screen.dart';
import 'money_activity.dart';
import 'money_chart.dart';
import 'money_data.dart';
import 'package:intl/intl.dart';
import 'money_more_screens.dart';
import 'money_review.dart';
import 'money_sort_screen.dart';
import 'money_sources_screen.dart';
import 'money_tips.dart';

/// Money in words first: what went out, whether that is more or less than
/// the same days before, what is left for each day, then where it went.
/// Charts wait until they are asked for.
class MoneyScreen extends ConsumerWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    var foundSpent = 0;
    for (final r in reviews) {
      if (r.found.direction == 'debit' && r.found.currency == 'INR') {
        foundSpent += r.found.amountMinor;
      }
    }
    // What repeats shows only over months, whatever period is on screen.
    final since = now.subtract(const Duration(days: 400));
    final year = [
      for (final x in ref.watch(allTxnsProvider).value ?? const [])
        if (x.date.isAfter(since)) x as FinanceTransaction,
    ];
    final upcoming = upcomingPayments(year, now);
    final tips = moneyTips(txns, now, overview: o);
    final trips =
        !ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)
        ? const <TripView>[]
        : tripsIn(ref.watch(tripsProvider).value ?? const [], range);
    final toSort = unsorted(o.current);
    const gap = SizedBox(height: AppSpace.s12);
    return MoneyScaffold(
      title: 'Money',
      actions: const [HistoryAction(module: 'money')],
      floatingActionButton: AscentButton.primary(
        key: const ValueKey('money_add'),
        label: 'Add',
        icon: AppIcons.add,
        onPressed: () => AddTransactionSheet.show(context),
      ),
      body: ListView(
        key: const ValueKey('money_scroll'),
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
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
              AscentHaptics.selectionClick();
              ref.read(moneyPeriodProvider.notifier).set(p);
            },
          ),
          const SizedBox(height: AppSpace.s16),
          _Said(o: o, period: period),
          gap,
          _Left(o: o, period: period, repeats: year),
          if (txns.isEmpty && reviews.isEmpty) ...[
            gap,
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
          if (reviews.isNotEmpty) ...[
            gap,
            _Ask(
              key: const ValueKey('money_found'),
              icon: AppIcons.sparkleFill,
              title:
                  '${reviews.length} ${reviews.length == 1 ? 'payment' : 'payments'} to check',
              sub: foundSpent > 0
                  ? '${money(foundSpent)} found in your SMS and apps'
                  : 'Found in your SMS and apps',
              onTap: () => openMoneyReview(context),
            ),
          ],
          if (toSort.isNotEmpty) ...[
            gap,
            _Ask(
              key: const ValueKey('money_sort'),
              icon: AppIcons.labelOutline,
              title:
                  '${toSort.length} ${toSort.length == 1 ? 'payment needs' : 'payments need'} a category',
              sub: '${money(_sum(toSort))}. Takes a few taps',
              onTap: () => pushMoney(context, const MoneySortScreen()),
            ),
          ],
          for (final g in MoneyGroup.values)
            _Group(group: g, o: o, period: period, toSort: toSort),
          if (o.current.isNotEmpty) _Latest(txns: o.current),
          if (tips.isNotEmpty) _Tips(tips: tips),
          if (trips.isNotEmpty) _Trips(trips: trips),
          if (upcoming.isNotEmpty)
            _ComingUp(
              upcoming: upcoming,
              savingMinor: monthlySaving(year, now),
            ),
          if (o.now.spentMinor > 0) ...[
            const SizedBox(height: AppSpace.s20),
            _Charts(o: o, period: period),
          ],
          const SizedBox(height: AppSpace.s20),
          const _Places(),
        ],
      ),
    );
  }
}

int _sum(List<FinanceTransaction> txns) =>
    txns.fold(0, (n, t) => n + FinEngine.lineOf(t).amountMinor);

/// A section's name, with its total at the end when it has one.
class _Head extends StatelessWidget {
  const _Head(this.title, {this.end});
  final String title;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, AppSpace.s20, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AscentTextStyles.label.copyWith(
                color: context.tokens.label,
              ),
            ),
          ),
        ),
        ?end,
      ],
    ),
  );
}

/// What went out, then what that means in a sentence.
class _Said extends StatelessWidget {
  const _Said({required this.o, required this.period});
  final MoneyOverview o;
  final MoneyPeriod period;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final said = moneyVerdict(o, period, money);
    final income = o.now.incomeMinor, net = o.now.netMinor;
    return Padding(
      key: const ValueKey('money_summary'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (period) {
            MoneyPeriod.week => 'Spent this week',
            MoneyPeriod.month => 'Spent this month',
            MoneyPeriod.year => 'Spent this year',
          }, style: AscentTextStyles.meta.copyWith(color: t.labelSecondary)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              o.now.spentMinor == 0 ? '–' : money(o.now.spentMinor),
              key: const ValueKey('money_spent'),
              style: AscentTextStyles.tabular(
                AscentTextStyles.heroNumber,
              ).copyWith(color: t.label),
            ),
          ),
          if (said != null) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: said.before),
                  TextSpan(
                    text: said.change,
                    style: TextStyle(
                      color: said.less ? t.success : t.warning,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: said.after),
                ],
              ),
              key: const ValueKey('money_verdict'),
              style: AscentTextStyles.row.copyWith(color: t.label),
            ),
          ],
          if (income > 0) ...[
            const SizedBox(height: 4),
            Text(
              net >= 0
                  ? '${money(income)} came in, ${money(net)} of it is still yours.'
                  : '${money(income)} came in, ${money(-net)} more than that went out.',
              key: const ValueKey('money_income'),
              style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// What is left of the budget, after the bills still to come, and what that
/// makes a day.
class _Left extends StatelessWidget {
  const _Left({required this.o, required this.period, required this.repeats});
  final MoneyOverview o;
  final MoneyPeriod period;
  final List<FinanceTransaction> repeats;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    void open() => pushMoney(context, const BudgetsGoalsScreen());
    final budget = o.budgetLeftMinor;
    if (budget == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: AscentButton.ghost(
          key: const ValueKey('money_budget'),
          label: 'Set a budget to see what’s left each day',
          onPressed: open,
        ),
      );
    }
    final now = DateTime.now();
    final last = o.range.to.subtract(const Duration(hours: 1));
    final days =
        DateTime(
          last.year,
          last.month,
          last.day,
        ).difference(DateTime(now.year, now.month, now.day)).inDays +
        1;
    final bills = [
      for (final u in upcomingPayments(repeats, now, within: days - 1))
        u.payment.amountMinor,
    ].fold(0, (a, b) => a + b);
    final left = budget - bills;
    final tone = left < 0 ? t.danger : t.success;
    final till = switch (period) {
      MoneyPeriod.week => 'till Sunday',
      MoneyPeriod.month =>
        'till the ${last.day}${last.day == 31 ? 'st' : 'th'}',
      MoneyPeriod.year => 'till December ends',
    };
    Widget part(String big, String small, {Key? k}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          big,
          key: k,
          style: AscentTextStyles.tabular(
            AscentTextStyles.value,
          ).copyWith(color: tone),
        ),
        Text(
          small,
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      ],
    );
    return AscentCard.solid(
      key: const ValueKey('money_budget'),
      onTap: open,
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppSpace.s16,
        runSpacing: AppSpace.s12,
        children: [
          part(
            '${money(left.abs())} ${left < 0 ? 'over budget' : 'left'}',
            bills > 0
                ? 'After ${money(bills)} of bills still to come'
                : 'Of ${money(o.budgetMinor!)}',
          ),
          if (left > 0)
            part(
              '${money(left ~/ days)} a day',
              till,
              k: const ValueKey('money_per_day'),
            ),
        ],
      ),
    );
  }
}

/// Something only you can answer, in one tap.
class _Ask extends StatelessWidget {
  const _Ask({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Row(
        children: [
          GroupedRow.tile(context, icon, color: t.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
                Text(
                  sub,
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

/// One kind of spending with its real total, and the categories in it. Tap a
/// category to open its payments right there.
class _Group extends StatefulWidget {
  const _Group({
    required this.group,
    required this.o,
    required this.period,
    required this.toSort,
  });
  final MoneyGroup group;
  final MoneyOverview o;
  final MoneyPeriod period;
  final List<FinanceTransaction> toSort;

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = widget.o;
    final waiting = {for (final x in widget.toSort) x.id};
    // What still needs a category has its own line above.
    final cats = [
      for (final e in o.now.byCategory.entries)
        if (MoneyGroup.of(e.key) == widget.group)
          if (e.value - (e.key == FinCategory.other ? _sum(widget.toSort) : 0)
              case final v when v > 0)
            (e.key, v),
    ];
    if (cats.isEmpty) return const SizedBox.shrink();
    final last = lastPeriod(widget.period, o.range);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          widget.group.label,
          end: Text(
            money(cats.fold(0, (n, c) => n + c.$2)),
            key: ValueKey('money_group_${widget.group.name}'),
            style: AscentTextStyles.tabular(
              AscentTextStyles.label,
            ).copyWith(color: t.label),
          ),
        ),
        GroupedList(
          rows: [
            for (final (c, v) in cats) ...[
              GroupedRow(
                key: ValueKey('money_category_$c'),
                leading: CategoryTile(c, size: 38),
                title: c,
                subtitle: switch (o.prev.byCategory[c]) {
                  null when o.prev.spentMinor == 0 => null,
                  null => 'Nothing in $last by now',
                  final b when (v - b).abs() < 5000 => 'Same as $last',
                  final b =>
                    '${money((v - b).abs())} ${v > b ? 'more' : 'less'} than $last',
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GroupedRow.value(context, money(v)),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: _open.contains(c) ? .25 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        AppIcons.chevronRight,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ),
                  ],
                ),
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(
                    () => _open.contains(c) ? _open.remove(c) : _open.add(c),
                  );
                },
              ),
              if (_open.contains(c)) ..._payments(context, c, waiting),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _payments(BuildContext context, String c, Set<int> waiting) {
    final list = [
      for (final x in widget.o.current)
        if (FinEngine.lineOf(x) case final l
            when l.category == c &&
                (l.kind.isSpending || l.kind.reducesSpending) &&
                !waiting.contains(x.id))
          x,
    ];
    return [
      for (final x in list.take(6)) MoneyTxnRow(tx: x, showDate: true),
      if (list.length > 6)
        Center(
          child: AscentButton.ghost(
            label: 'All ${list.length} in $c',
            onPressed: () =>
                pushMoney(context, MoneyTransactionsScreen(category: c)),
          ),
        ),
    ];
  }
}

/// The last few payments, so a new one is easy to find.
class _Latest extends StatelessWidget {
  const _Latest({required this.txns});
  final List<FinanceTransaction> txns;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Head(
        'Latest payments',
        end: AscentButton.ghost(
          key: const ValueKey('money_activity_all'),
          compact: true,
          label: 'See all',
          onPressed: () => pushMoney(context, const MoneyTransactionsScreen()),
        ),
      ),
      GroupedList(
        rows: [
          for (final x in txns.take(3)) MoneyTxnRow(tx: x, showDate: true),
        ],
      ),
    ],
  );
}

/// The line over the days and the share of each category, only when asked.
class _Charts extends StatefulWidget {
  const _Charts({required this.o, required this.period});
  final MoneyOverview o;
  final MoneyPeriod period;

  @override
  State<_Charts> createState() => _ChartsState();
}

class _ChartsState extends State<_Charts> {
  var _shown = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AscentButton.secondary(
          key: const ValueKey('money_charts'),
          label: _shown ? 'Hide charts' : 'Show charts',
          icon: AppIcons.barChart,
          onPressed: () => setState(() => _shown = !_shown),
        ),
        if (_shown) ...[
          const SizedBox(height: AppSpace.s12),
          AscentCard.solid(
            padding: const EdgeInsets.all(AppSpace.s16),
            child: MoneyChart(
              o: o,
              lastWord: lastPeriod(widget.period, o.range),
              labelOf: (i) => switch (widget.period) {
                MoneyPeriod.week => DateFormat(
                  'EEE',
                ).format(o.range.from.add(Duration(days: i))),
                MoneyPeriod.month => DateFormat('d MMM').format(
                  DateTime(o.range.from.year, o.range.from.month, i + 1),
                ),
                MoneyPeriod.year => DateFormat(
                  'MMM',
                ).format(DateTime(o.range.from.year, i + 1)),
              },
            ),
          ),
          const _Head('Share of spending'),
          CategoryBars(
            summary: o.now,
            onTap: (c) =>
                pushMoney(context, MoneyTransactionsScreen(category: c)),
          ),
        ],
      ],
    );
  }
}

/// Where the rest of Money lives.
class _Places extends StatelessWidget {
  const _Places();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpace.s8,
    runSpacing: AppSpace.s8,
    children: [
      for (final (k, icon, label, page)
          in <(String, IconData, String, Widget Function())>[
            (
              'budgets',
              AppIcons.savings,
              'Budgets',
              () => const BudgetsGoalsScreen(),
            ),
            (
              'subs',
              AppIcons.repeat,
              'Bills',
              () => const MoneySubscriptionsScreen(),
            ),
            (
              'accounts',
              AppIcons.accountBalance,
              'Accounts',
              () => const MoneyAccountsScreen(),
            ),
            (
              'sources',
              AppIcons.inbox,
              'Automatic',
              () => const MoneySourcesScreen(),
            ),
          ])
        AscentButton.secondary(
          key: ValueKey('money_more_$k'),
          compact: true,
          icon: icon,
          label: label,
          onPressed: () => pushMoney(context, page()),
        ),
    ],
  );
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
        const _Head('Trips'),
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
        const _Head('Worth knowing'),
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
        _Head(
          'Coming up',
          end: savingMinor > 0
              ? Text(
                  'SIPs ${money(savingMinor)} a month',
                  key: const ValueKey('money_sips'),
                  style: AscentTextStyles.meta.copyWith(color: t.success),
                )
              : null,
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
