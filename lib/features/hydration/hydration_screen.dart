import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/notifications/water_alerts.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'hydration_pace.dart';
import 'water_alert_card.dart';
import 'water_charts.dart';
import 'water_history_screen.dart';

/// Hydration — calm single-view screen with zero scrolling and zero chip grid.
///
/// Upfront:
/// - Top bar: Back, Hydration, Reminders bell, Options (`⋯`: daily goal, history)
/// - Center hero ring: litres / goal · %, pace status, last drink time
/// - One smart log bar: type any amount in ml OR tap `+ 250 ml` directly
/// - Bottom 2-row card: `Today · N drinks [View more]` and `This week · Charts & history ›`
///
/// Secondary details (reminders, logs, charts, goal editing) open cleanly in
/// centered sheets or dedicated screens — nothing hides below a scroll fold.
class HydrationScreen extends ConsumerStatefulWidget {
  const HydrationScreen({super.key});

  @override
  ConsumerState<HydrationScreen> createState() => _HydrationScreenState();
}

class _HydrationScreenState extends ConsumerState<HydrationScreen> {
  static const _defaultDrinkMl = 250;

  final _amountController = TextEditingController();
  final _goalController = TextEditingController();
  final _amountFocus = FocusNode();
  int? _typedMl;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(() {
      final parsed = int.tryParse(_amountController.text.trim());
      final valid = (parsed != null && parsed > 0) ? parsed : null;
      if (valid != _typedMl && mounted) setState(() => _typedMl = valid);
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _goalController.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _submitDrink() async {
    final ml = _typedMl ?? _defaultDrinkMl;
    AscentHaptics.mediumImpact();
    _amountFocus.unfocus();
    _amountController.clear();
    final dao = ref.read(waterDaoProvider);
    final id = await dao.addWater(ml);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: '+$ml ml logged',
      actionLabel: 'Undo',
      onAction: () => dao.deleteWater(id),
    );
  }

  Future<void> _undoLast() async {
    AscentHaptics.lightImpact();
    final logs = ref.read(todayWaterLogsStreamProvider).value ?? const [];
    if (logs.isEmpty) return;
    final last = logs.first;
    await ref.read(waterDaoProvider).deleteWater(last.id);
    if (!mounted) return;
    AscentSnackBar.show(context, message: 'Removed +${last.amountMl} ml');
  }

  void _openReminders() {
    AscentHaptics.selectionClick();
    showAscentSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        key: const ValueKey('water_reminders_sheet'),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s12,
          AppSpace.s16,
          AppSpace.s20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Water reminders',
                    style: AscentTextStyles.nowTitle.copyWith(
                      color: ctx.tokens.label,
                    ),
                  ),
                ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s8),
            const WaterAlertCard(),
          ],
        ),
      ),
    );
  }

  Future<void> _openOptions(int targetMl) async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Hydration options',
      actions: const [
        AscentAction('goal', 'Set daily target', AppIcons.flag),
        AscentAction('reminders', 'Reminders', AppIcons.notificationsActive),
        AscentAction('history', 'Full history', AppIcons.history),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'goal') {
      _showSetGoalDialog(targetMl);
    } else if (choice == 'reminders') {
      _openReminders();
    } else if (choice == 'history') {
      _openHistory();
    }
  }

  void _showSetGoalDialog(int currentGoal) {
    _goalController.text = currentGoal.toString();
    showAscentFrostedDialog<void>(
      context: context,
      builder: (ctx) => AscentDialog(
        title: 'Daily water target',
        contentWidget: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Set your daily goal in milliliters (mL).',
              style: AscentTextStyles.meta.copyWith(
                color: ctx.tokens.labelSecondary,
              ),
            ),
            const SizedBox(height: AppSpace.s12),
            AppTextField(
              key: const ValueKey('water_goal_field'),
              controller: _goalController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              autofocus: true,
              hintText: 'Goal in mL (e.g. 2500)',
            ),
          ],
        ),
        actions: [
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              AscentButton.secondary(
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              AscentButton.primary(
                key: const ValueKey('water_goal_save'),
                label: 'Save',
                compact: true,
                onPressed: () async {
                  final newGoal = int.tryParse(_goalController.text.trim());
                  if (newGoal != null && newGoal > 0) {
                    AscentHaptics.mediumImpact();
                    await ref.read(waterDaoProvider).setDailyWaterGoal(newGoal);
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openTodayLogs(List<WaterLog> logs) {
    AscentHaptics.selectionClick();
    showAscentSheet<void>(
      context: context,
      builder: (ctx) => _TodayLogsSheet(initialLogs: logs),
    );
  }

  void _openWeekSheet(int targetMl) {
    AscentHaptics.selectionClick();
    showAscentSheet<void>(
      context: context,
      builder: (ctx) => _WeekInsightsSheet(
        goalMl: targetMl,
        onFullHistory: () {
          Navigator.of(ctx).pop();
          _openHistory();
        },
      ),
    );
  }

  void _openHistory() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const WaterHistoryScreen()));
  }

  String _reminderSummary() {
    try {
      final prefs = ref.watch(sharedPreferencesProvider);
      final s = WaterAlertSettings.read(prefs);
      if (!s.on) return 'Reminders off';
      final every = s.every == 90
          ? '1.5 h'
          : s.every % 60 == 0
          ? '${s.every ~/ 60} h'
          : '${s.every} min';
      return 'Reminders · Every $every';
    } catch (_) {
      return 'Reminders';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final targetMl = math.max(
      1,
      ref.watch(dailyWaterGoalStreamProvider).value ?? 2500,
    );
    final logs = ref.watch(todayWaterLogsStreamProvider).value ?? const [];
    final drank = logs.fold<int>(0, (s, l) => s + l.amountMl);
    final share = (drank / targetMl).clamp(0.0, 1.0);
    final met = drank >= targetMl;
    final now = DateTime.now();
    final status = drank == 0
        ? 'Log your first drink below'
        : waterStatus(now, drank, targetMl);
    final statusColor = drank == 0
        ? t.labelSecondary
        : met || status.startsWith('Ahead') || status == 'On track'
        ? t.success
        : status.endsWith('behind')
        ? t.warning
        : t.water;
    final last = logs.isEmpty ? null : logs.first;
    final lastLine = last == null
        ? 'No drinks yet today'
        : 'Last drink ${last.amountMl} ml · ${DateFormat('h:mm a').format(last.timestamp).toLowerCase()}';

    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: 'Hydration',
      showFeatureHelp: false,
      actions: [
        AscentButton.icon(
          key: const ValueKey('water_reminders_button'),
          icon: AppIcons.notificationsActive,
          tooltip: 'Water reminders',
          onPressed: _openReminders,
        ),
        AscentButton.icon(
          key: const ValueKey('water_options_button'),
          icon: AppIcons.moreHoriz,
          tooltip: 'Hydration options',
          onPressed: () => _openOptions(targetMl),
        ),
      ],
      body: LayoutBuilder(
        builder: (context, box) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final compact = box.maxHeight < 600 || textScale > 1.3;
          final ringSize = compact
              ? 156.0
              : (box.maxHeight * 0.34).clamp(176.0, 224.0);

          final hero = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: ringSize,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: share),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 550),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => CustomPaint(
                    painter: _HydrationRingPainter(
                      value: v,
                      track: t.recessed,
                      fill: met ? t.success : t.water,
                    ),
                    child: child,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              drank <= 0
                                  ? '0 L'
                                  : '${(drank / 1000).toStringAsFixed(drank % 1000 == 0 ? 0 : 1)} L',
                              key: const ValueKey('water_total_label'),
                              style: AscentTextStyles.tabular(
                                AscentTextStyles.heroNumber,
                              ).copyWith(color: t.label, fontSize: 40),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'of ${(targetMl / 1000).toStringAsFixed(targetMl % 1000 == 0 ? 0 : 1)} L · ${(share * 100).round()}%',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s16),
              Text(
                status,
                textAlign: TextAlign.center,
                style: AscentTextStyles.label.copyWith(color: statusColor),
              ),
              const SizedBox(height: 4),
              Text(
                lastLine,
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
            ],
          );

          final logBar = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                key: const ValueKey('water_log_bar'),
                padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: t.separator),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('hydration_amount_input'),
                        controller: _amountController,
                        focusNode: _amountFocus,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submitDrink(),
                        style: AscentTextStyles.row.copyWith(color: t.label),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Type ml (e.g. 300)',
                          hintStyle: AscentTextStyles.row.copyWith(
                            color: t.labelTertiary,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    AscentButton.primary(
                      key: const ValueKey('hydration_log_button'),
                      label: _typedMl != null
                          ? 'Log $_typedMl ml'
                          : '+ $_defaultDrinkMl ml',
                      compact: true,
                      onPressed: _submitDrink,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.s8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _openReminders,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            _reminderSummary(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (logs.isNotEmpty)
                      AscentButton.ghost(
                        key: const ValueKey('hydration_undo'),
                        label: 'Undo last',
                        compact: true,
                        onPressed: _undoLast,
                      ),
                  ],
                ),
              ),
            ],
          );

          final summaryCard = Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.separator),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  key: const ValueKey('water_today_view_more'),
                  onTap: () => _openTodayLogs(logs),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Today · ${logs.length} ${logs.length == 1 ? 'drink' : 'drinks'}',
                                style: AscentTextStyles.label.copyWith(
                                  color: t.label,
                                ),
                              ),
                              Text(
                                logs.isEmpty
                                    ? 'Logs will appear here'
                                    : 'Tap to view or delete logs',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpace.s8),
                        AscentButton.ghost(
                          label: 'View more',
                          compact: true,
                          onPressed: () => _openTodayLogs(logs),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, thickness: 1, color: t.separator),
                InkWell(
                  key: const ValueKey('water_week_row'),
                  onTap: () => _openWeekSheet(targetMl),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'This week · Charts & history',
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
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
          );

          final content = Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s20,
              AppSpace.s12,
              AppSpace.s20,
              AppSpace.s16,
            ),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      hero,
                      const SizedBox(height: AppSpace.s20),
                      logBar,
                      const SizedBox(height: AppSpace.s16),
                      summaryCard,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: Center(child: hero)),
                      logBar,
                      const SizedBox(height: AppSpace.s16),
                      summaryCard,
                    ],
                  ),
          );

          if (compact) {
            return ScrollEdgeFade(
              child: SingleChildScrollView(
                key: const ValueKey('hydration_compact_scroll'),
                child: content,
              ),
            );
          }
          return content;
        },
      ),
    );
  }
}

class _HydrationRingPainter extends CustomPainter {
  const _HydrationRingPainter({
    required this.value,
    required this.track,
    required this.fill,
  });

  final double value;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 11.0;
    final rect =
        Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (value > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * value.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = fill
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_HydrationRingPainter old) =>
      old.value != value || old.track != track || old.fill != fill;
}

class _TodayLogsSheet extends ConsumerWidget {
  const _TodayLogsSheet({required this.initialLogs});
  final List<WaterLog> initialLogs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final logs = ref.watch(todayWaterLogsStreamProvider).value ?? initialLogs;
    return Padding(
      key: const ValueKey('water_today_sheet'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s16,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.65,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Today · ${logs.length} ${logs.length == 1 ? 'drink' : 'drinks'}',
                    style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                  ),
                ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s8),
            if (logs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s24),
                child: Text(
                  'No drinks logged yet today.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
                ),
              )
            else
              Flexible(
                child: ScrollEdgeFade(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: logs.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: t.separator),
                    itemBuilder: (_, i) {
                      final log = logs[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '+${log.amountMl} mL',
                                    style: AscentTextStyles.label.copyWith(
                                      color: t.label,
                                    ),
                                  ),
                                  Text(
                                    DateFormat('h:mm a').format(log.timestamp),
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.labelSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AscentButton.icon(
                              icon: AppIcons.deleteOutline,
                              tooltip: 'Delete log',
                              onPressed: () => deleteDrink(context, ref, log),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeekInsightsSheet extends ConsumerWidget {
  const _WeekInsightsSheet({required this.goalMl, required this.onFullHistory});
  final int goalMl;
  final VoidCallback onFullHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final history =
        ref.watch(past7DaysHydrationStreamProvider).value ?? const [];
    final logs = ref.watch(todayWaterLogsStreamProvider).value ?? const [];
    return Padding(
      key: const ValueKey('water_week_sheet'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'This week',
                  style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                ),
              ),
              AscentButton.icon(
                icon: AppIcons.close,
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          if (logs.isNotEmpty) ...[
            WaterDayChart(
              drinks: [for (final l in logs) (l.timestamp, l.amountMl)],
              goalMl: goalMl,
              now: DateTime.now(),
            ),
            const SizedBox(height: AppSpace.s16),
          ],
          if (history.isNotEmpty)
            WaterWeek(history: history, goalMl: goalMl)
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s16),
              child: Text(
                'Keep logging for a few days to see weekly trends.',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
            ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.secondary(
            key: const ValueKey('water_full_history'),
            label: 'Full history',
            icon: AppIcons.history,
            expanded: true,
            onPressed: onFullHistory,
          ),
        ],
      ),
    );
  }
}
