import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_providers.dart';
import '../../core/finance/fin_types.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';
import 'add_transaction_sheet.dart';
import 'money_format.dart';

/// The icon for a category.
IconData categoryIcon(String category) =>
    switch (FinCategory.fromLegacy(category)) {
      FinCategory.food => AppIcons.restaurant,
      FinCategory.groceries => AppIcons.shoppingBasket,
      FinCategory.shopping => AppIcons.shoppingBag,
      FinCategory.transport => AppIcons.directionsTransit,
      FinCategory.fuel => AppIcons.localFireDepartment,
      FinCategory.bills => AppIcons.bolt,
      FinCategory.rent => AppIcons.home,
      FinCategory.health => AppIcons.fitnessCenter,
      FinCategory.entertainment => AppIcons.liveTv,
      FinCategory.travel => AppIcons.flightTakeoff,
      FinCategory.education => AppIcons.school,
      FinCategory.subscriptions => AppIcons.repeat,
      FinCategory.personalCare => AppIcons.spa,
      FinCategory.investments => AppIcons.savings,
      FinCategory.people => AppIcons.personOutline,
      FinCategory.transfers => AppIcons.swapHoriz,
      FinCategory.cash => AppIcons.payments,
      FinCategory.income => AppIcons.arrowDownward,
      FinCategory.refunds => AppIcons.undo,
      _ => AppIcons.moreHoriz,
    };

/// A category's colour: muted, for icon tiles and bars only.
Color categoryTint(BuildContext context, String category) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final (l, d) = switch (FinCategory.fromLegacy(category)) {
    FinCategory.food => (CalmBluePalette.catFood, CalmBluePalette.darkCatFood),
    FinCategory.groceries => (
      CalmBluePalette.catGroceries,
      CalmBluePalette.darkCatGroceries,
    ),
    FinCategory.shopping => (
      CalmBluePalette.catShopping,
      CalmBluePalette.darkCatShopping,
    ),
    FinCategory.transport => (
      CalmBluePalette.catTransport,
      CalmBluePalette.darkCatTransport,
    ),
    FinCategory.fuel => (CalmBluePalette.catFuel, CalmBluePalette.darkCatFuel),
    FinCategory.bills => (
      CalmBluePalette.catBills,
      CalmBluePalette.darkCatBills,
    ),
    FinCategory.rent => (CalmBluePalette.catRent, CalmBluePalette.darkCatRent),
    FinCategory.health => (
      CalmBluePalette.catHealth,
      CalmBluePalette.darkCatHealth,
    ),
    FinCategory.entertainment => (
      CalmBluePalette.catFun,
      CalmBluePalette.darkCatFun,
    ),
    FinCategory.travel => (
      CalmBluePalette.catTravel,
      CalmBluePalette.darkCatTravel,
    ),
    FinCategory.education => (
      CalmBluePalette.catEducation,
      CalmBluePalette.darkCatEducation,
    ),
    FinCategory.subscriptions => (
      CalmBluePalette.catSubs,
      CalmBluePalette.darkCatSubs,
    ),
    FinCategory.personalCare => (
      CalmBluePalette.catCare,
      CalmBluePalette.darkCatCare,
    ),
    FinCategory.people => (
      CalmBluePalette.catPeople,
      CalmBluePalette.darkCatPeople,
    ),
    FinCategory.investments => (
      CalmBluePalette.catInvest,
      CalmBluePalette.darkCatInvest,
    ),
    FinCategory.income || FinCategory.refunds => (
      CalmBluePalette.catGroceries,
      CalmBluePalette.darkCatGroceries,
    ),
    _ => (CalmBluePalette.catNeutral, CalmBluePalette.darkCatNeutral),
  };
  return dark ? d : l;
}

/// A category's icon on a tile of its colour.
class CategoryTile extends StatelessWidget {
  const CategoryTile(this.category, {super.key, this.size = 40});
  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = categoryTint(context, category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Icon(categoryIcon(category), size: size * .48, color: c),
    );
  }
}

/// Every Money screen: the warm Money backdrop behind a clear scaffold.
class MoneyScaffold extends StatelessWidget {
  const MoneyScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });
  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => AscentBackdrop(
    tone: BackdropTone.money,
    child: AscentScaffold(
      title: title,
      actions: actions,
      backgroundColor: Colors.transparent,
      floatingActionButton: floatingActionButton,
      body: body,
    ),
  );
}

/// Whole rupees, or the currency code and two decimals for others.
String money(int minor, [String currency = 'INR']) => currency == 'INR'
    ? inr(minor / 100)
    : '$currency ${(minor / 100).toStringAsFixed(2)}';

/// One transaction as a grouped row: its category's coloured tile, the
/// payee, one quiet line (what and when) and the amount, bold at the end
/// where the eye looks for it. Spending reads plain, money in (income,
/// refunds) green with a plus, money that only moved (transfers, card
/// bills, investments) quiet.
class MoneyTxnRow extends ConsumerWidget {
  const MoneyTxnRow({super.key, required this.tx, this.showDate = false});
  final FinanceTransaction tx;
  final bool showDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final line = FinEngine.lineOf(tx);
    final kind = line.kind;
    final inflow = kind == FinKind.income || kind.reducesSpending;
    final moved = !inflow && !kind.isSpending;
    final what = switch (kind) {
      FinKind.refund => 'Refund',
      FinKind.reversal => 'Reversed',
      FinKind.transfer => 'Between your accounts',
      FinKind.cardBillPayment => 'Card bill',
      FinKind.investment => 'Invested',
      _ => line.category,
    };
    final when = showDate
        ? DateFormat('d MMM, h:mm a').format(tx.date)
        : DateFormat('h:mm a').format(tx.date);
    final amount =
        '${inflow ? '+' : ''}${money(line.amountMinor, line.currency)}';
    return GroupedRow(
      key: ValueKey('money_txn_${tx.id}'),
      leading: CategoryTile(line.category, size: 38),
      title: tx.title,
      subtitle: '$what · $when',
      semanticLabel: '${tx.title}, $what, $amount',
      onTap: () => showTxnActions(context, ref, tx),
      trailing: GroupedRow.value(
        context,
        amount,
        caption: tx.origin == 'auto' ? 'auto' : null,
        color: inflow ? t.success : (moved ? t.labelTertiary : null),
      ),
    );
  }
}

/// "Today", "Yesterday", "Wed 3 Dec".
String dayLabel(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat(d.year == now.year ? 'EEE d MMM' : 'd MMM y').format(d);
}

/// Transactions under day headings, each day with what was spent.
class MoneyDayGroups extends StatelessWidget {
  const MoneyDayGroups({super.key, required this.txns, this.limit});
  final List<FinanceTransaction> txns;

  /// Shows at most this many rows.
  final int? limit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final shown = limit == null ? txns : txns.take(limit!).toList();
    final days = <DateTime, List<FinanceTransaction>>{};
    for (final x in shown) {
      (days[DateTime(x.date.year, x.date.month, x.date.day)] ??= []).add(x);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in days.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    dayLabel(e.key, now),
                    style: AscentTextStyles.label.copyWith(
                      color: t.labelSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  () {
                    var spent = 0;
                    for (final x in e.value) {
                      final l = FinEngine.lineOf(x);
                      if (l.currency != 'INR') continue;
                      if (l.kind.isSpending) spent += l.amountMinor;
                      if (l.kind.reducesSpending) spent -= l.amountMinor;
                    }
                    return spent > 0 ? '${money(spent)} spent' : '';
                  }(),
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        color: t.labelSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          ),
          GroupedList(
            indent: 66,
            rows: [for (final x in e.value) MoneyTxnRow(tx: x)],
          ),
        ],
      ],
    );
  }
}

/// Edit, change category (and teach the merchant), or delete with Undo.
Future<void> showTxnActions(
  BuildContext context,
  WidgetRef ref,
  FinanceTransaction tx,
) async {
  final pick = await showAscentActionMenu<String>(
    context: context,
    title: tx.title,
    actions: const [
      AscentAction('edit', 'Edit', AppIcons.edit),
      AscentAction('category', 'Change category', AppIcons.labelOutline),
      AscentAction('delete', 'Delete', AppIcons.deleteOutline),
    ],
  );
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'edit':
      AddTransactionSheet.show(context, transactionToEdit: tx);
    case 'category':
      final cat = await showAscentActionMenu<String>(
        context: context,
        title: 'Category',
        actions: [
          for (final c in FinCategory.all)
            if (c != FinCategory.income && c != FinCategory.refunds)
              AscentAction(c, c, categoryIcon(c)),
        ],
      );
      if (cat == null || !context.mounted) return;
      AscentHaptics.selectionClick();
      final engine = await ref.read(finEngineProvider.future);
      await engine.setCategory(tx.id, cat);
      if (context.mounted) {
        AscentSnackBar.show(
          context,
          message: tx.merchantKey == null
              ? 'Moved to $cat'
              : 'Moved to $cat. ${tx.title} will go there from now on.',
        );
      }
    case 'delete':
      AscentHaptics.mediumImpact();
      final dao = ref.read(databaseProvider).financeDao;
      await dao.deleteTransaction(tx.id);
      if (context.mounted) {
        AscentSnackBar.undo(
          context,
          message: '${tx.title} deleted',
          onUndo: () => dao.restoreTransaction(tx),
        );
      }
  }
}
