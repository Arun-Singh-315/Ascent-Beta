import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'water_alert_card.dart';
import 'water_charts.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/color_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/history_action.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';
import 'package:ascent/shared/widgets/ascent_button.dart';

/// Apple iPhone Health-inspired Hydration Tracker Screen.
/// Minimalist, high-performance, informative, zero scroll lag,
/// with high-volume structured history protection and 100% overflow immunity.
class HydrationScreen extends ConsumerStatefulWidget {
  const HydrationScreen({super.key});

  @override
  ConsumerState<HydrationScreen> createState() => _HydrationScreenState();
}

class _HydrationScreenState extends ConsumerState<HydrationScreen> {
  final TextEditingController _goalController = TextEditingController();
  final TextEditingController _customMlController = TextEditingController();
  bool _showAllLogs = false;

  @override
  void dispose() {
    _goalController.dispose();
    _customMlController.dispose();
    super.dispose();
  }

  void _showSetGoalDialog(int currentGoal) {
    _goalController.text = currentGoal.toString();
    showAscentFrostedDialog<void>(
      context: context,
      builder: (ctx) {
        final g = ctx.glass;
        return AscentDialog(
          title: 'Daily Water Target',
          contentWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set your daily hydration goal in milliliters (mL):',
                style: AscentTextStyles.bodyMedium.copyWith(
                  color: ctx.textMuted,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _goalController,
                keyboardType: TextInputType.number,
                autofocus: true,
                style: AscentTextStyles.displaySmall.copyWith(
                  color: g.clay,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  suffixText: 'mL',
                  suffixStyle: TextStyle(color: ctx.textMuted),
                  filled: true,
                  fillColor: ctx.bgSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                AscentButton.outlined(
                  label: 'Cancel',
                  compact: true,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
                AscentButton.tonal(
                  label: 'Save Target',
                  compact: true,
                  onPressed: () async {
                    final newGoal = int.tryParse(_goalController.text.trim());
                    if (newGoal != null && newGoal > 0) {
                      AscentHaptics.mediumImpact();
                      await ref
                          .read(waterDaoProvider)
                          .setDailyWaterGoal(newGoal);
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _showCustomIntakeDialog() {
    _customMlController.clear();
    showAscentFrostedDialog<void>(
      context: context,
      builder: (ctx) {
        final g = ctx.glass;
        return AscentDialog(
          title: 'Log Custom Amount',
          contentWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter fluid amount consumed:',
                style: AscentTextStyles.bodyMedium.copyWith(
                  color: ctx.textMuted,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _customMlController,
                keyboardType: TextInputType.number,
                autofocus: true,
                style: AscentTextStyles.displaySmall.copyWith(
                  color: g.clay,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: '350',
                  suffixText: 'mL',
                  suffixStyle: TextStyle(color: ctx.textMuted),
                  filled: true,
                  fillColor: ctx.bgSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                AscentButton.outlined(
                  label: 'Cancel',
                  compact: true,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
                AscentButton.tonal(
                  label: 'Add Intake',
                  compact: true,
                  onPressed: () async {
                    final amount = int.tryParse(
                      _customMlController.text.trim(),
                    );
                    if (amount != null && amount > 0) {
                      AscentHaptics.mediumImpact();
                      await ref.read(waterDaoProvider).addWater(amount);
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _logWater(int ml) async {
    AscentHaptics.mediumImpact();
    await ref.read(waterDaoProvider).addWater(ml);
  }

  void _undoLast() async {
    AscentHaptics.lightImpact();
    final logs = await ref.read(todayWaterLogsStreamProvider.future);
    if (logs.isNotEmpty) {
      await ref.read(waterDaoProvider).deleteWater(logs.first.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final goalAsync = ref.watch(dailyWaterGoalStreamProvider);
    final logsAsync = ref.watch(todayWaterLogsStreamProvider);
    final historyAsync = ref.watch(past7DaysHydrationStreamProvider);

    final targetMl = math.max(1, goalAsync.value ?? 2500);

    final g = context.glass;

    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: 'Hydration',
      subtitle: 'Your daily water',
      actions: [
        const HistoryAction(module: 'hydration'),
        IconButton(
          tooltip: 'Edit Daily Target',
          icon: Icon(AppIcons.settings, color: g.clay),
          onPressed: () {
            AscentHaptics.lightImpact();
            _showSetGoalDialog(targetMl);
          },
        ),
      ],
      body: LayoutBuilder(
        builder: (context, box) {
          // One view on a normal phone: today's ring and the quick log stay
          // put; the week and today's logs scroll under them.
          final fill =
              box.maxHeight >= 640 &&
              MediaQuery.textScalerOf(context).scale(1) < 1.3;
          final top = <Widget>[
            // ── 1. Today: litres, ring, pace and the day as a line ─────
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: WaterToday(
                drinks: [
                  for (final l in logsAsync.value ?? const <WaterLog>[])
                    (l.timestamp, l.amountMl),
                ],
                goalMl: targetMl,
                now: DateTime.now(),
                onUndo: _undoLast,
              ),
            ),

            const SizedBox(height: 16),

            // ── 2. Apple Health Quick Intake Grid ───────────────────────
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'Add a drink',
                  style: AscentTextStyles.section.copyWith(
                    color: context.textPrimary,
                    fontSize: 17,
                  ),
                ),
                AscentButton.ghost(
                  key: const ValueKey('hydration_custom'),
                  label: 'Custom amount',
                  icon: AppIcons.add,
                  compact: true,
                  onPressed: _showCustomIntakeDialog,
                ),
              ],
            ),
            const SizedBox(height: 8),

            LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 360;
                final buttonWidth =
                    (constraints.maxWidth - (isNarrow ? 8 : 24)) /
                    (isNarrow ? 2 : 4);

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in const [
                      (150, 'Cup', AppIcons.localCafe),
                      (250, 'Glass', AppIcons.localDrink),
                      (500, 'Bottle', AppIcons.waterDrop),
                      (750, 'Flask', AppIcons.water),
                    ])
                      SizedBox(
                        width: buttonWidth,
                        child: _AppleQuickIntakeButton(
                          amount: item.$1,
                          label: item.$2,
                          icon: item.$3,
                          onTap: () => _logWater(item.$1),
                        ),
                      ),
                  ],
                );
              },
            ),

            const SizedBox(height: 20),
          ];
          final rest = <Widget>[
            // ── 3. 7-Day Hydration Insights (Apple Health Bars) ───────────
            historyAsync.when(
              data: (history) => history.isEmpty
                  ? const SizedBox.shrink()
                  : AscentCard.solid(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                      child: WaterWeek(history: history, goalMl: targetMl),
                    ),
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),

            const SizedBox(height: 20),

            // ── 4. Structured High-Volume Today's Logs Card ───────────────
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'Today',
                  style: AscentTextStyles.section.copyWith(
                    color: context.textPrimary,
                    fontSize: 17,
                  ),
                ),
                Text(
                  '${logsAsync.value?.length ?? 0} entries',
                  style: AscentTextStyles.captionMedium.copyWith(
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            logsAsync.when(
              loading: () => const ListSkeleton(),
              error: (err, _) => Padding(
                padding: const EdgeInsets.all(AppSpace.s16),
                child: Text(
                  'Unable to load logs: $err',
                  style: TextStyle(color: context.textMuted),
                ),
              ),
              data: (logs) {
                if (logs.isEmpty) {
                  return AscentCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpace.s32,
                      horizontal: AppSpace.s20,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            AppIcons.waterDrop,
                            size: 32,
                            color: context.textMuted.withValues(alpha: 0.4),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No drinks logged yet today',
                            style: AscentTextStyles.bodyMedium.copyWith(
                              color: context.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tap the quick intake buttons to log water',
                            style: AscentTextStyles.captionMedium.copyWith(
                              color: context.textMuted.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // High-volume protection: cap initial preview to top 4 logs
                final visibleLogs = _showAllLogs ? logs : logs.take(4).toList();

                return AscentCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s16,
                    vertical: AppSpace.s8,
                  ),
                  child: Column(
                    children: [
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: visibleLogs.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          color: g.line.withValues(alpha: 0.4),
                        ),
                        itemBuilder: (ctx, index) {
                          final log = visibleLogs[index];
                          final timeStr = DateFormat(
                            'h:mm a',
                          ).format(log.timestamp);

                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: g.claySoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    AppIcons.localDrink,
                                    size: 16,
                                    color: g.clay,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '+${log.amountMl} mL',
                                        style: AscentTextStyles.bodyMedium
                                            .copyWith(
                                              color: context.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        timeStr,
                                        style: AscentTextStyles.captionMedium
                                            .copyWith(color: context.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    AppIcons.deleteOutline,
                                    size: 18,
                                    color: context.textMuted,
                                  ),
                                  tooltip: 'Delete Log',
                                  onPressed: () async {
                                    AscentHaptics.lightImpact();
                                    final dao = ref.read(waterDaoProvider);
                                    await dao.deleteWater(log.id);
                                    if (!context.mounted) return;
                                    AscentSnackBar.undo(
                                      context,
                                      message: '${log.amountMl} ml removed',
                                      onUndo: () => dao.addWaterForDate(
                                        log.amountMl,
                                        log.timestamp,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),

                      // Expand / Collapse Toggle for High-Volume Data
                      if (logs.length > 4) ...[
                        Divider(
                          height: 1,
                          color: g.line.withValues(alpha: 0.4),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Center(
                            child: AscentButton.ghost(
                              label: _showAllLogs
                                  ? 'Show less'
                                  : 'Show all ${logs.length}',
                              icon: _showAllLogs
                                  ? AppIcons.keyboardArrowUp
                                  : AppIcons.keyboardArrowDown,
                              iconAtEnd: true,
                              compact: true,
                              onPressed: () {
                                AscentHaptics.selectionClick();
                                setState(() => _showAllLogs = !_showAllLogs);
                              },
                            ),
                          ),
                        ),
                      ],

                      Divider(height: 1, color: g.line.withValues(alpha: 0.4)),
                      // Direct Link to Full History Module
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Center(
                          child: AscentButton.ghost(
                            label: 'Full history',
                            icon: AppIcons.history,
                            compact: true,
                            onPressed: () =>
                                context.push('/history?module=hydration'),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 24),
            const SizedBox(height: 16),
            const WaterAlertCard(),
          ];
          const pad = EdgeInsets.symmetric(
            horizontal: AppSpace.s16,
            vertical: AppSpace.s12,
          );
          if (!fill) {
            return ListView(
              physics: const BouncingScrollPhysics(),
              padding: pad,
              children: [...top, ...rest],
            );
          }
          return Padding(
            padding: pad.copyWith(bottom: 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...top,
                Expanded(
                  child: ScrollEdgeFade(
                    child: ListView(
                      key: const ValueKey('water_rest_scroll'),
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: AppSpace.s24),
                      children: rest,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Custom painter for Apple Health-style circular progress ring
class _AppleQuickIntakeButton extends StatefulWidget {
  final int amount;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _AppleQuickIntakeButton({
    required this.amount,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_AppleQuickIntakeButton> createState() =>
      _AppleQuickIntakeButtonState();
}

class _AppleQuickIntakeButtonState extends State<_AppleQuickIntakeButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: Container(
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.white.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: g.line.withValues(alpha: 0.5),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: g.claySoft,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(widget.icon, size: 15, color: g.clay),
                ),
              ),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '+${widget.amount}',
                  style: AscentTextStyles.bodyMedium.copyWith(
                    color: context.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  style: AscentTextStyles.captionMedium.copyWith(
                    color: context.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple Health 7-day Weekly Trend Bars
/// This week as three plain numbers (no chart): total, a typical day, and
/// how many days reached the goal.
