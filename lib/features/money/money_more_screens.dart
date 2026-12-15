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
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../app/theme/surface_tokens.dart';
import '../../core/utils/time_groups.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import 'money_activity.dart';
import 'money_data.dart';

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
                            (_Filter.spent, 'Spent'),
                            (_Filter.income, 'Income'),
                            (_Filter.refunds, 'Refunds'),
                            (_Filter.moved, 'Moved'),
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
                else
                  SliverToBoxAdapter(
                    child: CalmSummary(
                      numbers: [
                        ('${shown.length}', 'Payments'),
                        (money(spent), 'Spent'),
                        if (widget.category == null) (money(income), 'Income'),
                      ],
                    ),
                  ),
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

/// Spending by category for the chosen period, each opening its list.
class MoneyCategoriesScreen extends ConsumerWidget {
  const MoneyCategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final period = ref.watch(moneyPeriodProvider);
    final range = MoneyRange.of(period, DateTime.now());
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    final s = FinSummary.of(
      [for (final x in txns) FinEngine.lineOf(x)],
      from: range.from,
      to: range.to,
    );
    return MoneyScaffold(
      title: 'Categories',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          Text(
            '${money(s.spentMinor)} spent ${_periodWords(period)}',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 12),
          if (s.byCategory.isEmpty)
            const EmptyState.inline(
              icon: AppIcons.pieChartOutline,
              title: 'No spending yet',
            )
          else
            CategoryBars(
              summary: s,
              onTap: (c) =>
                  pushMoney(context, MoneyTransactionsScreen(category: c)),
            ),
        ],
      ),
    );
  }
}

String _periodWords(MoneyPeriod p) => switch (p) {
  MoneyPeriod.week => 'this week',
  MoneyPeriod.month => 'this month',
  MoneyPeriod.year => 'this year',
};

/// Categories in one card: each with its coloured tile, name and share,
/// the amount bold at the end, and a slim bar in its colour.
class CategoryBars extends StatelessWidget {
  const CategoryBars({
    super.key,
    required this.summary,
    this.limit,
    this.onTap,
  });
  final FinSummary summary;
  final int? limit;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final entries = summary.byCategory.entries.toList();
    final shown = limit == null ? entries : entries.take(limit!).toList();
    final top = entries.isEmpty ? 1 : entries.first.value;
    final total = summary.byCategory.values.fold<int>(0, (a, b) => a + b);
    return GroupedList(
      indent: 64,
      rows: [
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
                minHeight: 4,
                backgroundColor: t.recessed,
                color: categoryTint(context, e.key),
              ),
            ),
            trailing: GroupedRow.value(context, money(e.value)),
          ),
      ],
    );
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
      ],
    );
    if (!context.mounted || pick == null) return;
    if (pick == 'remind') return _remind(context, ref, r);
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
    final all = ref.watch(allTxnsProvider).value ?? const [];
    final from = now.subtract(const Duration(days: 400));
    final found = detectRecurring([
      for (final x in all)
        if (x.date.isAfter(from)) x,
    ], now);
    final monthly = found.fold<int>(0, (a, r) => a + r.monthlyMinor);
    return MoneyScaffold(
      title: 'Subscriptions & bills',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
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
            const SizedBox(height: 12),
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
