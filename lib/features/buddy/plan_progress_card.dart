import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/buddy/plan_progress.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import 'your_plans_screen.dart' show PlanDayStrip;

/// How a plan of many days is going, in only the numbers that matter:
/// how much gets done, the streak, the days kept, the days as a strip,
/// and what slips most with a one-tap fix.
class PlanProgressCard extends ConsumerWidget {
  const PlanProgressCard({
    super.key,
    required this.plan,
    required this.now,
    required this.onDone,
  });
  final LivePlan plan;
  final DateTime now;
  final void Function(PlanUndo? undo, String message) onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final g = planProgress(plan, now);
    final share = g.share;

    Widget number(String key, String value, String label, {Color? color}) =>
        Expanded(
          child: Column(
            key: ValueKey('progress_$key'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.bigNumber,
                  ).copyWith(color: color ?? t.label),
                ),
              ),
              Text(
                label,
                maxLines: 2,
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ],
          ),
        );

    final slips = g.slips;
    final slipping = slips == null
        ? null
        : plan.steps
              .where((s) => s.title == slips.$1 && s.taskId != null)
              .firstOrNull;

    return AscentCard.solid(
      key: const ValueKey('plan_progress_card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How it’s going',
            style: AscentTextStyles.label.copyWith(color: t.label),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              number(
                'share',
                share == null ? '–' : '${(share * 100).round()}%',
                'of steps done',
              ),
              number(
                'streak',
                g.streak == 0 ? '–' : '${g.streak}',
                g.streak == 1 ? 'day in a row' : 'days in a row',
                color: g.streak > 0 ? t.warning : null,
              ),
              number(
                'kept',
                g.countedDays == 0 ? '–' : '${g.keptDays}/${g.countedDays}',
                'days fully done',
                color: g.countedDays > 0 && g.keptDays == g.countedDays
                    ? t.success
                    : null,
              ),
            ],
          ),
          if (g.strip.length > 1) ...[
            const SizedBox(height: 16),
            PlanDayStrip(days: g.strip, size: 18),
            const SizedBox(height: 6),
            Text(
              '${DateFormat('d MMM').format(g.strip.first.$1)} – '
              '${DateFormat('d MMM').format(g.strip.last.$1)}',
              style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
            ),
          ],
          if (slips != null) ...[
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 1, color: t.separator),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(AppIcons.insights, size: 18, color: t.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${slips.$1} slipped ${slips.$2} times',
                    key: const ValueKey('progress_slips'),
                    style: AscentTextStyles.meta.copyWith(color: t.label),
                  ),
                ),
                if (slipping != null && !plan.isNice(slipping.taskId!))
                  AscentButton.tonal(
                    key: const ValueKey('progress_make_nice'),
                    compact: true,
                    label: 'Make it optional',
                    tooltip: 'Mark ${slips.$1} as nice to have',
                    onPressed: () async => onDone(
                      await ref
                          .read(buddyPlansProvider)
                          .setNice(plan.id, slipping.taskId!, true),
                      '${slips.$1} is now nice to have',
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
