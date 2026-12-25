import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  _LedgerTab _tab = _LedgerTab.sorted;

  String _periodLabel(MoneyPeriod p) => switch (p) {
    MoneyPeriod.week => 'This week',
    MoneyPeriod.month => 'This month',
    MoneyPeriod.year => 'This year',
  };

  Future<void> _pickPeriod(MoneyPeriod current) async {
    final choice = await showAscentActionMenu<MoneyPeriod>(
      context: context,
      title: 'Period',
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
      body: Column(
        children: [
          // 1. Top Half: Obsidian Hero Command Card (period filter + all core tools inside)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s6,
              AppSpace.s16,
              AppSpace.s10,
            ),
            child: _MoneyHeroCard(
              overview: o,
              verdictText: verdict == null
                  ? null
                  : '${verdict.before}${verdict.change}${verdict.after}',
              suspiciousTotalMinor: suspiciousTotal,
              billsDueMinor: billsDueMinor,
              billsDueCount: leaving.length,
              periodLabel: _periodLabel(period),
              onPickPeriod: () => _pickPeriod(period),
              onOpenBudgets: () =>
                  pushMoney(context, const BudgetsGoalsScreen()),
              onOpenBills: () =>
                  pushMoney(context, const MoneySubscriptionsScreen()),
              onOpenAccounts: () =>
                  pushMoney(context, const MoneyAccountsScreen()),
              onOpenSources: () =>
                  pushMoney(context, const MoneySourcesScreen()),
              onOpenCharts: () =>
                  pushMoney(context, const MoneyChartsScreen()),
            ),
          ),

          // 2. Bottom Half: ONE unified zero-scroll card (Summary | Recent | To check)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                0,
                AppSpace.s16,
                AppSpace.s10,
              ),
              child: AscentCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (disputed.isNotEmpty) ...[
                      _InlineAlertStrip(
                        key: const ValueKey('money_disputed_banner'),
                        danger: true,
                        text:
                            '${money(FinEngine.lineOf(disputed.first).amountMinor)} disputed · Act today',
                        onTap: () => pushMoney(
                          context,
                          MoneyActTodayScreen(txId: disputed.first.id),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ] else if (suspicious.isNotEmpty) ...[
                      _InlineAlertStrip(
                        key: const ValueKey('money_alert_banner'),
                        danger: false,
                        text:
                            'Check ${money(FinEngine.lineOf(suspicious.first).amountMinor)} · ${suspicious.first.title}',
                        onTap: () => pushMoney(
                          context,
                          MoneyVerifyScreen(txId: suspicious.first.id),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    AscentSegmentedControl<_LedgerTab>(
                      key: const ValueKey('money_ledger_tabs'),
                      selected: _tab,
                      onChanged: (next) {
                        AscentHaptics.selectionClick();
                        setState(() => _tab = next);
                      },
                      segments: [
                        const AscentSegment(
                          value: _LedgerTab.sorted,
                          label: 'Summary',
                        ),
                        const AscentSegment(
                          value: _LedgerTab.all,
                          label: 'Recent',
                        ),
                        AscentSegment(
                          value: _LedgerTab.unsorted,
                          label: unsortedCount > 0
                              ? 'Check ($unsortedCount)'
                              : 'Check',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: (txns.isEmpty && reviews.isEmpty && year.isEmpty)
                          ? Center(
                              child: EmptyState.inline(
                                key: const ValueKey('money_empty'),
                                icon: AppIcons.accountBalanceWallet,
                                title: 'No transactions yet',
                                actionLabel: 'Add transaction',
                                onAction: () =>
                                    AddTransactionSheet.show(context),
                              ),
                            )
                          : switch (_tab) {
                              _LedgerTab.sorted => _buildCompactSummaryPane(
                                context,
                                o,
                                suspiciousTotal,
                                visibleCurrent.length,
                              ),
                              _LedgerTab.all => _buildCompactRecentPane(
                                context,
                                visibleCurrent,
                                medianMinor: median,
                              ),
                              _LedgerTab.unsorted => _buildCompactCheckPane(
                                context,
                                toSort,
                                reviews,
                                quickCats,
                              ),
                            },
                    ),
                  ],
                ),
              ),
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
                  label: 'Add transaction',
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

  /// Tab 1 (Summary): Balanced top categories with share %, quick stats strip,
  /// and single clean `Open Statement` action (zero empty void, zero redundant Charts link).
  Widget _buildCompactSummaryPane(
    BuildContext context,
    MoneyOverview o,
    int toCheckMinor,
    int totalCount,
  ) {
    final t = context.tokens;
    final sorted = o.now.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top4 = sorted.take(4).toList();
    final totalOut = sorted.fold<int>(0, (s, e) => s + e.value);
    final otherMinor = sorted.skip(4).fold<int>(0, (s, e) => s + e.value);
    final maxVal = top4.isEmpty ? 1 : top4.first.value;
    final avgMinor = totalCount > 0 ? (totalOut ~/ totalCount) : 0;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (top4.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                'No categorized spending in this period yet.',
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          )
        else ...[
          Expanded(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < top4.length; i++) ...[
                    if (i > 0) const SizedBox(height: 11),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => pushMoney(
                        context,
                        MoneyTransactionsScreen(category: top4[i].key),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  top4[i].key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.row.copyWith(
                                    color: t.label,
                                    fontSize: 13.8,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${totalOut > 0 ? ((top4[i].value * 100) / totalOut).round() : 0}%',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelTertiary,
                                  fontSize: 11.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                money(top4[i].value),
                                style: AscentTextStyles.tabular(
                                  AscentTextStyles.label,
                                ).copyWith(color: t.label, fontSize: 13.5),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: (top4[i].value / maxVal).clamp(0.05, 1.0),
                              minHeight: 6,
                              backgroundColor: dark
                                  ? CalmBluePalette.darkTrack
                                  : CalmBluePalette.track,
                              valueColor: AlwaysStoppedAnimation(t.action),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  // Compact stats strip so Summary feels rich and complete — never empty!
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: dark ? t.recessed : CalmBluePalette.recessed,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SummaryMiniMetric(
                            label: 'Entries',
                            value: '$totalCount',
                          ),
                        ),
                        Expanded(
                          child: _SummaryMiniMetric(
                            label: 'Avg / entry',
                            value: avgMinor > 0 ? money(avgMinor) : '—',
                          ),
                        ),
                        Expanded(
                          child: _SummaryMiniMetric(
                            label: toCheckMinor > 0 ? 'To check' : 'Other',
                            value: toCheckMinor > 0
                                ? money(toCheckMinor)
                                : (otherMinor > 0 ? money(otherMinor) : '—'),
                            warn: toCheckMinor > 0,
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
        const SizedBox(height: 8),
        Divider(height: 1, color: t.separator),
        InkWell(
          key: const ValueKey('money_open_transactions'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => pushMoney(context, const MoneyTransactionsScreen()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  totalCount > 0
                      ? 'Open Statement ($totalCount)'
                      : 'Open Statement',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.action,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.2,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(AppIcons.chevronRight, size: 17, color: t.action),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Tab 2 (Recent): Latest 3 compact rows (zero scroll!) + Open Statement link.
  Widget _buildCompactRecentPane(
    BuildContext context,
    List<FinanceTransaction> current, {
    int? medianMinor,
  }) {
    final t = context.tokens;
    final list = current.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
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
                } else if (looksSuspiciousPayment(
                  list[i],
                  medianMinor: medianMinor,
                )) {
                  pushMoney(context, MoneyVerifyScreen(txId: list[i].id));
                } else {
                  pushMoney(context, MoneyPaymentScreen(id: list[i].id));
                }
              },
            ),
          ],
        const Spacer(),
        Divider(height: 1, color: t.separator),
        InkWell(
          key: const ValueKey('money_open_transactions'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => pushMoney(context, const MoneyTransactionsScreen()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    current.length > 3
                        ? 'View all ${current.length} transactions'
                        : 'Open full Statement',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(AppIcons.chevronRight, size: 17, color: t.labelTertiary),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Tab 3 (Check): Up to 2 uncategorized items + SMS review link (zero scroll!).
  Widget _buildCompactCheckPane(
    BuildContext context,
    List<FinanceTransaction> toSort,
    List<FinReviewItem> reviews,
    List<String> quickCats,
  ) {
    final t = context.tokens;
    if (toSort.isEmpty && reviews.isEmpty) {
      return Center(
        child: Text(
          'All caught up. Nothing left to check.',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      );
    }
    final shown = toSort.take(2).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reviews.isNotEmpty) ...[
          InkWell(
            key: const ValueKey('money_found'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => openMoneyReview(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${reviews.length} detected in SMS & apps · Review',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
                ],
              ),
            ),
          ),
          if (shown.isNotEmpty) Divider(height: 1, color: t.separator),
        ],
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) Divider(height: 1, color: t.separator),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        shown[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.row.copyWith(
                          color: t.label,
                          fontSize: 13.8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      money(FinEngine.lineOf(shown[i]).amountMinor),
                      style: AscentTextStyles.tabular(
                        AscentTextStyles.label,
                      ).copyWith(color: t.label, fontSize: 13.2),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final c in quickCats)
                      AscentButton.secondary(
                        label: c.split(' ').first,
                        compact: true,
                        onPressed: () => _quickCategorize(shown[i], c),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const Spacer(),
        Divider(height: 1, color: t.separator),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => pushMoney(context, const MoneySortScreen()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    toSort.length > 2
                        ? 'Categorize all ${toSort.length} transactions'
                        : 'Open Sort queue',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(AppIcons.chevronRight, size: 17, color: t.labelTertiary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _InlineAlertStrip extends StatelessWidget {
  const _InlineAlertStrip({
    super.key,
    required this.danger,
    required this.text,
    required this.onTap,
  });

  final bool danger;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final accent = danger ? t.danger : t.warning;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(
              danger ? AppIcons.warningAmber : AppIcons.infoOutline,
              size: 15,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.2,
                ),
              ),
            ),
            Icon(AppIcons.chevronRight, size: 16, color: accent),
          ],
        ),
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
    required this.billsDueCount,
    required this.periodLabel,
    required this.onPickPeriod,
    required this.onOpenBudgets,
    required this.onOpenBills,
    required this.onOpenAccounts,
    required this.onOpenSources,
    required this.onOpenCharts,
  });

  final MoneyOverview overview;
  final String? verdictText;
  final int suspiciousTotalMinor;
  final int billsDueMinor;
  final int billsDueCount;
  final String periodLabel;
  final VoidCallback onPickPeriod;
  final VoidCallback onOpenBudgets;
  final VoidCallback onOpenBills;
  final VoidCallback onOpenAccounts;
  final VoidCallback onOpenSources;
  final VoidCallback onOpenCharts;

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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SPENT',
                      style: AscentTextStyles.eyebrow.copyWith(color: muted),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${overview.now.count} ${overview.now.count == 1 ? 'transaction' : 'transactions'}',
                      style: AscentTextStyles.meta.copyWith(
                        color: muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Period filter moved INSIDE the hero card from header
              InkWell(
                key: const ValueKey('money_period_picker'),
                borderRadius: BorderRadius.circular(999),
                onTap: onPickPeriod,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: CalmBluePalette.glassHeaderTileActive,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: rim, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        periodLabel,
                        style: AscentTextStyles.meta.copyWith(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(AppIcons.expandMore, size: 15, color: ink),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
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
          const SizedBox(height: 12),
          Container(height: 1, color: rim.withValues(alpha: 0.35)),
          const SizedBox(height: 10),
          // Core actions promoted directly from eliminated ⋯ menu (ZERO duplicates below!)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroToolChip(
                key: const ValueKey('money_tile_limit'),
                icon: AppIcons.savings,
                label: overview.budgetMinor == null
                    ? 'Budgets'
                    : 'Budget ${money(overview.budgetMinor!)}',
                ink: ink,
                rim: rim,
                onTap: onOpenBudgets,
              ),
              _HeroToolChip(
                key: const ValueKey('money_tile_bills'),
                icon: AppIcons.repeat,
                label: billsDueCount > 0
                    ? 'Bills & SIPs ($billsDueCount)'
                    : 'Bills & SIPs',
                ink: ink,
                rim: rim,
                onTap: onOpenBills,
              ),
              _HeroToolChip(
                key: const ValueKey('money_tile_accounts'),
                icon: AppIcons.accountBalance,
                label: 'Accounts',
                ink: ink,
                rim: rim,
                onTap: onOpenAccounts,
              ),
              _HeroToolChip(
                key: const ValueKey('money_tile_sources'),
                icon: AppIcons.inbox,
                label: 'Auto-track',
                ink: ink,
                rim: rim,
                onTap: onOpenSources,
              ),
              _HeroToolChip(
                key: const ValueKey('money_tile_insights'),
                icon: AppIcons.barChart,
                label: 'Charts',
                ink: ink,
                rim: rim,
                onTap: onOpenCharts,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroToolChip extends StatelessWidget {
  const _HeroToolChip({
    super.key,
    required this.icon,
    required this.label,
    required this.ink,
    required this.rim,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color ink;
  final Color rim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(999),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderTileIdle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: rim.withValues(alpha: 0.65), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: ink),
          const SizedBox(width: 5),
          Text(
            label,
            style: AscentTextStyles.meta.copyWith(
              color: ink,
              fontSize: 11.8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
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

class _SummaryMiniMetric extends StatelessWidget {
  const _SummaryMiniMetric({
    required this.label,
    required this.value,
    this.warn = false,
  });

  final String label;
  final String value;
  final bool warn;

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
            fontSize: 10.8,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.tabular(AscentTextStyles.label).copyWith(
            color: warn ? t.warning : t.label,
            fontSize: 13.4,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
