import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../core/services/plan_collection_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../planning_providers.dart';

/// Opens the structured whole-plan schedule customization sheet for an active
/// repeating [PlanCollectionView] (time shift or exact time, recurrence, alert
/// mode, and duration) with zero upfront chip walls.
Future<bool?> showPlanScheduleSheet(
  BuildContext context,
  PlanCollectionView plan,
) => showAscentSheet<bool>(
  context: context,
  builder: (_) => _PlanScheduleSheet(plan: plan),
);

class _PlanScheduleSheet extends ConsumerStatefulWidget {
  const _PlanScheduleSheet({required this.plan});
  final PlanCollectionView plan;

  @override
  ConsumerState<_PlanScheduleSheet> createState() => _PlanScheduleSheetState();
}

class _PlanScheduleSheetState extends ConsumerState<_PlanScheduleSheet> {
  int? _shiftMinutes;
  TimeOfDay? _exactTime;
  String? _recurrence;
  String? _alert;
  int? _minutes;
  bool _saving = false;
  String? _error;

  bool get _hasChanges =>
      _shiftMinutes != null ||
      _exactTime != null ||
      _recurrence != null ||
      _alert != null ||
      _minutes != null;

  String get _timeLabel {
    if (_exactTime != null) return _exactTime!.format(context);
    if (_shiftMinutes != null) {
      return _shiftMinutes! > 0
          ? '+$_shiftMinutes min later'
          : '$_shiftMinutes min earlier';
    }
    return 'Keep as is';
  }

  String get _recurrenceLabel => switch (_recurrence) {
    'once' => 'Once',
    'daily' => 'Daily',
    'weekdays' => 'Weekdays',
    _ => 'Keep as is',
  };

  String get _alertLabel => switch (_alert) {
    'reminder' => 'Reminder',
    'alarm' => 'Alarm',
    'none' => 'Off',
    _ => 'Keep as is',
  };

  String get _durationLabel =>
      _minutes == null ? 'Keep as is' : '$_minutes min';

  Future<void> _pickTimeMode() async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Time adjustment',
      actions: const [
        AscentAction('keep', 'Keep current times', AppIcons.schedule),
        AscentAction('shift_m30', '30 min earlier', AppIcons.chevronLeft),
        AscentAction('shift_m15', '15 min earlier', AppIcons.chevronLeft),
        AscentAction('shift_p15', '15 min later', AppIcons.chevronRight),
        AscentAction('shift_p30', '30 min later', AppIcons.chevronRight),
        AscentAction('exact', 'Set exact time…', AppIcons.edit),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == 'exact') {
      final picked = await showAscentTimePicker(
        context: context,
        initialTime: _exactTime ?? const TimeOfDay(hour: 9, minute: 0),
        helpText: 'Set time for open items',
      );
      if (picked != null && mounted) {
        setState(() {
          _exactTime = picked;
          _shiftMinutes = null;
        });
      }
      return;
    }
    setState(() {
      _exactTime = null;
      _shiftMinutes = switch (choice) {
        'shift_m30' => -30,
        'shift_m15' => -15,
        'shift_p15' => 15,
        'shift_p30' => 30,
        _ => null,
      };
    });
  }

  Future<void> _pickRecurrence() async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Repeat',
      actions: const [
        AscentAction('keep', 'Keep as is', AppIcons.removeCircleOutline),
        AscentAction('once', 'Once', AppIcons.eventNote),
        AscentAction('daily', 'Every day', AppIcons.repeat),
        AscentAction('weekdays', 'Weekdays (Mon–Fri)', AppIcons.calendarMonth),
      ],
    );
    if (choice == null || !mounted) return;
    setState(() => _recurrence = choice == 'keep' ? null : choice);
  }

  Future<void> _pickAlert() async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Alerts',
      actions: const [
        AscentAction('keep', 'Keep as is', AppIcons.removeCircleOutline),
        AscentAction(
          'reminder',
          'Reminder at start',
          AppIcons.notificationsNone,
        ),
        AscentAction('alarm', 'Alarm', AppIcons.alarm),
        AscentAction('none', 'Off (quiet)', AppIcons.notificationsOff),
      ],
    );
    if (choice == null || !mounted) return;
    setState(() => _alert = choice == 'keep' ? null : choice);
  }

  Future<void> _pickDuration() async {
    final choice = await showAscentActionMenu<int>(
      context: context,
      title: 'Session length',
      actions: const [
        AscentAction(0, 'Keep as is', AppIcons.removeCircleOutline),
        AscentAction(15, '15 min', AppIcons.timer),
        AscentAction(30, '30 min', AppIcons.timer),
        AscentAction(45, '45 min', AppIcons.timer),
        AscentAction(60, '60 min', AppIcons.timer),
        AscentAction(90, '90 min', AppIcons.timer),
      ],
    );
    if (choice == null || !mounted) return;
    setState(() => _minutes = choice == 0 ? null : choice);
  }

  Future<void> _apply() async {
    if (_saving || !_hasChanges) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      AscentHaptics.lightImpact();
      final service = ref.read(planCollectionServiceProvider);
      final count = await service.adjustSchedule(
        widget.plan.id,
        shiftMinutes: _shiftMinutes,
        setHour: _exactTime?.hour,
        setMinute: _exactTime?.minute,
        recurrence: _recurrence,
        alert: _alert,
        minutes: _minutes,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AscentSnackBar.show(
        context,
        message: count == 0
            ? 'Nothing to update'
            : 'Updated $count ${count == 1 ? 'item' : 'items'} in “${widget.plan.title}”',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Bad state: ', '');
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Adjust schedule',
            style: AscentTextStyles.cardTitle.copyWith(color: t.label),
          ),
          const SizedBox(height: 4),
          Text(
            'Applies to open items in “${widget.plan.title}”. Completed history stays untouched.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 16),
          GroupedList(
            rows: [
              GroupedRow(
                key: const ValueKey('plan_schedule_time'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.schedule,
                  color: t.action,
                ),
                title: 'Time',
                trailing: Text(
                  _timeLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: _exactTime != null || _shiftMinutes != null
                        ? t.action
                        : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _pickTimeMode,
              ),
              GroupedRow(
                key: const ValueKey('plan_schedule_repeat'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.repeat,
                  color: t.action,
                ),
                title: 'Repeat',
                trailing: Text(
                  _recurrenceLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: _recurrence != null ? t.action : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _pickRecurrence,
              ),
              GroupedRow(
                key: const ValueKey('plan_schedule_alert'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.notificationsNone,
                  color: t.warning,
                ),
                title: 'Alerts',
                trailing: Text(
                  _alertLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: _alert != null ? t.action : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _pickAlert,
              ),
              GroupedRow(
                key: const ValueKey('plan_schedule_duration'),
                leading: GroupedRow.tile(
                  context,
                  AppIcons.timer,
                  color: t.labelSecondary,
                ),
                title: 'Duration',
                trailing: Text(
                  _durationLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: _minutes != null ? t.action : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: _pickDuration,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          const SizedBox(height: 18),
          AscentButton.primary(
            key: const ValueKey('plan_schedule_apply'),
            label: 'Apply changes',
            expanded: true,
            loading: _saving,
            onPressed: _hasChanges ? _apply : null,
          ),
        ],
      ),
    );
  }
}
