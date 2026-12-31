import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'money_format.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/validation/input_validators.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';

class BudgetSettingsSheet extends ConsumerStatefulWidget {
  final FinanceBudget? currentBudget;

  const BudgetSettingsSheet({super.key, this.currentBudget});

  static Future<void> show(
    BuildContext context, {
    FinanceBudget? currentBudget,
  }) {
    return showAscentCenteredForm<void>(
      context: context,
      maxWidth: 520,
      builder: (ctx) => Material(
        color: ctx.tokens.raised,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: BudgetSettingsSheet(currentBudget: currentBudget),
      ),
    );
  }

  @override
  ConsumerState<BudgetSettingsSheet> createState() =>
      _BudgetSettingsSheetState();
}

class _BudgetSettingsSheetState extends ConsumerState<BudgetSettingsSheet> {
  final _monthlyController = TextEditingController();
  final _dailyController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.currentBudget != null) {
      _monthlyController.text = widget.currentBudget!.monthlyLimit
          .toStringAsFixed(0);
      if (widget.currentBudget!.dailyLimit != null) {
        _dailyController.text = widget.currentBudget!.dailyLimit!
            .toStringAsFixed(0);
      }
    } else {
      // A visible, editable starting point.
      _monthlyController.text = '15000';
    }
  }

  @override
  void dispose() {
    _monthlyController.dispose();
    _dailyController.dispose();
    super.dispose();
  }

  Future<void> _saveBudget() async {
    final monthlyErr = validateAmount(
      _monthlyController.text,
      field: 'Monthly budget',
      min: 1,
      max: 1000000000,
    );
    if (monthlyErr != null) {
      AscentSnackBar.error(context, message: monthlyErr);
      return;
    }
    final monthly = parseMoneyInput(_monthlyController.text)!;

    final dailyText = _dailyController.text.trim();
    double? daily;
    if (dailyText.isNotEmpty) {
      final dailyErr = validateAmount(
        dailyText,
        field: 'Daily target',
        min: 1,
        max: monthly,
      );
      if (dailyErr != null) {
        AscentSnackBar.error(context, message: dailyErr);
        return;
      }
      daily = parseMoneyInput(dailyText);
    }

    await ref
        .read(financeDaoProvider)
        .setOverallBudget(monthly, dailyLimit: daily);

    if (mounted) {
      Navigator.pop(context);
      AscentSnackBar.show(
        context,
        message: 'Budget set to ${inr(monthly)} a month',
        duration: const Duration(seconds: 2),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget rupee() => SizedBox(
      width: 40,
      child: Center(
        child: Text(
          '₹',
          style: AscentTextStyles.value.copyWith(
            color: t.labelSecondary,
            fontSize: 18,
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Monthly budget',
            style: AscentTextStyles.section.copyWith(color: t.label),
          ),
          const SizedBox(height: 4),
          Text(
            'How much you want to spend in a month. Ascent works out what is left and a daily amount.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 14),
          AppTextField(
            key: const ValueKey('money_budget_monthly'),
            controller: _monthlyController,
            autofocus: true,
            hintText: 'e.g. 15000',
            prefixIcon: rupee(),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 10),
          Text(
            'Daily target (optional)',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 6),
          AppTextField(
            key: const ValueKey('money_budget_daily'),
            controller: _dailyController,
            hintText: 'e.g. 500',
            prefixIcon: rupee(),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: AscentButton.secondary(
                  label: 'Cancel',
                  expanded: true,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AscentButton.primary(
                  key: const ValueKey('money_budget_save'),
                  label: 'Save',
                  expanded: true,
                  onPressed: _saveBudget,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
