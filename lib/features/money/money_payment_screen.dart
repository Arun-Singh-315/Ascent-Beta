import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/actions/open_apps.dart';
import '../../core/actions/quick_apps.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_dispute.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/finance/fin_types.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import 'add_transaction_sheet.dart';
import 'money_act_today_screen.dart';
import 'money_activity.dart';
import 'money_more_screens.dart';
import 'money_rules_screen.dart';
import 'money_verify_screen.dart';

void openPayment(BuildContext context, FinanceTransaction tx) =>
    pushMoney(context, MoneyPaymentScreen(id: tx.id));

/// Everything about one payment, the others with the same person or shop,
/// and Edit, Change category and Delete in plain sight.
class MoneyPaymentScreen extends ConsumerStatefulWidget {
  const MoneyPaymentScreen({super.key, required this.id});
  final int id;

  @override
  ConsumerState<MoneyPaymentScreen> createState() => _MoneyPaymentScreenState();
}

class _MoneyPaymentScreenState extends ConsumerState<MoneyPaymentScreen> {
  bool _leaving = false;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allTxnsProvider);
    final tx = all.value?.where((x) => x.id == widget.id).firstOrNull;
    return MoneyScaffold(
      title: tx?.title ?? 'Payment',
      body: tx != null
          ? _page(tx, all.value!)
          : all.isLoading || _leaving
          ? const ListSkeleton()
          : Center(
              child: Text(
                'This payment was removed.',
                style: AscentTextStyles.body.copyWith(
                  color: context.tokens.labelSecondary,
                ),
              ),
            ),
    );
  }

  Widget _page(FinanceTransaction tx, List<FinanceTransaction> all) {
    final t = context.tokens;
    final line = FinEngine.lineOf(tx);
    final same = [
      for (final x in all)
        if (x.id != tx.id &&
            (tx.merchantKey != null
                ? x.merchantKey == tx.merchantKey
                : x.title.toLowerCase() == tx.title.toLowerCase()))
          x,
    ];
    Widget fact(String name, String value) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          Text(value, style: AscentTextStyles.row.copyWith(color: t.label)),
        ],
      ),
    );
    return CustomScrollView(
      key: const ValueKey('money_payment'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(AppSpace.s16),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: CalmSummary(
                  numbers: [
                    (
                      money(line.amountMinor, line.currency),
                      txnKindLabel(line.kind),
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
              SliverToBoxAdapter(
                child: AscentCard.solid(
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      fact(
                        'When',
                        DateFormat('EEE d MMM y, h:mm a').format(tx.date),
                      ),
                      fact('Category', line.category),
                      fact(
                        'Account',
                        [
                          tx.account,
                          if (tx.accountLast4 != null)
                            'ending ${tx.accountLast4}',
                        ].join(' · '),
                      ),
                      if (visibleTxNote(tx.notes).isNotEmpty)
                        fact('Notes', visibleTxNote(tx.notes)),
                      if (complaintNumberOf(tx.notes) != null)
                        fact('Complaint #', complaintNumberOf(tx.notes)!),
                      if (tx.refId != null) fact('Reference', tx.refId!),
                      fact(
                        'Added',
                        tx.uuid?.startsWith('trip:') == true
                            ? 'From a trip booking — edit your share anytime'
                            : tx.origin == 'auto'
                            ? 'Found in your messages'
                            : 'By you',
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s16)),
              SliverToBoxAdapter(
                child: Builder(
                  builder: (context) {
                    final quick = quickAppForMerchant(tx.title, tx.merchantKey);
                    return Wrap(
                      spacing: AppSpace.s8,
                      runSpacing: AppSpace.s8,
                      children: [
                        AscentButton.tonal(
                          key: const ValueKey('money_payment_edit'),
                          label: 'Edit',
                          icon: AppIcons.edit,
                          onPressed: () async {
                            final nav = Navigator.of(context);
                            final res = await AddTransactionSheet.show(
                              context,
                              transactionToEdit: tx,
                            );
                            if (res == 'deleted' && mounted) {
                              nav.maybePop();
                            }
                          },
                        ),
                        AscentButton.secondary(
                          key: const ValueKey('money_payment_again'),
                          label: 'Log again',
                          icon: AppIcons.repeat,
                          onPressed: () => AddTransactionSheet.show(
                            context,
                            initialData: {
                              'title': tx.title,
                              'amount':
                                  tx.amount.truncateToDouble() == tx.amount
                                  ? tx.amount.toInt()
                                  : tx.amount,
                              'category': tx.category,
                              'account': tx.account,
                              'type': tx.type,
                              'notes': visibleTxNote(tx.notes),
                            },
                          ),
                        ),
                        if (quick != null)
                          AscentButton.secondary(
                            key: const ValueKey('money_payment_quick_app'),
                            label: '${quick.verb} · ${quick.app.name}',
                            icon: AppIcons.openInNew,
                            onPressed: () => openQuickApp(
                              context,
                              ref.read(openAppsProvider),
                              quick.app,
                            ),
                          ),
                        AscentButton.secondary(
                          key: const ValueKey('money_payment_remember'),
                          label: 'Name & remember',
                          icon: AppIcons.labelOutline,
                          onPressed: () => showRememberMerchantSheet(
                            context,
                            ref,
                            txnId: tx.id,
                            currentTitle: tx.title,
                            currentCategory: line.category,
                            existingKey: tx.merchantKey,
                          ),
                        ),
                        AscentButton.secondary(
                          key: const ValueKey('money_payment_category'),
                          label: 'Change category',
                          icon: AppIcons.labelOutline,
                          onPressed: () => changeTxnCategory(context, ref, tx),
                        ),
                        AscentButton.secondary(
                          key: const ValueKey('money_payment_verify'),
                          label: txVerifyStateOf(tx) == TxVerifyState.disputed
                              ? 'Act today'
                              : "Not mine?",
                          onPressed: () => pushMoney(
                            context,
                            txVerifyStateOf(tx) == TxVerifyState.disputed
                                ? MoneyActTodayScreen(txId: tx.id)
                                : MoneyVerifyScreen(txId: tx.id),
                          ),
                        ),
                        if (tx.origin == 'auto')
                          AscentButton.secondary(
                            key: const ValueKey('money_payment_source'),
                            label: 'See message',
                            icon: AppIcons.visibility,
                            onPressed: () async {
                              final engine = await ref.read(
                                finEngineProvider.future,
                              );
                              final text = await engine
                                  .originalTextForTransaction(tx.id);
                              if (!context.mounted) return;
                              await AscentDialog.alert(
                                context: context,
                                title: 'Imported message',
                                content:
                                    text ??
                                    'The original message text was cleared (Ascent keeps it for 90 days).',
                                buttonLabel: 'Close',
                              );
                            },
                          ),
                        AscentButton.destructive(
                          key: const ValueKey('money_payment_delete'),
                          label: 'Delete',
                          icon: AppIcons.deleteOutline,
                          onPressed: () async {
                            _leaving = true;
                            final nav = Navigator.of(context);
                            await deleteTxn(context, ref, tx);
                            if (mounted) nav.pop();
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s16)),
              if (same.isNotEmpty)
                CalmGroups(
                  groups: [
                    CalmGroup(
                      id: 'same',
                      title: 'Others with ${tx.title}',
                      count: same.length,
                      row: (_, i) => MoneyTxnRow(tx: same[i], showDate: true),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What a payment was, in words.
String txnKindLabel(FinKind kind) => switch (kind) {
  FinKind.refund => 'Refund',
  FinKind.reversal => 'Reversed',
  FinKind.transfer => 'Between your accounts',
  FinKind.cardBillPayment => 'Card bill',
  FinKind.investment => 'Invested',
  FinKind.income => 'Income',
  FinKind.cashWithdrawal => 'Cash taken out',
  FinKind.failed => 'Didn’t go through',
  FinKind.purchase => 'Spent',
};
