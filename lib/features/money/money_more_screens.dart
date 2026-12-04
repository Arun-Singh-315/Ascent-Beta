import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import 'money_activity.dart';
import 'money_data.dart';

Future<void> pushMoney(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

/// Every transaction ever recorded (newest first).
final allTxnsProvider = StreamProvider<List<FinanceTransaction>>((ref) {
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
  const MoneyTransactionsScreen({super.key, this.category});

  /// Only this category (opened from Categories).
  final String? category;

  @override
  ConsumerState<MoneyTransactionsScreen> createState() =>
      _MoneyTransactionsScreenState();
}

class _MoneyTransactionsScreenState
    extends ConsumerState<MoneyTransactionsScreen> {
  _Filter _filter = _Filter.all;
  String _q = '';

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
    return AscentScaffold(
      title: widget.category ?? 'Transactions',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          AppTextField(
            key: const ValueKey('money_search'),
            hintText: 'Search, e.g. Swiggy',
            prefixIcon: const Icon(AppIcons.search),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
          const SizedBox(height: 10),
          if (widget.category == null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  for (final (f, label) in const [
                    (_Filter.all, 'All'),
                    (_Filter.spent, 'Spent'),
                    (_Filter.income, 'Income'),
                    (_Filter.refunds, 'Refunds'),
                    (_Filter.moved, 'Moved'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AppChip(
                        key: ValueKey('money_filter_${f.name}'),
                        label: label,
                        isSelected: _filter == f,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _filter = f);
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: EmptyState.inline(
                icon: AppIcons.search,
                title: 'Nothing here',
              ),
            )
          else
            MoneyDayGroups(txns: shown),
        ],
      ),
    );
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
    return AscentScaffold(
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

/// Categories as quiet horizontal bars with their amount and share.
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
    return Column(
      children: [
        for (final (i, e) in shown.indexed)
          InkWell(
            key: ValueKey('money_category_${e.key}'),
            onTap: onTap == null ? null : () => onTap!(e.key),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(categoryIcon(e.key), size: 20, color: t.labelSecondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.row.copyWith(
                                  color: t.label,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              money(e.value),
                              style: AscentTextStyles.tabular(
                                AscentTextStyles.value,
                              ).copyWith(fontSize: 15, color: t.label),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: e.value / top,
                            minHeight: 5,
                            backgroundColor: t.recessed,
                            color: t.action.withValues(
                              alpha: (1 - i * .15).clamp(.35, 1),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${(e.value * 100 / (total == 0 ? 1 : total)).round()}%',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Recurring payments found in the last year, with what they cost a month
/// and a reminder before the next one.
class MoneySubscriptionsScreen extends ConsumerWidget {
  const MoneySubscriptionsScreen({super.key});

  Future<void> _remind(BuildContext context, WidgetRef ref, Recurring r) async {
    HapticFeedback.lightImpact();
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
    return AscentScaffold(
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
            for (final r in found)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AscentCard.solid(
                  key: ValueKey('money_sub_${r.title}'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(categoryIcon(r.category), color: t.labelSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                            Text(
                              '${r.cadence} · next ${DateFormat('d MMM').format(r.next)}',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            money(r.amountMinor),
                            style: AscentTextStyles.tabular(
                              AscentTextStyles.value,
                            ).copyWith(fontSize: 16, color: t.label),
                          ),
                          AscentButton.ghost(
                            key: ValueKey('money_sub_remind_${r.title}'),
                            label: 'Remind',
                            compact: true,
                            onPressed: () => _remind(context, ref, r),
                          ),
                        ],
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

/// The accounts and cards Ascent has seen, with this month's spending on
/// each.
class MoneyAccountsScreen extends ConsumerWidget {
  const MoneyAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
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

    return AscentScaffold(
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
            for (final a in accounts)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AscentCard.solid(
                  key: ValueKey('money_account_${a.key}'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(switch (a.type) {
                        'card' => AppIcons.creditCard,
                        'wallet' => AppIcons.accountBalanceWallet,
                        _ => AppIcons.accountBalance,
                      }, color: t.labelSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          a.last4 == 'WLT'
                              ? (a.bank ?? 'Wallet')
                              : '${a.bank ?? 'Account'} ••${a.last4}',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                      ),
                      Text(
                        '${money(spentOn(a.last4))} this month',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

final _accountsProvider = StreamProvider<List<FinAccount>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.finAccountTable,
  )..orderBy([(a) => drift.OrderingTerm.asc(a.bank)])).watch();
});
