import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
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
import 'money_act_today_screen.dart';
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
import 'money_verify_screen.dart';

enum _LedgerTab { all, sorted, unsorted }

/// Money v2 — Executive frosted glass mini-screen cards:
/// - Obsidian Glass Hero Card with plain-English spend narrative + `In / Net / Bills due`
/// - Amber `1px`-rim frosted alert card for suspicious SMS debits → `Did you make this payment?`
/// - Red `1px`-rim disputed card when marked unauthorized → `Act today`
/// - 4 compact action tiles (`Limit | Bills & SIPs | Accounts | Insights`)
/// - `Where it went` top-3 proportional bars + `Other / To check` footer
/// - Clean `All | Sorted | Unsorted (N)` ledger + pinned `+ Add payment` CTA.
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

  /// Lean 3 starter defaults + user's most-used recent categories.
  List<String> _smartQuickCategories(List<FinanceTransaction> txns) {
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
    for (final d in moneyStarterCategories) {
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
    final leaving = ref.watch(leavingNowProvider);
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
    final median = medianSpendingMinor(o.current);
    final suspicious = [
      for (final x in o.current)
        if (looksSuspiciousPayment(x, medianMinor: median)) x,
    ];
    final disputed = [
      for (final x in year)
        if (txVerifyStateOf(x) == TxVerifyState.disputed) x,
    ];
    final suspiciousTotal = suspicious.fold<int>(
      0,
      (sum, x) => sum + FinEngine.lineOf(x).amountMinor,
    );
    final billsDueMinor = leaving.fold<int>(
      0,
      (sum, item) => sum + (item.amountMinor ?? 0),
    );
    final toSort = unsorted(o.current)
        .where(
          (x) =>
              txVerifyStateOf(x) != TxVerifyState.wrongEntry &&
              txVerifyStateOf(x) != TxVerifyState.disputed &&
              txVerifyStateOf(x) != TxVerifyState.refunded,
        )
        .toList();
    final unsortedCount = toSort.length + reviews.length;
    final quickCats = _smartQuickCategories(year);
    final verdict = moneyVerdict(o, period, money);

    final visibleCurrent = [
      for (final x in o.current)
        if (txVerifyStateOf(x) != TxVerifyState.wrongEntry) x,
    ];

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
      body: Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey('money_scroll'),
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s8,
                AppSpace.s16,
                AppSpace.s20,
              ),
              children: [
                // 1. Obsidian Glass Hero Mini-Screen
                _MoneyHeroCard(
                  overview: o,
                  verdictText: verdict == null
                      ? null
                      : '${verdict.before}${verdict.change}${verdict.after}',
                  suspiciousTotalMinor: suspiciousTotal,
                  billsDueMinor: billsDueMinor,
                  periodLabel: _periodLabel(period),
                ),

                // 2. Disputed / Unauthorized Alert Card (when active)
                if (disputed.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.s12),
                  _AlertGlassCard(
                    key: const ValueKey('money_disputed_banner'),
                    danger: true,
                    title:
                        '${money(FinEngine.lineOf(disputed.first).amountMinor)} disputed — Act today',
                    subtitle: [
                      disputed.first.title,
                      if (complaintNumberOf(disputed.first.notes) != null)
                        'Ref #${complaintNumberOf(disputed.first.notes)}',
                    ].join(' · '),
                    actionLabel: 'Open',
                    onTap: () => pushMoney(
                      context,
                      MoneyActTodayScreen(txId: disputed.first.id),
                    ),
                  ),
                ],

                // 3. Suspicious SMS / Alert Card (when triggered)
                if (suspicious.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.s12),
                  _AlertGlassCard(
                    key: const ValueKey('money_alert_banner'),
                    danger: false,
                    title:
                        'Check this ${money(FinEngine.lineOf(suspicious.first).amountMinor)} payment',
                    subtitle:
                        '${suspicious.first.title} · ${DateFormat('d MMM').format(suspicious.first.date)} · ${suspiciousReasonOf(suspicious.first)}',
                    actionLabel: 'Review',
                    onTap: () => pushMoney(
                      context,
                      MoneyVerifyScreen(txId: suspicious.first.id),
                    ),
                  ),
                ],

                const SizedBox(height: AppSpace.s12),

                // 4. 4 Compact Action Tiles (2×2 at narrow/large text, 4-up normally)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final compactGrid =
                        constraints.maxWidth < 340 ||
                        MediaQuery.textScalerOf(context).scale(1) > 1.35;
                    final limitTile = _ActionTile(
                      key: const ValueKey('money_tile_limit'),
                      label: 'Limit',
                      value: o.budgetMinor == null
                          ? 'Set'
                          : money(o.budgetMinor!),
                      onTap: () =>
                          pushMoney(context, const BudgetsGoalsScreen()),
                    );
                    final billsTile = _ActionTile(
                      key: const ValueKey('money_tile_bills'),
                      label: 'Bills',
                      value: leaving.isEmpty ? 'None' : '${leaving.length}',
                      onTap: () =>
                          pushMoney(context, const MoneySubscriptionsScreen()),
                    );
                    final accountsTile = _ActionTile(
                      key: const ValueKey('money_tile_accounts'),
                      label: 'Accounts',
                      value: 'View',
                      onTap: () =>
                          pushMoney(context, const MoneyAccountsScreen()),
                    );
                    final insightsTile = _ActionTile(
                      key: const ValueKey('money_tile_insights'),
                      label: 'Insights',
                      value: 'Charts',
                      onTap: () =>
                          pushMoney(context, const MoneyChartsScreen()),
                    );
                    if (compactGrid) {
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: limitTile),
                              const SizedBox(width: 8),
                              Expanded(child: billsTile),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: accountsTile),
                              const SizedBox(width: 8),
                              Expanded(child: insightsTile),
                            ],
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: limitTile),
                        const SizedBox(width: 8),
                        Expanded(child: billsTile),
                        const SizedBox(width: 8),
                        Expanded(child: accountsTile),
                        const SizedBox(width: 8),
                        Expanded(child: insightsTile),
                      ],
                    );
                  },
                ),

                // 5. Where it went (top 3 proportional bars + Other / To check)
                if (o.now.byCategory.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.s12),
                  _WhereItWentCard(
                    byCategory: o.now.byCategory,
                    toCheckMinor: suspiciousTotal,
                    onTapCategory: (cat) => pushMoney(
                      context,
                      MoneyTransactionsScreen(category: cat),
                    ),
                  ),
                ],

                const SizedBox(height: AppSpace.s12),

                // 6. Clean 3-way filter: All | Sorted | Unsorted (N)
                AscentSegmentedControl<_LedgerTab>(
                  key: const ValueKey('money_ledger_tabs'),
                  selected: _tab,
                  onChanged: (next) {
                    AscentHaptics.selectionClick();
                    setState(() => _tab = next);
                  },
                  segments: [
                    const AscentSegment(value: _LedgerTab.all, label: 'All'),
                    const AscentSegment(
                      value: _LedgerTab.sorted,
                      label: 'Sorted',
                    ),
                    AscentSegment(
                      value: _LedgerTab.unsorted,
                      label: unsortedCount > 0
                          ? 'Unsorted ($unsortedCount)'
                          : 'Unsorted',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s12),

                // 7. Recent / Sorted / Unsorted glass summary card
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
                    _LedgerTab.all => _buildAllCard(
                      context,
                      visibleCurrent,
                      leaving,
                      unsortedCount,
                    ),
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
          ),

          // Pinned bottom CTA (never buried behind scroll)
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              10,
              AppSpace.s16,
              12,
            ),
            decoration: BoxDecoration(
              color: t.canvas,
              border: Border(top: BorderSide(color: t.separator)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: AscentButton.primary(
                  key: const ValueKey('money_add'),
                  label: 'Add payment',
                  icon: AppIcons.add,
                  onPressed: () => AddTransactionSheet.show(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllCard(
    BuildContext context,
    List<FinanceTransaction> current,
    List<Leaving> leaving,
    int unsortedCount,
  ) {
    final t = context.tokens;
    final list = _showAllRows ? current : current.take(20).toList();
    final repeats = leaving.take(3).toList();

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
          Row(
            children: [
              Expanded(
                child: Text(
                  'RECENT',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ),
              if (unsortedCount > 0)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _tab = _LedgerTab.unsorted),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      '$unsortedCount to confirm ›',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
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
                onTap: () {
                  final vState = txVerifyStateOf(list[i]);
                  if (vState == TxVerifyState.disputed) {
                    pushMoney(context, MoneyActTodayScreen(txId: list[i].id));
                  } else if (looksSuspiciousPayment(list[i])) {
                    pushMoney(context, MoneyVerifyScreen(txId: list[i].id));
                  } else {
                    pushMoney(context, MoneyPaymentScreen(id: list[i].id));
                  }
                },
              ),
            ],
          if (current.length > 20) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: AscentButton.ghost(
                label: _showAllRows
                    ? 'Show less'
                    : 'View all ${current.length}',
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

class _MoneyHeroCard extends StatelessWidget {
  const _MoneyHeroCard({
    required this.overview,
    required this.verdictText,
    required this.suspiciousTotalMinor,
    required this.billsDueMinor,
    required this.periodLabel,
  });

  final MoneyOverview overview;
  final String? verdictText;
  final int suspiciousTotalMinor;
  final int billsDueMinor;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark
        ? CalmBluePalette.glassHeaderBaseDark
        : CalmBluePalette.glassHeaderBaseLight;
    final rim = dark
        ? CalmBluePalette.glassHeaderRimDark
        : CalmBluePalette.glassHeaderRimLight;
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final spent = overview.now.spentMinor;
    final cleanSpent = (spent - suspiciousTotalMinor).clamp(0, spent);

    final narrative = suspiciousTotalMinor > 0
        ? '${money(suspiciousTotalMinor)} needs checking. '
              'Without it you’ve spent ${money(cleanSpent)}.'
        : [
            if (verdictText != null) verdictText,
            if (overview.now.incomeMinor > 0)
              'Net ${money(overview.now.netMinor)} after spending',
          ].join(' · ');

    return Container(
      key: const ValueKey('money_summary'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: rim, width: 1),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base,
            Color.alphaBlend(
              CalmBluePalette.glassHeaderCobalt.withValues(alpha: 0.34),
              base,
            ),
            Color.alphaBlend(
              CalmBluePalette.glassHeaderTeal.withValues(alpha: 0.22),
              base,
            ),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'SPENT · ${periodLabel.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.eyebrow.copyWith(color: muted),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${overview.now.count} ${overview.now.count == 1 ? 'entry' : 'entries'}',
                style: AscentTextStyles.meta.copyWith(color: muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              spent == 0 ? '–' : money(spent),
              key: const ValueKey('money_spent'),
              style: AscentTextStyles.tabular(
                AscentTextStyles.bigNumber,
              ).copyWith(color: ink, fontSize: 32, height: 1.08),
            ),
          ),
          if (narrative.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              narrative,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(color: soft, height: 1.38),
            ),
          ],
          const SizedBox(height: 12),
          Container(height: 1, color: rim.withValues(alpha: 0.45)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _HeroStat(
                  label: 'In',
                  value: overview.now.incomeMinor == 0
                      ? '–'
                      : money(overview.now.incomeMinor),
                  ink: ink,
                  muted: muted,
                ),
              ),
              Expanded(
                child: _HeroStat(
                  label: overview.budgetLeftMinor != null
                      ? (overview.budgetLeftMinor! >= 0 ? 'Left' : 'Over')
                      : 'Net',
                  value: overview.budgetLeftMinor != null
                      ? money(overview.budgetLeftMinor!.abs())
                      : money(overview.now.netMinor),
                  ink: ink,
                  muted: muted,
                ),
              ),
              Expanded(
                child: _HeroStat(
                  label: 'Bills due',
                  value: billsDueMinor == 0 ? '–' : money(billsDueMinor),
                  ink: ink,
                  muted: muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    required this.ink,
    required this.muted,
  });

  final String label;
  final String value;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: AscentTextStyles.meta.copyWith(color: muted, fontSize: 11),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AscentTextStyles.tabular(
          AscentTextStyles.label,
        ).copyWith(color: ink, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _AlertGlassCard extends StatelessWidget {
  const _AlertGlassCard({
    super.key,
    required this.danger,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  final bool danger;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = danger ? t.danger : t.warning;
    final tint = danger
        ? (dark ? CalmBluePalette.darkDangerTint : CalmBluePalette.dangerTint)
        : (dark
              ? CalmBluePalette.darkWarningTint
              : CalmBluePalette.warningTint);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.55), width: 1),
        ),
        child: Row(
          children: [
            Icon(AppIcons.warningAmber, size: 18, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: t.label,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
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
              '$actionLabel ›',
              style: AscentTextStyles.meta.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelTertiary,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.label.copyWith(
                color: t.label,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhereItWentCard extends StatelessWidget {
  const _WhereItWentCard({
    required this.byCategory,
    required this.toCheckMinor,
    required this.onTapCategory,
  });

  final Map<String, int> byCategory;
  final int toCheckMinor;
  final ValueChanged<String> onTapCategory;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sorted = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top3 = sorted.take(3).toList();
    final otherMinor = sorted.skip(3).fold<int>(0, (s, e) => s + e.value);
    final maxVal = top3.isEmpty ? 1 : top3.first.value;

    return AscentCard(
      key: const ValueKey('money_where_it_went'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'WHERE IT WENT',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < top3.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onTapCategory(top3[i].key),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          top3[i].key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        money(top3[i].value),
                        style: AscentTextStyles.tabular(
                          AscentTextStyles.label,
                        ).copyWith(color: t.label),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (top3[i].value / maxVal).clamp(0.04, 1.0),
                      minHeight: 5,
                      backgroundColor:
                          Theme.of(context).brightness == Brightness.dark
                          ? CalmBluePalette.darkTrack
                          : CalmBluePalette.track,
                      valueColor: AlwaysStoppedAnimation(t.action),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (otherMinor > 0 || toCheckMinor > 0) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: t.separator),
            const SizedBox(height: 8),
            Row(
              children: [
                if (otherMinor > 0)
                  Text(
                    'Other ${money(otherMinor)}',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                const Spacer(),
                if (toCheckMinor > 0)
                  Text(
                    'To check ${money(toCheckMinor)}',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.warning,
                      fontWeight: FontWeight.w600,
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

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.tx, required this.onTap});
  final FinanceTransaction tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final line = FinEngine.lineOf(tx);
    final vState = txVerifyStateOf(tx);
    final isIncome = line.kind == FinKind.income;
    final isDisputed = vState == TxVerifyState.disputed;
    final isRefunded = vState == TxVerifyState.refunded;
    final sign = isIncome ? '+' : (isDisputed || isRefunded ? '' : '−');
    final date = DateFormat('d MMM').format(tx.date);
    final statusSuffix = isDisputed
        ? ' · Disputed'
        : isRefunded
        ? ' · Refunded'
        : '';
    final cat = tx.category.isEmpty ? 'Unsorted' : tx.category;
    final initial = tx.title.trim().isEmpty
        ? '₹'
        : tx.title.trim()[0].toUpperCase();

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isDisputed
                    ? (Theme.of(context).brightness == Brightness.dark
                          ? CalmBluePalette.darkDangerTint
                          : CalmBluePalette.dangerTint)
                    : t.recessed,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDisputed
                      ? t.danger.withValues(alpha: 0.45)
                      : t.separator,
                ),
              ),
              child: Text(
                initial,
                style: AscentTextStyles.label.copyWith(
                  color: isDisputed ? t.danger : t.labelSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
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
                    '$cat · $date$statusSuffix',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: isDisputed ? t.danger : t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$sign${money(line.amountMinor)}',
              style: AscentTextStyles.tabular(AscentTextStyles.label).copyWith(
                color: isDisputed
                    ? t.danger
                    : isIncome
                    ? t.success
                    : t.label,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
