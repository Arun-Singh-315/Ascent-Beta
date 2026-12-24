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

  Future<void> _submitDrink([int? presetMl]) async {
    final ml = presetMl ?? _typedMl ?? _defaultDrinkMl;
    AscentHaptics.mediumImpact();
    if (presetMl == null) {
      _amountFocus.unfocus();
      _amountController.clear();
    }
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
      body: Builder(
        builder: (context) {
          final history =
              ref.watch(past7DaysHydrationStreamProvider).value ?? const [];
          final targetText =
              '${(targetMl / 1000).toStringAsFixed(targetMl % 1000 == 0 ? 0 : 1)} L';
          final drankText = drank <= 0
              ? '0 L'
              : '${(drank / 1000).toStringAsFixed(drank % 1000 == 0 ? 0 : 1)} L';

          final heroRing = SizedBox.square(
            dimension: 112,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: share),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 500),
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
                  padding: const EdgeInsets.all(14),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          drankText,
                          key: const ValueKey('water_total_label'),
                          style: AscentTextStyles.tabular(
                            AscentTextStyles.heroNumber,
                          ).copyWith(color: t.label, fontSize: 28),
                        ),
                        Text(
                          '${(share * 100).round()}%',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );

          final heroMeta = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status,
                style: AscentTextStyles.label.copyWith(color: statusColor),
              ),
              const SizedBox(height: 3),
              Text(
                lastLine,
                style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
              ),
              const SizedBox(height: AppSpace.s10),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _showSetGoalDialog(targetMl),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.separator),
                  ),
                  child: Text(
                    'Target $targetText · Edit',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _openReminders,
                child: Text(
                  _reminderSummary(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ),
            ],
          );

          // Compact balanced hero card — stacks gracefully on ultra-narrow screens.
          final heroCard = Container(
            padding: const EdgeInsets.all(AppSpace.s16),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: t.separator),
            ),
            child: LayoutBuilder(
              builder: (_, box) => box.maxWidth < 260
                  ? Column(
                      children: [
                        heroRing,
                        const SizedBox(height: AppSpace.s12),
                        heroMeta,
                      ],
                    )
                  : Row(
                      children: [
                        heroRing,
                        const SizedBox(width: AppSpace.s16),
                        Expanded(child: heroMeta),
                      ],
                    ),
            ),
          );

          // Seamless single-shape input bar (filled: false — NO inner box!).
          final logBar = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const ValueKey('water_log_bar'),
                padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(18),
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
                          filled: false,
                          fillColor: Colors.transparent,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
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
                      onPressed: () => _submitDrink(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.s8),
              Wrap(
                spacing: AppSpace.s8,
                runSpacing: AppSpace.s8,
                children: [
                  for (final ml in const [150, 250, 500])
                    AscentButton.secondary(
                      key: ValueKey('hydration_quick_$ml'),
                      label: '+$ml ml',
                      compact: true,
                      onPressed: () => _submitDrink(ml),
                    ),
                  if (logs.isNotEmpty)
                    AscentButton.ghost(
                      key: const ValueKey('hydration_undo'),
                      label: 'Undo',
                      compact: true,
                      onPressed: _undoLast,
                    ),
                ],
              ),
            ],
          );

          // Inline Today's drinks (up to 3 latest, zero forced popup).
          final previewLogs = logs.take(3).toList();
          final todayCard = Container(
            key: const ValueKey('water_today_card'),
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.separator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Today · ${logs.length} ${logs.length == 1 ? 'drink' : 'drinks'}',
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                    ),
                    if (logs.length > 3)
                      AscentButton.ghost(
                        key: const ValueKey('water_today_view_more'),
                        label: 'View all',
                        compact: true,
                        onPressed: () => _openTodayLogs(logs),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (previewLogs.isEmpty)
                  Text(
                    'Every drink you log today shows up here with quick undo.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  )
                else
                  for (var i = 0; i < previewLogs.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: t.separator),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '+${previewLogs[i].amountMl} ml',
                              style: AscentTextStyles.row.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Text(
                            DateFormat(
                              'h:mm a',
                            ).format(previewLogs[i].timestamp).toLowerCase(),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete log',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              AppIcons.deleteOutline,
                              size: 18,
                              color: t.labelTertiary,
                            ),
                            onPressed: () =>
                                deleteDrink(context, ref, previewLogs[i]),
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          );

          // Inline This week trends (zero forced popup).
          final weekCard = Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.separator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'This week',
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                    ),
                    AscentButton.ghost(
                      key: const ValueKey('water_week_row'),
                      label: 'History ›',
                      compact: true,
                      onPressed: _openHistory,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (logs.isNotEmpty) ...[
                  WaterDayChart(
                    drinks: [for (final l in logs) (l.timestamp, l.amountMl)],
                    goalMl: targetMl,
                    now: now,
                  ),
                  if (history.isNotEmpty) const SizedBox(height: AppSpace.s16),
                ],
                if (history.isNotEmpty)
                  WaterWeek(history: history, goalMl: targetMl)
                else if (logs.isEmpty)
                  Text(
                    'Log your first drink to see today’s pace line and weekly progress here.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
              ],
            ),
          );

          // Always mounted SingleChildScrollView — keyboard shrinking viewport
          // NEVER unmounts the TextField or interrupts typing!
          return SingleChildScrollView(
            key: const ValueKey('hydration_scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s12,
              AppSpace.s16,
              MediaQuery.viewInsetsOf(context).bottom + AppSpace.s24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heroCard,
                const SizedBox(height: AppSpace.s12),
                logBar,
                const SizedBox(height: AppSpace.s16),
                todayCard,
                const SizedBox(height: AppSpace.s12),
                weekCard,
              ],
            ),
          );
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
