import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_summary.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import 'budget_settings_sheet.dart';
import 'money_activity.dart';
import 'money_data.dart';

final _budgetsProvider = StreamProvider.autoDispose<List<FinanceBudget>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.financeBudgetTable).watch();
});

/// The monthly budget and how it is going, budgets per category, savings
/// goals, and the evening check-in.
class BudgetsGoalsScreen extends ConsumerWidget {
  const BudgetsGoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final range = MoneyRange.of(MoneyPeriod.month, DateTime.now());
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    final month = FinSummary.of(
      [for (final x in txns) FinEngine.lineOf(x)],
      from: range.from,
      to: range.to,
    );
    final budgets = ref.watch(_budgetsProvider).value ?? const [];
    final overall = budgets.where((b) => b.category == null).firstOrNull;
    final byCategory = [
      for (final b in budgets)
        if (b.category != null) b,
    ];
    final goals = ref.watch(savingsGoalsStreamProvider).value ?? const [];
    final reminders = ref.watch(allRemindersProvider).value ?? const [];
    final checkIn = reminders
        .where((r) => r.title.contains('Expense') || r.title.contains('Spend'))
        .firstOrNull;

    return MoneyScaffold(
      title: 'Budgets & goals',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _OverallBudget(budget: overall, spentMinor: month.spentMinor),
          if (byCategory.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'By category',
              style: AscentTextStyles.section.copyWith(color: t.label),
            ),
            const SizedBox(height: 8),
            AscentCard.solid(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  for (final b in byCategory)
                    _Meter(
                      icon: categoryIcon(b.category!),
                      label: FinCategory.fromLegacy(b.category!),
                      spentMinor:
                          month.byCategory[FinCategory.fromLegacy(
                            b.category!,
                          )] ??
                          0,
                      limitMinor: (b.monthlyLimit * 100).round(),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          AscentCard.solid(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: AscentSwitchRow(
              key: const ValueKey('expense_reminder_switch'),
              title: 'Evening spending check-in',
              helper: 'A reminder at 9 pm to note what you spent today',
              value: checkIn?.isActive ?? false,
              onChanged: (v) => _toggleCheckIn(context, ref, v, checkIn),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Savings goals',
                  style: AscentTextStyles.section.copyWith(color: t.label),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('money_goal_new'),
                label: 'New goal',
                icon: AppIcons.add,
                compact: true,
                onPressed: () => _goalForm(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (goals.isEmpty)
            EmptyState.inline(
              key: const ValueKey('money_goals_empty'),
              icon: AppIcons.savings,
              title: 'Save toward something, e.g. a trip',
              actionLabel: 'Start a goal',
              onAction: () => _goalForm(context, ref),
            )
          else
            GroupedList(rows: [for (final g in goals) _GoalRow(goal: g)]),
        ],
      ),
    );
  }
}

Future<void> _toggleCheckIn(
  BuildContext context,
  WidgetRef ref,
  bool on,
  Reminder? existing,
) async {
  final db = ref.read(databaseProvider);
  HapticFeedback.selectionClick();
  if (existing != null) {
    await db.reminderDao.updateReminder(
      ReminderTableCompanion(
        id: drift.Value(existing.id),
        isActive: drift.Value(on),
        alertSyncPending: const drift.Value(true),
      ),
    );
  } else if (on) {
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, 21);
    if (at.isBefore(now)) at = at.add(const Duration(days: 1));
    await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: 'Spending check-in: note what you spent today',
        scheduledAt: at,
        isActive: const drift.Value(true),
        alertSyncPending: const drift.Value(true),
      ),
    );
  }
  if (context.mounted) {
    AscentSnackBar.show(
      context,
      message: on ? 'Check-in set for 9 pm' : 'Check-in off',
      icon: on ? AppIcons.alarmOn : AppIcons.alarmOff,
    );
  }
}

class _OverallBudget extends StatelessWidget {
  const _OverallBudget({required this.budget, required this.spentMinor});
  final FinanceBudget? budget;
  final int spentMinor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (budget == null) {
      return AscentCard.solid(
        key: const ValueKey('money_budget_card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Monthly budget',
              style: AscentTextStyles.section.copyWith(color: t.label),
            ),
            const SizedBox(height: 4),
            Text(
              'Set a limit and Ascent shows how much is left and what you can spend each day.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 14),
            AscentButton.primary(
              key: const ValueKey('money_budget_set'),
              label: 'Set a budget',
              expanded: true,
              onPressed: () =>
                  BudgetSettingsSheet.show(context, currentBudget: null),
            ),
          ],
        ),
      );
    }
    final limit = (budget!.monthlyLimit * 100).round();
    final left = limit - spentMinor;
    final over = left < 0;
    final now = DateTime.now();
    final days = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
    return AscentCard.solid(
      key: const ValueKey('money_budget_card'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Monthly budget',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('money_budget_change'),
                label: 'Change',
                compact: true,
                onPressed: () =>
                    BudgetSettingsSheet.show(context, currentBudget: budget),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(left.abs()),
              key: const ValueKey('money_budget_left'),
              style: AscentTextStyles.tabular(
                AscentTextStyles.heroNumber,
              ).copyWith(color: over ? t.danger : t.label, fontSize: 36),
            ),
          ),
          Text(
            over
                ? 'over your ${money(limit)} budget'
                : 'left of ${money(limit)} this month',
            style: AscentTextStyles.meta.copyWith(
              color: over ? t.danger : t.labelSecondary,
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: limit == 0 ? 0 : (spentMinor / limit).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: t.recessed,
              color: over
                  ? t.danger
                  : (spentMinor > limit * .85 ? t.warning : t.action),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            over
                ? '${money(spentMinor)} spent so far'
                : '${money(spentMinor)} spent · up to ${money((left / days).floor())} a day keeps you on budget',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ],
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({
    required this.icon,
    required this.label,
    required this.spentMinor,
    required this.limitMinor,
  });
  final IconData icon;
  final String label;
  final int spentMinor, limitMinor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final over = spentMinor > limitMinor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: t.labelSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: AscentTextStyles.row.copyWith(
                          color: t.label,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Text(
                      '${money(spentMinor)} of ${money(limitMinor)}',
                      style: AscentTextStyles.meta.copyWith(
                        color: over ? t.danger : t.labelSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: limitMinor == 0
                        ? 0
                        : (spentMinor / limitMinor).clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: t.recessed,
                    color: over ? t.danger : t.action,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalRow extends ConsumerWidget {
  const _GoalRow({required this.goal});
  final SavingsGoal goal;

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: goal.title,
      actions: const [
        AscentAction('add', 'Add money', AppIcons.add),
        AscentAction('take', 'Take money out', AppIcons.remove),
        AscentAction('edit', 'Edit goal', AppIcons.edit),
        AscentAction('delete', 'Delete goal', AppIcons.deleteOutline),
      ],
    );
    if (!context.mounted || pick == null) return;
    switch (pick) {
      case 'add':
        await _moveForm(context, ref, goal, add: true);
      case 'take':
        await _moveForm(context, ref, goal, add: false);
      case 'edit':
        await _goalForm(context, ref, goal: goal);
      case 'delete':
        HapticFeedback.mediumImpact();
        final dao = ref.read(databaseProvider).financeDao;
        await dao.deleteSavingsGoal(goal.id);
        if (context.mounted) {
          AscentSnackBar.undo(
            context,
            message: '${goal.title} deleted',
            onUndo: () => dao.insertSavingsGoal(goal.toCompanion(true)),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = goal.targetAmount <= 0
        ? 0.0
        : (goal.savedAmount / goal.targetAmount).clamp(0.0, 1.0);
    final done = goal.savedAmount >= goal.targetAmount && goal.targetAmount > 0;
    final left = ((goal.targetAmount - goal.savedAmount) * 100).round();
    return GroupedRow(
      key: ValueKey('money_goal_${goal.id}'),
      leading: _Ring(value: p, done: done),
      title: goal.title,
      subtitle:
          '${money((goal.savedAmount * 100).round())} of ${money((goal.targetAmount * 100).round())}',
      semanticLabel: '${goal.title}, ${(p * 100).floor()} percent saved',
      onTap: () => _menu(context, ref),
      trailing: done
          ? GroupedRow.value(context, 'Reached', color: t.success)
          : GroupedRow.value(context, money(left), caption: 'to go'),
    );
  }
}

/// A goal's progress as a small ring with the percentage inside.
class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.done});
  final double value;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = done ? t.success : t.action;
    return SizedBox(
      width: 40,
      height: 40,
      child: CustomPaint(
        painter: _RingPainter(value, c, t.recessed),
        child: Center(
          child: done
              ? Icon(AppIcons.check, size: 18, color: c)
              : Text(
                  '${(value * 100).floor()}',
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: t.label,
                      ),
                ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 4.0;
    final r = size.width / 2 - w / 2;
    final c = size.center(Offset.zero);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, r, p..color = track);
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -1.5708,
        6.2832 * value,
        false,
        p..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.value != value || o.color != color;
}

/// New goal, or edit one: a name, the target and (when editing) what is
/// saved so far.
Future<void> _goalForm(
  BuildContext context,
  WidgetRef ref, {
  SavingsGoal? goal,
}) {
  final name = TextEditingController(text: goal?.title ?? '');
  final target = TextEditingController(
    text: goal == null ? '' : _plain(goal.targetAmount),
  );
  final saved = TextEditingController(
    text: goal == null ? '' : _plain(goal.savedAmount),
  );
  return showAscentCenteredForm<void>(
    context: context,
    builder: (ctx) => _Form(
      title: goal == null ? 'New savings goal' : 'Edit goal',
      fields: [
        AppTextField(
          key: const ValueKey('money_goal_name'),
          controller: name,
          autofocus: goal == null,
          hintText: 'Goal, e.g. Goa trip',
          textCapitalization: TextCapitalization.sentences,
        ),
        AppTextField(
          key: const ValueKey('money_goal_target'),
          controller: target,
          hintText: 'Target in ₹, e.g. 40000',
          keyboardType: TextInputType.number,
        ),
        if (goal != null)
          AppTextField(
            controller: saved,
            hintText: 'Saved so far in ₹',
            keyboardType: TextInputType.number,
          ),
      ],
      action: goal == null ? 'Create goal' : 'Save changes',
      onSave: () async {
        final title = name.text.trim();
        final tgt = double.tryParse(target.text.trim());
        if (title.isEmpty || tgt == null || tgt <= 0) {
          AscentSnackBar.show(
            ctx,
            message: 'Add a name and a target, e.g. Goa trip, 40000',
          );
          return false;
        }
        final db = ref.read(databaseProvider);
        if (goal == null) {
          await db.financeDao.insertSavingsGoal(
            SavingsGoalTableCompanion.insert(title: title, targetAmount: tgt),
          );
        } else {
          await (db.update(
            db.savingsGoalTable,
          )..where((g) => g.id.equals(goal.id))).write(
            SavingsGoalTableCompanion(
              title: drift.Value(title),
              targetAmount: drift.Value(tgt),
              savedAmount: drift.Value(
                double.tryParse(saved.text.trim()) ?? goal.savedAmount,
              ),
            ),
          );
        }
        return true;
      },
    ),
  );
}

/// Add money to a goal, or take some out.
Future<void> _moveForm(
  BuildContext context,
  WidgetRef ref,
  SavingsGoal goal, {
  required bool add,
}) {
  final amount = TextEditingController();
  return showAscentCenteredForm<void>(
    context: context,
    builder: (ctx) => _Form(
      title: add ? 'Add to ${goal.title}' : 'Take out of ${goal.title}',
      fields: [
        AppTextField(
          key: const ValueKey('money_goal_amount'),
          controller: amount,
          autofocus: true,
          hintText: 'Amount in ₹, e.g. 500',
          keyboardType: TextInputType.number,
        ),
      ],
      action: add ? 'Add' : 'Take out',
      onSave: () async {
        final v = double.tryParse(amount.text.trim());
        if (v == null || v <= 0) {
          AscentSnackBar.show(ctx, message: 'Enter an amount, e.g. 500');
          return false;
        }
        final next = (add ? goal.savedAmount + v : goal.savedAmount - v).clamp(
          0.0,
          double.infinity,
        );
        final db = ref.read(databaseProvider);
        await (db.update(db.savingsGoalTable)
              ..where((g) => g.id.equals(goal.id)))
            .write(SavingsGoalTableCompanion(savedAmount: drift.Value(next)));
        HapticFeedback.lightImpact();
        return true;
      },
    ),
  );
}

String _plain(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

class _Form extends StatefulWidget {
  const _Form({
    required this.title,
    required this.fields,
    required this.action,
    required this.onSave,
  });
  final String title, action;
  final List<Widget> fields;

  /// True when saved (the form closes).
  final Future<bool> Function() onSave;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.raised,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: AscentTextStyles.section.copyWith(color: t.label),
            ),
            const SizedBox(height: 14),
            for (final f in widget.fields) ...[f, const SizedBox(height: 10)],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: AscentButton.secondary(
                    label: 'Cancel',
                    expanded: true,
                    onPressed: _busy ? null : () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AscentButton.primary(
                    key: const ValueKey('money_form_save'),
                    label: widget.action,
                    expanded: true,
                    loading: _busy,
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            final ok = await widget.onSave();
                            if (!context.mounted) return;
                            if (ok) {
                              Navigator.pop(context);
                            } else {
                              setState(() => _busy = false);
                            }
                          },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
