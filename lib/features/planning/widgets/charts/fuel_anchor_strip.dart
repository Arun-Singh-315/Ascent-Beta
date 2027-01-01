import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';

/// Compact horizontal Meal & Hydration readiness strip anchored straight to
/// Ascent Nourish. Tap any meal dot to edit/slot it fast.
class FuelAnchorStrip extends StatelessWidget {
  const FuelAnchorStrip({
    super.key,
    required this.meals,
    required this.waterMl,
    required this.waterGoalMl,
    required this.onTapMeal,
    this.onTapWater,
  });

  final List<MealSlotPlan> meals;
  final int waterMl;
  final int waterGoalMl;
  final ValueChanged<MealSlotPlan> onTapMeal;
  final VoidCallback? onTapWater;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final activeMeals = meals.where((m) => m.enabled).toList();
    final waterL = (waterMl / 1000).toStringAsFixed(1);
    final goalL = (waterGoalMl / 1000).toStringAsFixed(1);
    final waterFrac = waterGoalMl <= 0
        ? 0.0
        : (waterMl / waterGoalMl).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'FUEL & HYDRATION',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.labelTertiary,
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapWater,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.waterDrop, size: 13, color: t.water),
                    const SizedBox(width: 4),
                    Text(
                      '$waterL / $goalL L',
                      style: AscentTextStyles.tabular(
                        AscentTextStyles.caption,
                      ).copyWith(color: t.water, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (activeMeals.isNotEmpty)
          Row(
            children: [
              for (var i = 0; i < activeMeals.length; i++) ...[
                Expanded(
                  child: _MealStep(
                    meal: activeMeals[i],
                    onTap: () {
                      AscentHaptics.selectionClick();
                      onTapMeal(activeMeals[i]);
                    },
                  ),
                ),
                if (i < activeMeals.length - 1)
                  Container(
                    width: 8,
                    height: 1.5,
                    color: activeMeals[i].isDone ? t.success : t.separator,
                  ),
              ],
            ],
          ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: waterFrac,
            minHeight: 4,
            backgroundColor: t.recessed,
            valueColor: AlwaysStoppedAnimation<Color>(t.water),
          ),
        ),
      ],
    );
  }
}

class _MealStep extends StatelessWidget {
  const _MealStep({required this.meal, required this.onTap});
  final MealSlotPlan meal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = meal.isDone
        ? t.success
        : meal.isPlanned
        ? t.action
        : t.labelTertiary;
    final bg = meal.isDone
        ? t.success.withValues(alpha: 0.14)
        : meal.isPlanned
        ? t.actionTint
        : t.recessed;

    return Semantics(
      button: true,
      label:
          '${meal.kind.label}: ${meal.isDone
              ? 'done'
              : meal.isPlanned
              ? meal.title
              : 'not planned'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: meal.isDone
                  ? t.success.withValues(alpha: 0.45)
                  : meal.isPlanned
                  ? t.action.withValues(alpha: 0.30)
                  : t.separator,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                meal.isDone
                    ? AppIcons.checkCircle
                    : meal.isPlanned
                    ? AppIcons.restaurant
                    : AppIcons.add,
                size: 14,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                meal.kind.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.caption.copyWith(
                  fontSize: 10.5,
                  color: meal.isDone || meal.isPlanned
                      ? t.label
                      : t.labelSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
