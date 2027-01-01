import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/planning/day_scheduler_provider.dart';
import '../../../core/providers/database_provider.dart'
    show ActivityKind, databaseProvider;
import '../../../core/reminders/reminder_repeat.dart';
import '../../../core/services/activity_entry_service.dart';
import '../../../core/services/haptics.dart';
import '../../../core/services/quick_capture_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_backdrop.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_card.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_pinned_footer.dart';
import '../../../shared/widgets/ascent_switch_row.dart';
import '../../../shared/widgets/undo_snackbar.dart';
import '../../../shared/widgets/voice_mic_button.dart';

/// Calm, pure-white, structured creator/editor for activities and tasks.
///
/// - Zero upfront chip walls: every option is a crisp single-line selector row
///   (`Label · Value ▾`) opening focused pickers.
/// - Built-in Speech-to-Text (`VoiceMicButton`) on both title and notes.
/// - Live "Understood" preview card while typing/speaking naturally so you see
///   exactly what Ascent captured before saving.
/// - Full upfront Save / Edit / Delete (with Undo).
class AddActivityScreen extends ConsumerStatefulWidget {
  const AddActivityScreen({
    super.key,
    this.existingTask,
    this.initialDate,
    this.initialTitle,
    this.initialKind,
    this.initialDurationMinutes,
    this.parentTaskId,
    this.prefilledApplicationId,
  });

  final Task? existingTask;
  final DateTime? initialDate;
  final String? initialTitle;
  final ActivityKind? initialKind;
  final int? initialDurationMinutes;
  final int? parentTaskId;
  final int? prefilledApplicationId;

  @override
  ConsumerState<AddActivityScreen> createState() => _AddActivityScreenState();
}

class _AddActivityScreenState extends ConsumerState<AddActivityScreen> {
  late final TextEditingController _titleController;
  late final FocusNode _titleFocus;
  late final TextEditingController _notesController;

  late DateTime _selectedDate;
  TimeOfDay? _selectedTime;
  ActivityKind _kind = ActivityKind.todo;
  int _targetMinutes = 30;
  int? _reminderLeadMinutes; // null = none, 0 = at time, 10/30/60 = before
  int? _existingReminderId;
  RepeatKind? _repeatKind; // null = once
  bool _isImportant = false;
  bool _isSaving = false;
  bool _userTouchedFields = false;
  String? _errorMessage;
  CaptureDraft? _understood;

  @override
  void initState() {
    super.initState();
    final task = widget.existingTask;
    _titleController = TextEditingController(
      text: task?.title ?? widget.initialTitle ?? '',
    );
    _titleFocus = FocusNode();
    _notesController = TextEditingController(text: task?.notes ?? '');

    final baseDate = task?.plannedDate ?? widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(baseDate.year, baseDate.month, baseDate.day);
    if (task?.plannedDate != null &&
        (task!.plannedDate!.hour != 0 || task.plannedDate!.minute != 0)) {
      _selectedTime = TimeOfDay(
        hour: task.plannedDate!.hour,
        minute: task.plannedDate!.minute,
      );
    }

    if (task != null) {
      if (task.estimatedMinutes != null && task.estimatedMinutes! > 0) {
        _kind = ActivityKind.duration;
        _targetMinutes = task.estimatedMinutes!;
      } else {
        _kind = ActivityKind.todo;
      }
      _isImportant = task.priority.toLowerCase() == 'high';
      _loadExistingReminder(task);
    } else {
      _kind =
          widget.initialKind ??
          (widget.initialDurationMinutes != null
              ? ActivityKind.duration
              : ActivityKind.todo);
      if (widget.initialDurationMinutes != null) {
        _targetMinutes = widget.initialDurationMinutes!;
      }
    }
    _reparse();
  }

  Future<void> _loadExistingReminder(Task task) async {
    try {
      final db = ref.read(databaseProvider);
      final list = await (db.select(
        db.reminderTable,
      )..where((r) => r.linkedTaskId.equals(task.id))).get();
      final rem = list.where((r) => r.isActive).firstOrNull ?? list.firstOrNull;
      if (rem == null || !mounted) return;
      final base = task.plannedDate;
      int? lead;
      if (base != null && (base.hour != 0 || base.minute != 0)) {
        final diff = base.difference(rem.scheduledAt).inMinutes;
        lead = diff < 0 ? 0 : diff;
      } else {
        lead = 0;
      }
      final parsedRepeat = parseRepeat(rem.repeatRule);
      setState(() {
        _existingReminderId = rem.id;
        _reminderLeadMinutes = rem.isActive ? lead : null;
        _repeatKind = parsedRepeat?.kind;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _titleController.dispose();
    _titleFocus.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _reparse() {
    if (widget.existingTask != null) {
      _understood = null;
      return;
    }
    final raw = _titleController.text.trim();
    if (raw.length < 3) {
      setState(() => _understood = null);
      return;
    }
    try {
      final drafts = parseQuickCapture(
        raw,
        DateTime.now(),
        allowed: const {
          CaptureKind.todo,
          CaptureKind.timer,
          CaptureKind.reminder,
        },
      );
      final d = drafts.firstOrNull;
      final hasDetails =
          d != null &&
          (d.at != null ||
              d.day != null ||
              (d.kind == CaptureKind.timer && d.minutes > 0) ||
              d.kind == CaptureKind.reminder);
      setState(() => _understood = hasDetails ? d : null);
    } catch (_) {
      setState(() => _understood = null);
    }
  }

  void _applyUnderstood(CaptureDraft d) {
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      if (d.title.trim().isNotEmpty) {
        _titleController.value = TextEditingValue(
          text: d.title.trim(),
          selection: TextSelection.collapsed(offset: d.title.trim().length),
        );
      }
      if (d.at != null) {
        _selectedDate = DateTime(d.at!.year, d.at!.month, d.at!.day);
        _selectedTime = TimeOfDay(hour: d.at!.hour, minute: d.at!.minute);
      } else if (d.day != null) {
        _selectedDate = DateTime(d.day!.year, d.day!.month, d.day!.day);
      }
      if (d.minutes > 0 && d.kind == CaptureKind.timer) {
        _kind = ActivityKind.duration;
        _targetMinutes = d.minutes;
      }
      if (d.kind == CaptureKind.reminder) {
        _reminderLeadMinutes ??= 0;
      }
      _understood = null;
    });
  }

  DateTime _combinedDateTime() => DateTime(
    _selectedDate.year,
    _selectedDate.month,
    _selectedDate.day,
    _selectedTime?.hour ?? 0,
    _selectedTime?.minute ?? 0,
  );

  String _dateLabel() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = _selectedDate.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
    return DateFormat('EEE, d MMM').format(_selectedDate);
  }

  String _timeLabel() {
    if (_selectedTime == null) return 'Any time';
    final dt = _combinedDateTime();
    return DateFormat('h:mm a').format(dt);
  }

  String _durationLabel(int minutes) {
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String _reminderLabel() => switch (_reminderLeadMinutes) {
    null => 'None',
    0 => 'At start time',
    10 => '10 min before',
    30 => '30 min before',
    60 => '1 hour before',
    final m => '$m min before',
  };

  String _repeatLabel() => switch (_repeatKind) {
    null => 'Once',
    RepeatKind.daily => 'Every day',
    RepeatKind.weekdays => 'Weekdays',
    RepeatKind.weekly => 'Weekly',
    RepeatKind.monthly => 'Monthly',
    RepeatKind.everyDays => 'Every 2 days',
  };

  Future<void> _pickRepeat() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Repeat',
      actions: [
        AscentAction(
          'once',
          'Once (does not repeat)',
          _repeatKind == null ? AppIcons.check : AppIcons.close,
        ),
        AscentAction(
          'daily',
          'Every day',
          _repeatKind == RepeatKind.daily ? AppIcons.check : AppIcons.repeat,
        ),
        AscentAction(
          'weekdays',
          'Weekdays (Mon–Fri)',
          _repeatKind == RepeatKind.weekdays ? AppIcons.check : AppIcons.repeat,
        ),
        AscentAction(
          'weekly',
          'Every week',
          _repeatKind == RepeatKind.weekly ? AppIcons.check : AppIcons.repeat,
        ),
        AscentAction(
          'monthly',
          'Every month',
          _repeatKind == RepeatKind.monthly ? AppIcons.check : AppIcons.repeat,
        ),
      ],
    );
    if (pick == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _repeatKind = switch (pick) {
        'daily' => RepeatKind.daily,
        'weekdays' => RepeatKind.weekdays,
        'weekly' => RepeatKind.weekly,
        'monthly' => RepeatKind.monthly,
        _ => null,
      };
      // Repeating items keep an active reminder so future occurrences fire.
      if (_repeatKind != null) _reminderLeadMinutes ??= 0;
    });
  }

  Future<void> _pickType() async {
    final pick = await showAscentActionMenu<ActivityKind>(
      context: context,
      title: 'Activity type',
      actions: [
        AscentAction(
          ActivityKind.todo,
          'To-do · simple check-off',
          _kind == ActivityKind.todo
              ? AppIcons.check
              : AppIcons.checkCircleOutline,
        ),
        AscentAction(
          ActivityKind.duration,
          'Timed activity · with focus timer',
          _kind == ActivityKind.duration ? AppIcons.check : AppIcons.timer,
        ),
      ],
    );
    if (pick == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _kind = pick;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickTime() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Start time',
      actions: const [
        AscentAction('pick', 'Choose exact time', AppIcons.schedule),
        AscentAction('clear', 'Any time (no clock)', AppIcons.close),
      ],
    );
    if (pick == null || !mounted) return;
    if (pick == 'clear') {
      AscentHaptics.selectionClick();
      setState(() {
        _userTouchedFields = true;
        _selectedTime = null;
      });
      return;
    }
    final picked = await showAscentTimePicker(
      context: context,
      initialTime: _selectedTime ?? TimeOfDay.now(),
      helpText: 'Start time',
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _selectedTime = picked;
    });
  }

  Future<void> _pickDuration() async {
    final pick = await showAscentActionMenu<int>(
      context: context,
      title: 'Timer length',
      actions: [
        for (final m in const [10, 15, 25, 30, 45, 60, 90, 120])
          AscentAction(
            m,
            _durationLabel(m),
            _targetMinutes == m ? AppIcons.check : AppIcons.timer,
          ),
      ],
    );
    if (pick == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _kind = ActivityKind.duration;
      _targetMinutes = pick;
    });
  }

  Future<void> _pickReminder() async {
    final pick = await showAscentActionMenu<int>(
      context: context,
      title: 'Reminder',
      actions: [
        AscentAction(
          -1,
          'No reminder',
          _reminderLeadMinutes == null ? AppIcons.check : AppIcons.close,
        ),
        AscentAction(
          0,
          'At start time',
          _reminderLeadMinutes == 0
              ? AppIcons.check
              : AppIcons.notificationsNone,
        ),
        AscentAction(
          10,
          '10 min before',
          _reminderLeadMinutes == 10
              ? AppIcons.check
              : AppIcons.notificationsNone,
        ),
        AscentAction(
          30,
          '30 min before',
          _reminderLeadMinutes == 30
              ? AppIcons.check
              : AppIcons.notificationsNone,
        ),
        AscentAction(
          60,
          '1 hour before',
          _reminderLeadMinutes == 60
              ? AppIcons.check
              : AppIcons.notificationsNone,
        ),
      ],
    );
    if (pick == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _userTouchedFields = true;
      _reminderLeadMinutes = pick < 0 ? null : pick;
    });
  }

  Future<void> _handleSave() async {
    // If user typed a natural phrase and didn't override options manually,
    // gracefully apply what Ascent understood on save.
    final pending = _understood;
    if (!_userTouchedFields && pending != null) {
      _applyUnderstood(pending);
    }

    final title = _titleController.text.trim();
    if (title.isEmpty) {
      AscentHaptics.lightImpact();
      setState(() => _errorMessage = 'Please enter a title or tap the mic');
      _titleFocus.requestFocus();
      return;
    }

    AscentHaptics.mediumImpact();
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final db = ref.read(databaseProvider);
      final minutes = _kind == ActivityKind.duration ? _targetMinutes : null;
      final when = _combinedDateTime();

      final savedId = await ActivityEntryService(db).save(
        title: title,
        date: when,
        estimatedMinutes: minutes,
        notes: _notesController.text.trim(),
        priority: _isImportant ? 'high' : 'normal',
        taskId: widget.existingTask?.id,
        parentTaskId: widget.parentTaskId,
        applicationId: widget.prefilledApplicationId,
      );

      // Keep the linked reminder in full sync (create, update, or remove).
      final wantsReminder = _reminderLeadMinutes != null || _repeatKind != null;
      if (!wantsReminder && _existingReminderId != null) {
        await (db.delete(
          db.reminderTable,
        )..where((r) => r.id.equals(_existingReminderId!))).go();
      } else if (wantsReminder) {
        final baseTime = _selectedTime != null
            ? when
            : DateTime(when.year, when.month, when.day, 9, 0);
        final fireAt = baseTime.subtract(
          Duration(minutes: _reminderLeadMinutes ?? 0),
        );
        final rule = _repeatKind == null
            ? null
            : ruleFor(_repeatKind!, baseTime);
        if (_existingReminderId != null) {
          await (db.update(
            db.reminderTable,
          )..where((r) => r.id.equals(_existingReminderId!))).write(
            ReminderTableCompanion(
              title: Value(title),
              scheduledAt: Value(fireAt),
              repeatRule: Value(rule),
              isActive: const Value(true),
              alertSyncPending: const Value(true),
            ),
          );
        } else if (fireAt.isAfter(DateTime.now()) || rule != null) {
          await db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: title,
              scheduledAt: fireAt,
              linkedTaskId: Value(savedId.taskId),
              repeatRule: Value(rule),
              isActive: const Value(true),
              alertSyncPending: const Value(true),
            ),
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _handleDelete() async {
    final task = widget.existingTask;
    if (task == null) return;
    AscentHaptics.mediumImpact();
    final dao = ref.read(databaseProvider).taskDao;
    await dao.deleteTask(task.id);
    if (!mounted) return;
    showUndoSnackbar(
      context,
      message: 'Deleted “${task.title}”',
      onUndo: () => dao.restoreDeletedTask(task.id),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isEditing = widget.existingTask != null;
    final d = _understood;
    final analysis = ref.watch(dayScheduleProvider(_selectedDate)).value;
    final start = _selectedTime == null ? null : _combinedDateTime();
    final mins = _kind == ActivityKind.duration ? _targetMinutes : 30;
    final conflict = (start != null && analysis != null)
        ? analysis
              .conflictsWith(
                start,
                start.add(Duration(minutes: mins)),
                excludeTaskId: widget.existingTask?.id,
              )
              .firstOrNull
        : null;
    final suggestedSlot = (conflict != null && analysis != null)
        ? analysis.nextFreeSlot(
            mins,
            after: conflict.end,
            excludeTaskId: widget.existingTask?.id,
          )
        : null;

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              // Calm pure-white header
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(AppIcons.close, color: t.label),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        isEditing ? 'Edit plan item' : 'Plan something',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    if (isEditing)
                      IconButton(
                        key: const ValueKey('add_activity_delete'),
                        tooltip: 'Delete',
                        icon: Icon(AppIcons.deleteOutline, color: t.danger),
                        onPressed: _handleDelete,
                      )
                    else
                      const SizedBox(width: 48),
                  ],
                ),
              ),

              // Body
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    AppTextField(
                      key: const ValueKey('add_activity_title'),
                      controller: _titleController,
                      focusNode: _titleFocus,
                      autofocus: !isEditing,
                      hintText: 'e.g. Call mom at 6 pm or Study 45m',
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => _reparse(),
                      onSubmitted: (_) => _handleSave(),
                      prefixIcon: Icon(
                        _kind == ActivityKind.duration
                            ? AppIcons.timer
                            : AppIcons.checkCircleOutline,
                        color: t.action,
                        size: 21,
                      ),
                      suffixIcon: VoiceMicButton(
                        key: const ValueKey('add_activity_title_mic'),
                        controller: _titleController,
                        tooltip: 'Speak your plan',
                        onChanged: (_) => _reparse(),
                      ),
                    ),

                    if (_errorMessage != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _errorMessage!,
                        style: AscentTextStyles.meta.copyWith(color: t.danger),
                      ),
                    ],

                    // Live "What Ascent understood" preview card
                    if (d != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('add_activity_understood'),
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: t.actionTint,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: t.action.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              AppIcons.autoAwesome,
                              size: 16,
                              color: t.action,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _understoodLine(d),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            AscentButton.tonal(
                              compact: true,
                              label: 'Apply',
                              onPressed: () => _applyUnderstood(d),
                            ),
                          ],
                        ),
                      ),
                    ],

                    if (conflict != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('add_activity_conflict'),
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: t.warning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: t.warning.withValues(alpha: 0.38),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  AppIcons.warningAmber,
                                  size: 16,
                                  color: t.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Overlaps ${conflict.title}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: t.label,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (suggestedSlot != null) ...[
                              const SizedBox(height: 8),
                              AscentButton.tonal(
                                compact: true,
                                label:
                                    'Use ${DateFormat('h:mm a').format(suggestedSlot).toLowerCase()}',
                                onPressed: () {
                                  AscentHaptics.selectionClick();
                                  setState(() {
                                    _userTouchedFields = true;
                                    _selectedTime = TimeOfDay(
                                      hour: suggestedSlot.hour,
                                      minute: suggestedSlot.minute,
                                    );
                                  });
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),

                    // Structured single-line options (zero upfront chip walls!)
                    AscentCard.solid(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _OptionRow(
                            key: const ValueKey('add_activity_type_row'),
                            icon: _kind == ActivityKind.duration
                                ? AppIcons.timer
                                : AppIcons.checkCircleOutline,
                            label: 'Type',
                            value: _kind == ActivityKind.duration
                                ? 'Timed activity'
                                : 'To-do',
                            onTap: _pickType,
                          ),
                          Divider(height: 1, indent: 48, color: t.separator),
                          _OptionRow(
                            key: const ValueKey('add_activity_date_row'),
                            icon: AppIcons.calendarToday,
                            label: 'Date',
                            value: _dateLabel(),
                            onTap: _pickDate,
                          ),
                          Divider(height: 1, indent: 48, color: t.separator),
                          _OptionRow(
                            key: const ValueKey('add_activity_time_row'),
                            icon: AppIcons.schedule,
                            label: 'Time',
                            value: _timeLabel(),
                            onTap: _pickTime,
                          ),
                          if (_kind == ActivityKind.duration) ...[
                            Divider(height: 1, indent: 48, color: t.separator),
                            _OptionRow(
                              key: const ValueKey('add_activity_duration_row'),
                              icon: AppIcons.timer,
                              label: 'Timer length',
                              value: _durationLabel(_targetMinutes),
                              onTap: _pickDuration,
                            ),
                          ],
                          Divider(height: 1, indent: 48, color: t.separator),
                          _OptionRow(
                            key: const ValueKey('add_activity_reminder_row'),
                            icon: AppIcons.notificationsNone,
                            label: 'Reminder',
                            value: _reminderLabel(),
                            onTap: _pickReminder,
                          ),
                          Divider(height: 1, indent: 48, color: t.separator),
                          _OptionRow(
                            key: const ValueKey('add_activity_repeat_row'),
                            icon: AppIcons.repeat,
                            label: 'Repeat',
                            value: _repeatLabel(),
                            onTap: _pickRepeat,
                          ),
                          Divider(height: 1, indent: 48, color: t.separator),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: AscentSwitchRow(
                              title: 'Mark important',
                              value: _isImportant,
                              onChanged: (v) {
                                AscentHaptics.selectionClick();
                                setState(() => _isImportant = v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Notes with Voice Input
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'NOTES',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ),
                        VoiceMicButton(
                          key: const ValueKey('add_activity_notes_mic'),
                          controller: _notesController,
                          tooltip: 'Dictate notes',
                          size: 36,
                          iconSize: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    AppTextField(
                      key: const ValueKey('add_activity_notes'),
                      controller: _notesController,
                      hintText: 'Links, steps, or anything to remember…',
                      maxLines: 5,
                      minLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                    ),

                    if (isEditing) ...[
                      const SizedBox(height: 20),
                      AscentButton.destructive(
                        label: 'Delete item',
                        icon: AppIcons.deleteOutline,
                        expanded: true,
                        onPressed: _handleDelete,
                      ),
                    ],
                  ],
                ),
              ),

              AscentPinnedFooter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s4),
                  child: AscentButton.primary(
                    key: const ValueKey('add_activity_save'),
                    label: isEditing ? 'Save changes' : 'Add to plan',
                    expanded: true,
                    loading: _isSaving,
                    onPressed: _isSaving ? null : _handleSave,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _understoodLine(CaptureDraft d) {
    final parts = <String>[
      if (d.at != null) DateFormat('EEE d MMM, h:mm a').format(d.at!),
      if (d.at == null && d.day != null) DateFormat('EEE d MMM').format(d.day!),
      if (d.minutes > 0 && d.kind == CaptureKind.timer)
        '${_durationLabel(d.minutes)} timer',
      if (d.kind == CaptureKind.reminder) 'Reminder',
    ];
    return parts.isEmpty ? 'Ready to add' : 'Understood: ${parts.join(' · ')}';
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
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
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 19, color: t.labelSecondary),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.row.copyWith(color: t.label),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.action,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(AppIcons.chevronRight, size: 17, color: t.labelTertiary),
            ],
          ),
        ),
      ),
    );
  }
}
