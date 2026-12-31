import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/icons/app_icons.dart';
import 'money_activity.dart';
import 'money_data.dart';
import 'money_payment_screen.dart';
import 'money_rules_screen.dart';

/// Payments with no category, one shop at a time: "What was this?" and a
/// tap. The shop is remembered, and all its payments move together.
class MoneySortScreen extends ConsumerStatefulWidget {
  const MoneySortScreen({super.key});

  @override
  ConsumerState<MoneySortScreen> createState() => _MoneySortScreenState();
}

class _MoneySortScreenState extends ConsumerState<MoneySortScreen> {
  final _skipped = <int>{};
  List<FinanceTransaction> _last = const [];
  bool _busy = false;

  static const _not = {
    FinCategory.income,
    FinCategory.refunds,
    FinCategory.transfers,
    FinCategory.investments,
    FinCategory.cash,
  };

  Future<void> _put(List<FinanceTransaction> same, String category) async {
    if (_busy) return;
    setState(() => _busy = true);
    AscentHaptics.selectionClick();
    final engine = await ref.read(finEngineProvider.future);
    for (final x in same) {
      await engine.setCategory(x.id, category);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _last = same;
      });
    }
  }

  /// Takes back the last answer: those payments ask again.
  Future<void> _back() async {
    final engine = await ref.read(finEngineProvider.future);
    await engine.unsort([for (final x in _last) x.id]);
    if (mounted) setState(() => _last = const []);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final period = ref.watch(moneyPeriodProvider);
    final range = MoneyRange.of(period, DateTime.now());
    final loaded = ref.watch(moneyTxnsProvider(range));
    final all = loaded.value ?? const <FinanceTransaction>[];
    final waiting = [
      for (final x in unsorted(all))
        if (!x.date.isBefore(range.from) &&
            !_skipped.contains(x.id) &&
            txVerifyStateOf(x) != TxVerifyState.wrongEntry &&
            txVerifyStateOf(x) != TxVerifyState.disputed &&
            txVerifyStateOf(x) != TxVerifyState.refunded)
          x,
    ];
    final x = waiting.firstOrNull;
    final undo = _last.isEmpty
        ? null
        : AscentButton.ghost(
            key: const ValueKey('money_sort_undo'),
            label: 'Undo ${_last.first.title}',
            onPressed: _back,
          );
    if (x == null) {
      return MoneyScaffold(
        title: 'Sort payments',
        body: loaded.isLoading
            ? const ListSkeleton()
            : ListView(
                padding: const EdgeInsets.all(AppSpace.s16),
                children: [
                  EmptyState(
                    key: const ValueKey('money_sort_done'),
                    icon: AppIcons.check,
                    title: _skipped.isEmpty
                        ? 'All sorted'
                        : 'That’s all for now',
                    subtitle: 'Next time I’ll know these shops on my own.',
                    actionLabel: 'Back to Money',
                    onAction: () => Navigator.of(context).pop(),
                  ),
                  if (undo != null) Center(child: undo),
                ],
              ),
      );
    }
    final same = sameShop(x, waiting);
    final total = same.fold<int>(
      0,
      (n, y) => n + FinEngine.lineOf(y).amountMinor,
    );
    return MoneyScaffold(
      title: 'Sort payments',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text(
            '${waiting.length} left',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s20),
          Text(
            x.title,
            style: AscentTextStyles.sectionHeading.copyWith(color: t.label),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(total),
              style: AscentTextStyles.tabular(
                AscentTextStyles.heroNumber,
              ).copyWith(color: t.label),
            ),
          ),
          Text(
            same.length == 1
                ? DateFormat('EEE d MMM, h:mm a').format(x.date)
                : '${same.length} payments, the last on ${DateFormat('d MMM').format(x.date)}',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s24),
          Text(
            'What was this?',
            style: AscentTextStyles.label.copyWith(color: t.label),
          ),
          const SizedBox(height: AppSpace.s12),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final c in FinCategory.all)
                if (!_not.contains(c))
                  AscentButton.secondary(
                    key: ValueKey('money_sort_$c'),
                    compact: true,
                    icon: categoryIcon(c),
                    label: c,
                    onPressed: _busy ? null : () => _put(same, c),
                  ),
            ],
          ),
          const SizedBox(height: AppSpace.s20),
          Wrap(
            spacing: AppSpace.s8,
            children: [
              AscentButton.ghost(
                key: const ValueKey('money_sort_skip'),
                label: 'Not now',
                onPressed: () =>
                    setState(() => _skipped.addAll(same.map((y) => y.id))),
              ),
              AscentButton.ghost(
                key: const ValueKey('money_sort_rename'),
                label: 'Edit name',
                onPressed: () => showRememberMerchantSheet(
                  context,
                  ref,
                  txnId: x.id,
                  currentTitle: x.title,
                  currentCategory: x.category,
                  existingKey: x.merchantKey,
                ),
              ),
              AscentButton.ghost(
                label: 'See the payment',
                onPressed: () => openPayment(context, x),
              ),
              ?undo,
            ],
          ),
        ],
      ),
    );
  }
}
