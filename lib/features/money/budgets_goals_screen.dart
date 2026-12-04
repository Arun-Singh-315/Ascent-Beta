import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' as drift;
import 'money_format.dart';

import '../../app/theme/color_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_switch.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'budget_settings_sheet.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';

/// Budgets, savings goals and the evening money check-in, on their own
/// screen (Money's home keeps only the summary).
class BudgetsGoalsScreen extends ConsumerStatefulWidget {
  const BudgetsGoalsScreen({super.key});

  @override
  ConsumerState<BudgetsGoalsScreen> createState() => _BudgetsGoalsScreenState();
}

class _BudgetsGoalsScreenState extends ConsumerState<BudgetsGoalsScreen> {
  Future<void> _toggleExpenseReminder(
    bool enable,
    Reminder? existingReminder,
  ) async {
    final db = ref.read(databaseProvider);
    HapticFeedback.lightImpact();
    if (existingReminder != null) {
      await db.reminderDao.updateReminder(
        ReminderTableCompanion(
          id: drift.Value(existingReminder.id),
          isActive: drift.Value(enable),
          alertSyncPending: const drift.Value(true),
        ),
      );
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: enable
              ? 'Evening expense reflection reminder enabled'
              : 'Evening expense reflection reminder paused',
          icon: enable ? AppIcons.alarmOn : AppIcons.alarmOff,
        );
      }
    } else if (enable) {
      final now = DateTime.now();
      var scheduled = DateTime(now.year, now.month, now.day, 21, 0); // 9:00 PM
      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }
      await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Evening Expense Reflection · Mindful Check-In 🌙',
          scheduledAt: scheduled,
          isActive: const drift.Value(true),
          alertSyncPending: const drift.Value(true),
        ),
      );
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'Daily expense check-in scheduled for 9:00 PM',
          icon: AppIcons.alarmOn,
        );
      }
    }
  }

  Future<void> _deleteSavingsGoal(SavingsGoal goal) async {
    await ref.read(financeDaoProvider).deleteSavingsGoal(goal.id);
    if (mounted) {
      AscentSnackBar.undo(
        context,
        message: 'Goal "${goal.title}" removed',
        onUndo: () async {
          await ref
              .read(financeDaoProvider)
              .insertSavingsGoal(
                SavingsGoalTableCompanion.insert(
                  id: drift.Value(goal.id),
                  title: goal.title,
                  targetAmount: goal.targetAmount,
                  savedAmount: drift.Value(goal.savedAmount),
                  targetDate: drift.Value(goal.targetDate),
                ),
              );
        },
      );
    }
  }

  void _showEditGoalDialog(SavingsGoal goal) {
    final titleController = TextEditingController(text: goal.title);
    final targetController = TextEditingController(
      text: goal.targetAmount.truncateToDouble() == goal.targetAmount
          ? goal.targetAmount.toInt().toString()
          : goal.targetAmount.toString(),
    );

    showAscentCenteredForm<void>(
      context: context,
      maxWidth: 420,
      builder: (ctx) => Material(
        color: ctx.bgSurface,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.s20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Edit Savings Goal',
                    style: AscentTextStyles.displaySmall
                        .copyWith(color: context.textPrimary)
                        .merge(AppTypeRoles.typeRole1),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: titleController,
                decoration: InputDecoration(
                  labelText: 'Goal Title',
                  filled: true,
                  fillColor: context.bgBase,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: targetController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Target Amount (₹)',
                  prefixText: '₹ ',
                  filled: true,
                  fillColor: context.bgBase,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: AscentButton.outlined(
                      label: 'Cancel',
                      compact: true,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AscentButton.tonal(
                      label: 'Save Changes',
                      compact: true,
                      onPressed: () async {
                        final title = titleController.text.trim();
                        final target = double.tryParse(
                          targetController.text.trim(),
                        );
                        if (title.isNotEmpty && target != null && target > 0) {
                          await ref
                              .read(financeDaoProvider)
                              .updateSavingsGoal(
                                SavingsGoalTableCompanion(
                                  id: drift.Value(goal.id),
                                  title: drift.Value(title),
                                  targetAmount: drift.Value(target),
                                  savedAmount: drift.Value(goal.savedAmount),
                                  targetDate: drift.Value(goal.targetDate),
                                ),
                              );
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDepositWithdrawDialog(SavingsGoal goal) {
    final amountController = TextEditingController();
    bool isDeposit = true;

    showAscentCenteredForm<void>(
      context: context,
      maxWidth: 420,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Material(
          color: ctx.bgSurface,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.s20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Fund Goal',
                      style: AscentTextStyles.displaySmall
                          .copyWith(color: context.textPrimary)
                          .merge(AppTypeRoles.typeRole1),
                    ),
                    IconButton(
                      icon: const Icon(AppIcons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${goal.title} · ${inr(goal.savedAmount)} of ${inr(goal.targetAmount)}',
                  style: TextStyle(color: context.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 14),
                AscentSegmentedControl<bool>(
                  segments: const [
                    AscentSegment(value: true, label: 'Deposit (+)'),
                    AscentSegment(value: false, label: 'Withdraw (−)'),
                  ],
                  selected: isDeposit,
                  accented: true,
                  onChanged: (val) => setDialogState(() => isDeposit = val),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isDeposit
                        ? 'Deposit Amount (₹)'
                        : 'Withdraw Amount (₹)',
                    prefixText: '₹ ',
                    filled: true,
                    fillColor: context.bgBase,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [500, 1000, 2000]
                      .map(
                        (amt) => ActionChip(
                          label: Text(
                            '+${inr(amt)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () => setDialogState(() {
                            amountController.text = '$amt';
                          }),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: AscentButton.outlined(
                        label: 'Cancel',
                        compact: true,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AscentButton.tonal(
                        label: isDeposit ? 'Add Funds' : 'Withdraw',
                        compact: true,
                        onPressed: () async {
                          final amt = double.tryParse(
                            amountController.text.trim(),
                          );
                          if (amt != null && amt > 0) {
                            final newTotal = isDeposit
                                ? goal.savedAmount + amt
                                : (goal.savedAmount - amt).clamp(
                                    0.0,
                                    double.infinity,
                                  );
                            await ref
                                .read(financeDaoProvider)
                                .updateSavingsGoal(
                                  SavingsGoalTableCompanion(
                                    id: drift.Value(goal.id),
                                    title: drift.Value(goal.title),
                                    targetAmount: drift.Value(
                                      goal.targetAmount,
                                    ),
                                    savedAmount: drift.Value(newTotal),
                                    targetDate: drift.Value(goal.targetDate),
                                  ),
                                );
                            if (ctx.mounted) Navigator.pop(ctx);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAddGoalDialog() {
    final titleController = TextEditingController();
    final targetController = TextEditingController();
    final savedController = TextEditingController();

    showAscentCenteredForm<void>(
      context: context,
      maxWidth: 420,
      builder: (ctx) => Material(
        color: ctx.bgSurface,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.s20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'New Savings Goal',
                    style: AscentTextStyles.displaySmall
                        .copyWith(color: context.textPrimary)
                        .merge(AppTypeRoles.typeRole1),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: titleController,
                decoration: InputDecoration(
                  labelText: 'Goal Title',
                  hintText: 'e.g. Emergency Fund, Laptop, Course',
                  filled: true,
                  fillColor: context.bgBase,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: targetController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Target Amount (₹)',
                  prefixText: '₹ ',
                  filled: true,
                  fillColor: context.bgBase,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: savedController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Currently Saved (₹, optional)',
                  prefixText: '₹ ',
                  filled: true,
                  fillColor: context.bgBase,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: AscentButton.outlined(
                      label: 'Cancel',
                      compact: true,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AscentButton.tonal(
                      label: 'Create Goal',
                      compact: true,
                      onPressed: () async {
                        final title = titleController.text.trim();
                        final target = double.tryParse(
                          targetController.text.trim(),
                        );
                        final saved =
                            double.tryParse(savedController.text.trim()) ?? 0.0;
                        if (title.isNotEmpty && target != null && target > 0) {
                          await ref
                              .read(financeDaoProvider)
                              .insertSavingsGoal(
                                SavingsGoalTableCompanion.insert(
                                  title: title,
                                  targetAmount: target,
                                  savedAmount: drift.Value(saved),
                                ),
                              );
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final budgetAsync = ref.watch(overallBudgetStreamProvider);
    final budget = budgetAsync.value;
    final monthlyLimit = budget?.monthlyLimit ?? 15000.0;
    final goalsAsync = ref.watch(savingsGoalsStreamProvider);
    final reminders = ref.watch(allRemindersProvider).value ?? const [];
    final expenseReminder = reminders
        .where((r) => r.title.contains('Expense') || r.title.contains('Spend'))
        .firstOrNull;
    final isExpenseReminderActive =
        expenseReminder != null && expenseReminder.isActive;
    return AscentScaffold(
      title: 'Budgets & goals',
      actions: [
        AscentButton.icon(
          icon: AppIcons.tune,
          tooltip: 'Budget limits',
          onPressed: () =>
              BudgetSettingsSheet.show(context, currentBudget: budget),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s20,
          vertical: AppSpace.s16,
        ),
        children: [
          // Monthly Budget Setting Card
          AscentCard(
            variant: AscentCardVariant.outlined,
            padding: const EdgeInsets.all(AppSpace.s18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Overall Monthly Budget',
                      style: AscentTextStyles.headlineMedium
                          .copyWith(color: context.textPrimary)
                          .merge(AppTypeRoles.typeRole10),
                    ),
                    AscentButton.outlined(
                      label: 'Edit Limit',
                      expanded: false,
                      onPressed: () => BudgetSettingsSheet.show(
                        context,
                        currentBudget: budget,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${inr(monthlyLimit)} Limit',
                  style: AscentTextStyles.displaySmall
                      .copyWith(color: context.textPrimary)
                      .merge(AppTypeRoles.typeRole46),
                ),
                const SizedBox(height: 4),
                Text(
                  'Daily target: ${inr((budget?.dailyLimit ?? (monthlyLimit / 30)))}/day',
                  style: AscentTextStyles.bodySmall.copyWith(
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Daily Mindful Expense Check-in Card
          AscentCard(
            variant: AscentCardVariant.outlined,
            padding: const EdgeInsets.all(AppSpace.s16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: g.clay.withValues(alpha: 0.12),
                    borderRadius: AppGeometry.roundedr10,
                  ),
                  child: Icon(
                    AppIcons.nightlightRound,
                    color: g.clay,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Evening Expense Reflection',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: g.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Daily gentle nudge at 9:00 PM to record spending & reflect on mindful choices.',
                        style: TextStyle(color: g.inkMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AscentSwitch(
                  key: const ValueKey('expense_reminder_switch'),
                  value: isExpenseReminderActive,
                  onChanged: (val) =>
                      _toggleExpenseReminder(val, expenseReminder),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Savings Goals Header
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Savings Goals',
                style: AscentTextStyles.headlineMedium
                    .copyWith(color: context.textPrimary)
                    .merge(AppTypeRoles.typeRole13),
              ),
              AscentButton.outlined(
                icon: AppIcons.add,
                label: 'New Goal',
                expanded: false,
                onPressed: _showAddGoalDialog,
              ),
            ],
          ),
          const SizedBox(height: 12),

          goalsAsync.when(
            data: (goals) {
              if (goals.isEmpty) {
                return AscentCard(
                  variant: AscentCardVariant.outlined,
                  padding: const EdgeInsets.all(AppSpace.s24),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          AppIcons.savings,
                          size: 36,
                          color: context.accentPrimary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No Savings Goals Added',
                          style: AscentTextStyles.labelLarge.copyWith(
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Set goals for an emergency fund, laptop, or certification.',
                          style: AscentTextStyles.bodySmall.copyWith(
                            color: context.textMuted,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }

              return Column(
                children: goals.map((g) {
                  final percent = (g.savedAmount / g.targetAmount).clamp(
                    0.0,
                    1.0,
                  );
                  return AscentCard(
                    variant: AscentCardVariant.outlined,
                    margin: const EdgeInsets.only(bottom: AppSpace.s10),
                    padding: const EdgeInsets.all(AppSpace.s16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                g.title,
                                style: AscentTextStyles.headlineMedium
                                    .copyWith(color: context.textPrimary)
                                    .merge(AppTypeRoles.typeRole10),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    AppIcons.edit,
                                    size: 16,
                                    color: context.textMuted,
                                  ),
                                  tooltip: 'Edit goal',
                                  onPressed: () => _showEditGoalDialog(g),
                                ),
                                Text(
                                  '${(percent * 100).toInt()}%',
                                  style:
                                      AscentTextStyles.tabular(
                                            AscentTextStyles.listRowTitle,
                                          )
                                          .copyWith(
                                            color: context.accentPrimary,
                                          )
                                          .merge(AppTypeRoles.typeRole9),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: AppGeometry.roundedr6,
                          child: LinearProgressIndicator(
                            value: percent,
                            minHeight: 6,
                            backgroundColor: context.bgBase,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              context.accentPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Text(
                              '${inr(g.savedAmount)} of ${inr(g.targetAmount)}',
                              style: AscentTextStyles.bodySmall.copyWith(
                                color: context.textMuted,
                              ),
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    AppIcons.addCard,
                                    size: 16,
                                    color: context.accentPrimary,
                                  ),
                                  tooltip: 'Deposit or withdraw funds',
                                  onPressed: () =>
                                      _showDepositWithdrawDialog(g),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    // Quick add ₹500 to savings
                                    await ref
                                        .read(financeDaoProvider)
                                        .updateSavingsGoal(
                                          SavingsGoalTableCompanion(
                                            id: drift.Value(g.id),
                                            title: drift.Value(g.title),
                                            targetAmount: drift.Value(
                                              g.targetAmount,
                                            ),
                                            savedAmount: drift.Value(
                                              g.savedAmount + 500,
                                            ),
                                          ),
                                        );
                                  },
                                  child: const Text(
                                    '+₹500',
                                    style: AppTypeRoles.typeRole27,
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    AppIcons.deleteOutline,
                                    size: 16,
                                    color: context.textMuted,
                                  ),
                                  tooltip: 'Delete goal',
                                  onPressed: () => _deleteSavingsGoal(g),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const ListSkeleton(),
            error: (e, _) => Center(child: Text('Error: $e')),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
