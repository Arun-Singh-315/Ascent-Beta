import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';

/// How long a plan can run, step by step on the ◀ ▶ of "Runs for".
const planLengths = [1, 3, 5, 7, 14, 21, 30, 45, 60, 90, 180, 365];

/// "Just today", "5 days", "2 weeks", "3 months", "1 year".
String planLengthName(int days) => switch (days) {
  1 => 'Just today',
  7 => '1 week',
  14 => '2 weeks',
  21 => '3 weeks',
  30 => '30 days',
  60 => '2 months',
  90 => '3 months',
  180 => '6 months',
  365 => '1 year',
  _ => '$days days',
};

/// The plan's knobs: one tap each, Undo on all, no forms. Move the rest,
/// start now, squeeze or stretch, longer or shorter breaks, drop the nice
/// to haves, take today off, and how many days it runs.
class PlanKnobs extends ConsumerWidget {
  const PlanKnobs({
    super.key,
    required this.plan,
    required this.now,
    required this.onDone,
  });
  final LivePlan plan;
  final DateTime now;

  /// Says what changed (with its Undo), or that nothing could.
  final void Function(PlanUndo? undo, String message, String nothing) onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final store = ref.read(buddyPlansProvider);
    final recipe = plan.recipe;
    final open = plan.steps.where((s) => !s.done).toList();
    final anyNice = open.any((s) => s.taskId != null && plan.isNice(s.taskId!));
    final gap = recipe?.breakMinutes ?? (plan.receipt['break'] as int? ?? 0);
    final days = recipe?.days ?? 1;
    final weekdaysOnly =
        recipe != null &&
        recipe.weekdays.length == 5 &&
        !recipe.weekdays.contains(6) &&
        !recipe.weekdays.contains(7);

    Future<void> run(
      Future<PlanUndo?> Function() change,
      String message, [
      String nothing = 'Nothing to change there.',
    ]) async {
      AscentHaptics.selectionClick();
      onDone(await change(), message, nothing);
    }

    Widget knob(
      String key,
      String label,
      IconData? icon,
      VoidCallback? onTap, {
      String? tooltip,
    }) => AscentButton.tonal(
      key: ValueKey('knob_$key'),
      compact: true,
      icon: icon,
      label: label,
      tooltip: tooltip,
      onPressed: onTap,
    );

    final i = planLengths.indexWhere((d) => d >= days);
    final at = i < 0 ? planLengths.length - 1 : i;
    final shorter = at > 0 ? planLengths[at - 1] : null;
    final longer = at < planLengths.length - 1 ? planLengths[at + 1] : null;

    /// One "volume" line: what it is, where it stands, − and +.
    Widget dial(
      String key,
      String title,
      String value, {
      required String less,
      required String more,
      VoidCallback? onLess,
      VoidCallback? onMore,
    }) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: title,
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  TextSpan(
                    text: '  $value',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AscentButton.icon(
            key: ValueKey('knob_${key}_less'),
            icon: AppIcons.remove,
            tooltip: less,
            onPressed: onLess,
          ),
          AscentButton.icon(
            key: ValueKey('knob_${key}_more'),
            icon: AppIcons.add,
            tooltip: more,
            onPressed: onMore,
          ),
        ],
      ),
    );

    final divider = Divider(height: 1, thickness: 1, color: t.separator);

    return AscentCard.solid(
      key: const ValueKey('plan_knobs'),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              'Change it · one tap, Undo always there',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ),
          if (open.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                knob(
                  'start_now',
                  'Start now',
                  AppIcons.playArrow,
                  () => run(
                    () => store.flowFrom(plan.id, now),
                    'Starting from now',
                    'It already starts now.',
                  ),
                ),
                knob(
                  'earlier',
                  '15 min',
                  AppIcons.chevronLeft,
                  () => run(() => store.shift(plan.id, -15), '15 min earlier'),
                  tooltip: '15 min earlier',
                ),
                knob(
                  'later',
                  '15 min',
                  AppIcons.chevronRight,
                  () => run(() => store.shift(plan.id, 15), '15 min later'),
                  tooltip: '15 min later',
                ),
              ],
            ),
            const SizedBox(height: 6),
            dial(
              'length',
              'Each step',
              '±10 min',
              less: 'Each step 10 min shorter',
              more: 'Each step 10 min longer',
              onLess: () => run(
                () => store.stretch(plan.id, -10, now),
                'Each step 10 min shorter',
              ),
              onMore: () => run(
                () => store.stretch(plan.id, 10, now),
                'Each step 10 min longer',
              ),
            ),
            divider,
            dial(
              'breaks',
              'Breaks',
              gap == 0 ? 'none' : '$gap min',
              less: 'Shorter breaks',
              more: 'Longer breaks',
              onLess: gap == 0
                  ? null
                  : () => run(
                      () => store.breaks(plan.id, -5, now),
                      gap - 5 <= 0 ? 'No breaks' : 'Breaks ${gap - 5} min',
                    ),
              onMore: gap >= 60
                  ? null
                  : () => run(
                      () => store.breaks(plan.id, 5, now),
                      'Breaks ${gap + 5} min',
                    ),
            ),
            divider,
          ],
          dial(
            'days',
            'Runs for',
            planLengthName(days),
            less: shorter == null
                ? 'Shortest already'
                : 'Run for ${planLengthName(shorter)}',
            more: longer == null
                ? 'Longest already'
                : 'Run for ${planLengthName(longer)}',
            onLess: shorter == null || recipe == null
                ? null
                : () => run(
                    () => store.setDays(plan.id, shorter),
                    'Runs for ${planLengthName(shorter)}',
                  ),
            onMore: longer == null
                ? null
                : () => run(
                    () => store.setDays(plan.id, longer),
                    'Runs for ${planLengthName(longer)}',
                  ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (open.isNotEmpty) ...[
                knob(
                  'drop_nice',
                  'Drop nice-to-haves',
                  AppIcons.starOutline,
                  anyNice
                      ? () => run(
                          () => store.dropNice(plan.id, now),
                          recipe == null
                              ? 'Nice-to-haves moved to tomorrow'
                              : 'Nice-to-haves off for today',
                        )
                      : null,
                  tooltip: anyNice
                      ? null
                      : 'Mark a step as nice to have first (tap it)',
                ),
                knob(
                  'not_today',
                  'Not today',
                  AppIcons.eventBusy,
                  () => run(
                    () => store.notToday(plan.id, now),
                    recipe == null
                        ? 'Moved to tomorrow'
                        : 'Today is off. Back tomorrow.',
                  ),
                ),
              ],
              if (recipe != null)
                knob(
                  'weekdays',
                  weekdaysOnly ? 'Every day instead' : 'Weekdays only',
                  null,
                  () => run(
                    () => store.setDays(
                      plan.id,
                      days,
                      weekdays: weekdaysOnly ? const {} : const {1, 2, 3, 4, 5},
                    ),
                    weekdaysOnly ? 'Every day' : 'Weekdays only',
                  ),
                ),
            ],
          ),
          if (recipe != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 8, 0),
              child: Text(
                'Each day is made fresh from this plan. Changing a step '
                'changes it for the days after too.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
        ],
      ),
    );
  }
}
