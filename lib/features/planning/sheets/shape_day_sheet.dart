import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import '../../../../shared/widgets/ascent_action_menu.dart';
import '../../../../shared/widgets/ascent_button.dart';
import '../../../../shared/widgets/ascent_dialog.dart';
import '../../../../shared/widgets/ascent_segmented_control.dart';
import '../../../../shared/widgets/ascent_sheet.dart';
import '../../../../shared/widgets/ascent_switch_row.dart';
import '../widgets/charts/energy_curve_ribbon.dart';

/// Opens the properly padded **Shape your day** customization panel (`⚙`).
Future<void> showShapeDaySheet(BuildContext context) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (_) => const ShapeDaySheet(),
  );
}

/// Interactive single-viewport customization panel answering the 6 real-life
/// questions that drive every graph, warning, and slot recommendation.
class ShapeDaySheet extends ConsumerStatefulWidget {
  const ShapeDaySheet({super.key});

  @override
  ConsumerState<ShapeDaySheet> createState() => _ShapeDaySheetState();
}

class _ShapeDaySheetState extends ConsumerState<ShapeDaySheet> {
  late final PlannerPrefs _initial = ref.read(plannerPrefsProvider);
  late PlannerPrefs _draft = _initial;

  bool get _isDirty => _draft.encode() != _initial.encode();

  Future<void> _confirmClose() async {
    if (!_isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await AscentDialog.confirm(
      context: context,
      title: 'Discard rhythm changes?',
      content: 'Your unsaved schedule preferences will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDayStyle() async {
    final picked = await showAscentActionMenu<DayStyle>(
      context: context,
      title: 'Day style',
      actions: [
        for (final s in DayStyle.values)
          AscentAction(
            s,
            '${s.label} · ${s.subtitle}',
            _draft.dayStyle == s ? AppIcons.check : AppIcons.calendarToday,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() => _draft = _draft.copyWith(dayStyle: picked));
  }

  Future<void> _pickBuffer() async {
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Buffer between blocks',
      actions: [
        for (final m in const [0, 5, 10, 15, 20])
          AscentAction(
            m,
            m == 0 ? 'None (back-to-back)' : '$m min breathing room',
            _draft.bufferMinutes == m ? AppIcons.check : AppIcons.schedule,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() => _draft = _draft.copyWith(bufferMinutes: picked));
  }

  Future<void> _pickReminder() async {
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Default reminder nudge',
      actions: [
        AscentAction(
          -1,
          'Off',
          _draft.reminderLeadMinutes == null
              ? AppIcons.check
              : AppIcons.notificationsOff,
        ),
        for (final m in const [0, 10, 30])
          AscentAction(
            m,
            m == 0 ? 'At start time' : '$m min before',
            _draft.reminderLeadMinutes == m
                ? AppIcons.check
                : AppIcons.notificationsNone,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _draft = picked < 0
          ? _draft.copyWith(clearReminderLead: true)
          : _draft.copyWith(reminderLeadMinutes: picked);
    });
  }

  Future<void> _pickClock({required bool isWake}) async {
    final current = isWake ? _draft.wakeMinute : _draft.sleepMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null || !mounted) return;
    final min = picked.hour * 60 + picked.minute;
    setState(() {
      if (isWake) {
        final safeWake = min.clamp(4 * 60, _draft.sleepMinute - 240);
        _draft = _draft.copyWith(wakeMinute: safeWake);
      } else {
        final safeSleep = min.clamp(_draft.wakeMinute + 240, 24 * 60 - 1);
        _draft = _draft.copyWith(sleepMinute: safeSleep);
      }
    });
  }

  Future<void> _apply() async {
    AscentHaptics.lightImpact();
    await ref.read(plannerPrefsProvider.notifier).save(_draft);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reminderText = switch (_draft.reminderLeadMinutes) {
      null => 'Off',
      0 => 'At start',
      final m => '${m}m before',
    };

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (did, _) {
        if (!did) _confirmClose();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Shape your day',
                              style: AscentTextStyles.section.copyWith(
                                color: t.label,
                                fontSize: 20,
                              ),
                            ),
                            Text(
                              'Updates charts, free gaps & meal anchors live.',
                              style: AscentTextStyles.caption.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: Icon(AppIcons.close, color: t.labelSecondary),
                        onPressed: _confirmClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Live energy curve preview reacting immediately to changes!
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.recessed,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.separator),
                    ),
                    child: EnergyCurveRibbon(
                      peak: _draft.energyPeak,
                      wakeMinute: _draft.wakeMinute,
                      sleepMinute: _draft.sleepMinute,
                      height: 46,
                    ),
                  ),
                  const SizedBox(height: 14),

                  Text(
                    'ENERGY PEAK',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  AscentSegmentedControl<EnergyPeak>(
                    selected: _draft.energyPeak,
                    segments: const [
                      AscentSegment(
                        value: EnergyPeak.morning,
                        label: 'Morning',
                      ),
                      AscentSegment(value: EnergyPeak.steady, label: 'Steady'),
                      AscentSegment(
                        value: EnergyPeak.evening,
                        label: 'Evening',
                      ),
                    ],
                    onChanged: (v) {
                      AscentHaptics.selectionClick();
                      setState(() => _draft = _draft.copyWith(energyPeak: v));
                    },
                  ),
                  const SizedBox(height: 14),

                  // Clean grouped single-line selector rows (zero upfront chip walls).
                  Container(
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.separator),
                    ),
                    child: Column(
                      children: [
                        _SelectRow(
                          key: const ValueKey('shape_day_style'),
                          icon: AppIcons.calendarToday,
                          label: 'Day style',
                          value: _draft.dayStyle.label,
                          onTap: _pickDayStyle,
                        ),
                        Divider(height: 1, color: t.separator),
                        _SelectRow(
                          key: const ValueKey('shape_wake_time'),
                          icon: AppIcons.wbSunny,
                          label: 'Day starts',
                          value: formatMinuteOfDay(_draft.wakeMinute),
                          onTap: () => _pickClock(isWake: true),
                        ),
                        Divider(height: 1, color: t.separator),
                        _SelectRow(
                          key: const ValueKey('shape_sleep_time'),
                          icon: AppIcons.bedtime,
                          label: 'Day ends',
                          value: formatMinuteOfDay(_draft.sleepMinute),
                          onTap: () => _pickClock(isWake: false),
                        ),
                        Divider(height: 1, color: t.separator),
                        _SelectRow(
                          key: const ValueKey('shape_buffer'),
                          icon: AppIcons.schedule,
                          label: 'Block buffer',
                          value: _draft.bufferMinutes == 0
                              ? 'None'
                              : '${_draft.bufferMinutes} min',
                          onTap: _pickBuffer,
                        ),
                        Divider(height: 1, color: t.separator),
                        _SelectRow(
                          key: const ValueKey('shape_reminder'),
                          icon: AppIcons.notificationsNone,
                          label: 'Reminders',
                          value: reminderText,
                          onTap: _pickReminder,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  Text(
                    'MEAL ANCHORS (SYNC WITH NOURISH)',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.separator),
                    ),
                    child: Column(
                      children: [
                        for (
                          var i = 0;
                          i < MealSlotKind.values.length;
                          i++
                        ) ...[
                          if (i > 0) Divider(height: 1, color: t.separator),
                          Builder(
                            builder: (_) {
                              final kind = MealSlotKind.values[i];
                              final on = _draft.enabledMeals.contains(kind);
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 2,
                                ),
                                child: AscentSwitchRow(
                                  title: kind.label,
                                  helper: formatMinuteOfDay(
                                    _draft.mealMinuteFor(kind),
                                  ),
                                  value: on,
                                  onChanged: (val) {
                                    AscentHaptics.selectionClick();
                                    final next = {..._draft.enabledMeals};
                                    if (val) {
                                      next.add(kind);
                                    } else {
                                      next.remove(kind);
                                    }
                                    setState(
                                      () => _draft = _draft.copyWith(
                                        enabledMeals: next,
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          AscentButton.primary(
            key: const ValueKey('shape_day_apply'),
            label: 'Apply & update planner',
            expanded: true,
            onPressed: _apply,
          ),
        ],
      ),
    );
  }
}

class _SelectRow extends StatelessWidget {
  const _SelectRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: t.action),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              Text(
                value,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
