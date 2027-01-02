import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/planning/day_planner_provider.dart';
import '../../../core/planning/planner_models.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../nourish/nourish_models.dart';
import '../../nourish/nourish_providers.dart';
import '../sheets/grocery_checklist_sheet.dart';
import '../sheets/meal_editor_sheet.dart';

/// Complete **Meals** lens inside the Unified Planning Hub. Connects straight
/// to **Ascent Nourish** (wellness meals, fruits, juices, nuts, greens, drinks
/// + optional linked water fluid mL) with 1-tap `Had it`, `Repeat yesterday`,
/// and auto-extracted Grocery Checklist.
class MealsLensView extends ConsumerWidget {
  const MealsLensView({super.key, required this.snapshot});
  final DayPlannerSnapshot snapshot;

  Future<void> _toggleDone(
    BuildContext context,
    WidgetRef ref,
    MealSlotPlan slot,
  ) async {
    final dateKey = plannerDateKey(snapshot.day);
    final mealNotifier = ref.read(mealPlanDayProvider(dateKey).notifier);
    final nourishDao = ref.read(nourishDaoProvider);

    if (slot.isDone) {
      final logId = slot.nourishLogId;
      await mealNotifier.updateSlot(
        slot.copyWith(isDone: false, clearNourishLogId: true),
      );
      if (logId != null) {
        try {
          await nourishDao.deleteLogWithUndo(logId);
        } catch (_) {
          if (context.mounted) {
            AscentSnackBar.error(
              context,
              message: 'Could not remove linked Nourish log.',
            );
          }
        }
      }
      AscentHaptics.selectionClick();
      return;
    }

    if (!slot.isPlanned) {
      await showMealEditorSheet(context, dateKey: dateKey, slot: slot);
      return;
    }

    try {
      final cat = NourishCategory.from(slot.category);
      final fluid = slot.fluidMl ?? 0;
      final logId = await nourishDao.logEntry(
        title: slot.title,
        category: cat.name,
        note: slot.note,
        fluidMl: fluid,
        logToWater: fluid > 0,
        at: DateTime(
          snapshot.day.year,
          snapshot.day.month,
          snapshot.day.day,
          slot.effectiveMinute ~/ 60,
          slot.effectiveMinute % 60,
        ),
      );
      await mealNotifier.updateSlot(
        slot.copyWith(isDone: true, nourishLogId: logId),
      );
      AscentHaptics.lightImpact();
      if (!context.mounted) return;
      AscentSnackBar.undo(
        context,
        message: 'Logged ${slot.title} to Nourish',
        onUndo: () async {
          await mealNotifier.updateSlot(
            slot.copyWith(isDone: false, clearNourishLogId: true),
          );
          try {
            await nourishDao.deleteLogWithUndo(logId);
          } catch (_) {
            if (context.mounted) {
              AscentSnackBar.error(
                context,
                message: 'Could not undo linked Nourish log.',
              );
            }
          }
        },
      );
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not log meal right now. Try again.',
        );
      }
    }
  }

  Future<void> _repeatYesterday(BuildContext context, WidgetRef ref) async {
    final dateKey = plannerDateKey(snapshot.day);
    final yesterday = snapshot.day.subtract(const Duration(days: 1));
    final ok = await ref
        .read(mealPlanDayProvider(dateKey).notifier)
        .repeatFromDate(yesterday);
    if (!context.mounted) return;
    if (ok) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(
        context,
        message: 'Copied yesterday’s meals',
        icon: AppIcons.checkCircle,
      );
    } else {
      AscentSnackBar.show(
        context,
        message: 'No planned meals found for yesterday yet.',
        icon: AppIcons.infoOutline,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final dateKey = plannerDateKey(snapshot.day);
    final grocery = ref.watch(groceryChecklistProvider(dateKey));
    final meals = snapshot.meals.where((m) => m.enabled).toList();
    final plannedCount = meals.where((m) => m.isPlanned).length;
    final doneCount = meals.where((m) => m.isDone).length;
    final pct = meals.isEmpty ? 0.0 : plannedCount / meals.length;
    final pendingGrocery = grocery.where((g) => !g.checked).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Meal Rhythm Summary Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: dark ? t.separator : CalmBluePalette.homeCardEdge,
            ),
            boxShadow: dark
                ? null
                : [
                    BoxShadow(
                      color: CalmBluePalette.cardShadow.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'MEAL RHYTHM',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                  Text(
                    '$plannedCount/${meals.length} planned · $doneCount logged',
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.caption,
                    ).copyWith(color: t.success, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 8,
                  backgroundColor: t.recessed,
                  valueColor: AlwaysStoppedAnimation<Color>(t.success),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Meal slot cards
        for (final slot in meals)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _MealCard(
              slot: slot,
              onEdit: () =>
                  showMealEditorSheet(context, dateKey: dateKey, slot: slot),
              onToggleDone: () => _toggleDone(context, ref, slot),
            ),
          ),

        if (meals.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.separator),
            ),
            child: Text(
              'Enable meal anchors in Shape your day (⚙) to plan meals on your timeline.',
              textAlign: TextAlign.center,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ),

        const SizedBox(height: 6),

        // Quick repeat & grocery bridge card
        Container(
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: dark ? t.separator : CalmBluePalette.homeCardEdge,
            ),
          ),
          child: Column(
            children: [
              InkWell(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(18),
                ),
                onTap: () => _repeatYesterday(context, ref),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.repeat, size: 19, color: t.action),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Repeat yesterday’s meals',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Copies slots straight into today',
                              style: AscentTextStyles.caption.copyWith(
                                color: t.labelTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Copy',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.action,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: t.separator),
              InkWell(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(18),
                ),
                onTap: () =>
                    showGroceryChecklistSheet(context, dateKey: dateKey),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.checklist, size: 19, color: t.success),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Grocery checklist',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              grocery.isEmpty
                                  ? 'Auto-built from meal ingredients'
                                  : '$pendingGrocery left of ${grocery.length} items',
                              style: AscentTextStyles.caption.copyWith(
                                color: t.labelTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        AppIcons.chevronRight,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MealCard extends StatelessWidget {
  const _MealCard({
    required this.slot,
    required this.onEdit,
    required this.onToggleDone,
  });

  final MealSlotPlan slot;
  final VoidCallback onEdit;
  final VoidCallback onToggleDone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cat = NourishCategory.from(slot.category);
    final accent = slot.isDone
        ? t.success
        : slot.isPlanned
        ? cat.tint(t)
        : t.labelTertiary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onEdit,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: dark ? t.separator : CalmBluePalette.homeCardEdge,
            ),
            boxShadow: dark
                ? null
                : [
                    BoxShadow(
                      color: CalmBluePalette.cardShadow.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${formatMinuteOfDay(slot.effectiveMinute)} · ${slot.kind.label.toUpperCase()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.tabular(
                                  AscentTextStyles.eyebrow,
                                ).copyWith(color: accent),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              cat.icon,
                              size: 14,
                              color: slot.isPlanned
                                  ? cat.tint(t)
                                  : t.labelTertiary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          slot.isPlanned
                              ? slot.title
                              : 'Tap to plan ${slot.kind.label.toLowerCase()}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.label.copyWith(
                            color: slot.isPlanned ? t.label : t.labelTertiary,
                            fontWeight: slot.isPlanned
                                ? FontWeight.w600
                                : FontWeight.w500,
                            decoration: slot.isDone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (slot.isPlanned &&
                            (slot.note.isNotEmpty ||
                                slot.ingredients.isNotEmpty)) ...[
                          const SizedBox(height: 3),
                          Text(
                            slot.note.isNotEmpty ? slot.note : slot.ingredients,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.caption.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                        if (slot.isPlanned) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Nourish · ${cat.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.caption.copyWith(
                                    color: t.labelTertiary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              slot.isDone
                                  ? AscentButton.ghost(
                                      compact: true,
                                      icon: AppIcons.checkCircle,
                                      label: 'Logged',
                                      onPressed: onToggleDone,
                                    )
                                  : AscentButton.tonal(
                                      compact: true,
                                      icon: AppIcons.check,
                                      label: 'Had it',
                                      onPressed: onToggleDone,
                                    ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
