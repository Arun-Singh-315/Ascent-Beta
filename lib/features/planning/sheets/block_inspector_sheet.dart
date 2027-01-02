import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../../../shared/widgets/ascent_button.dart';
import '../../../../shared/widgets/ascent_dialog.dart';
import '../../../../shared/widgets/ascent_sheet.dart';
import '../../../../shared/widgets/ascent_snack_bar.dart';
import '../../../../shared/widgets/voice_mic_button.dart';

/// Opens the properly padded **Block Inspector** sheet for any task block on
/// the timeline — full freedom to edit, resize duration, nudge `-15/+15/+30m`,
/// defer to tomorrow, start Focus (for timed blocks), complete, or delete (Undo).
Future<void> showBlockInspectorSheet(
  BuildContext context, {
  required int taskId,
  required String initialTitle,
  required DateTime initialStart,
  required int initialMinutes,
  required bool isFocusBlock,
}) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (_) => BlockInspectorSheet(
      taskId: taskId,
      initialTitle: initialTitle,
      initialStart: initialStart,
      initialMinutes: initialMinutes,
      isFocusBlock: isFocusBlock,
    ),
  );
}

class BlockInspectorSheet extends ConsumerStatefulWidget {
  const BlockInspectorSheet({
    super.key,
    required this.taskId,
    required this.initialTitle,
    required this.initialStart,
    required this.initialMinutes,
    required this.isFocusBlock,
  });

  final int taskId;
  final String initialTitle;
  final DateTime initialStart;
  final int initialMinutes;
  final bool isFocusBlock;

  @override
  ConsumerState<BlockInspectorSheet> createState() =>
      _BlockInspectorSheetState();
}

class _BlockInspectorSheetState extends ConsumerState<BlockInspectorSheet> {
  late final _titleCtrl = TextEditingController(text: widget.initialTitle);
  late DateTime _start = widget.initialStart;
  late double _minutes = widget.initialMinutes.clamp(15, 180).toDouble();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  int get _startMin => _start.hour * 60 + _start.minute;
  int get _durMin => ((_minutes / 5).round() * 5).clamp(15, 180);

  bool get _isDirty =>
      _titleCtrl.text.trim() != widget.initialTitle.trim() ||
      _start != widget.initialStart ||
      _durMin != widget.initialMinutes.clamp(15, 180);

  Future<void> _confirmClose() async {
    if (!_isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await AscentDialog.confirm(
      context: context,
      title: 'Discard block edits?',
      content: 'Your unsaved changes to this block will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _nudge(int deltaMinutes) {
    AscentHaptics.selectionClick();
    setState(() => _start = _start.add(Duration(minutes: deltaMinutes)));
  }

  Future<void> _pickClock() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _start.hour, minute: _start.minute),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = DateTime(
        _start.year,
        _start.month,
        _start.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Enter a title for this block.');
      return;
    }
    setState(() => _busy = true);
    final db = ref.read(databaseProvider);
    final prev = await (db.select(
      db.taskTable,
    )..where((t) => t.id.equals(widget.taskId))).getSingleOrNull();
    await (db.update(
      db.taskTable,
    )..where((t) => t.id.equals(widget.taskId))).write(
      TaskTableCompanion(
        title: Value(title),
        plannedDate: Value(_start),
        estimatedMinutes: Value(_durMin),
      ),
    );
    AscentHaptics.lightImpact();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    if (prev != null && messenger != null) {
      AscentSnackBar.undo(
        context,
        message: 'Updated $title',
        onUndo: () async {
          await (db.update(
            db.taskTable,
          )..where((t) => t.id.equals(widget.taskId))).write(
            TaskTableCompanion(
              title: Value(prev.title),
              plannedDate: Value(prev.plannedDate),
              estimatedMinutes: Value(prev.estimatedMinutes),
            ),
          );
        },
      );
    }
  }

  Future<void> _deferTomorrow() async {
    final nextDay = _start.add(const Duration(days: 1));
    final db = ref.read(databaseProvider);
    final prev = _start;
    await (db.update(db.taskTable)..where((t) => t.id.equals(widget.taskId)))
        .write(TaskTableCompanion(plannedDate: Value(nextDay)));
    AscentHaptics.lightImpact();
    if (!mounted) return;
    Navigator.of(context).pop();
    AscentSnackBar.undo(
      context,
      message: 'Moved to tomorrow at ${formatMinuteOfDay(_startMin)}',
      onUndo: () async {
        await (db.update(db.taskTable)
              ..where((t) => t.id.equals(widget.taskId)))
            .write(TaskTableCompanion(plannedDate: Value(prev)));
      },
    );
  }

  Future<void> _delete() async {
    final db = ref.read(databaseProvider);
    final prev = await (db.select(
      db.taskTable,
    )..where((t) => t.id.equals(widget.taskId))).getSingleOrNull();
    if (prev == null) return;
    await (db.update(db.taskTable)..where((t) => t.id.equals(widget.taskId)))
        .write(const TaskTableCompanion(isArchived: Value(true)));
    AscentHaptics.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pop();
    AscentSnackBar.undo(
      context,
      message: 'Removed “${prev.title}”',
      onUndo: () async {
        await (db.update(db.taskTable)
              ..where((t) => t.id.equals(widget.taskId)))
            .write(const TaskTableCompanion(isArchived: Value(false)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final endMin = (_startMin + _durMin).clamp(0, 24 * 60 - 1);

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (did, _) {
        if (!did) _confirmClose();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Edit block',
                  style: AscentTextStyles.section.copyWith(
                    color: t.label,
                    fontSize: 20,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('block_inspector_delete'),
                tooltip: 'Delete block',
                icon: Icon(AppIcons.deleteOutline, color: t.danger),
                onPressed: _delete,
              ),
              IconButton(
                tooltip: 'Close',
                icon: Icon(AppIcons.close, color: t.labelSecondary),
                onPressed: _confirmClose,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    key: const ValueKey('block_inspector_title'),
                    controller: _titleCtrl,
                    labelText: 'Title',
                    suffixIcon: VoiceMicButton(
                      controller: _titleCtrl,
                      tooltip: 'Speak title',
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _error!,
                      style: AscentTextStyles.caption.copyWith(color: t.danger),
                    ),
                  ],
                  const SizedBox(height: 14),

                  // Live time window card + quick nudge controls
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: t.recessed,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.separator),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _pickClock,
                          child: Row(
                            children: [
                              Icon(
                                AppIcons.schedule,
                                size: 18,
                                color: t.action,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${formatMinuteOfDay(_startMin)} → ${formatMinuteOfDay(endMin)}',
                                  style:
                                      AscentTextStyles.tabular(
                                        AscentTextStyles.label,
                                      ).copyWith(
                                        color: t.label,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              Text(
                                'Change',
                                style: AscentTextStyles.caption.copyWith(
                                  color: t.action,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              'Duration',
                              style: AscentTextStyles.caption.copyWith(
                                color: t.labelSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              formatDurationCompact(_durMin),
                              style:
                                  AscentTextStyles.tabular(
                                    AscentTextStyles.caption,
                                  ).copyWith(
                                    color: t.action,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: t.action,
                            thumbColor: t.action,
                            inactiveTrackColor: t.separator,
                          ),
                          child: Slider(
                            value: _minutes,
                            min: 15,
                            max: 180,
                            divisions: 33,
                            onChanged: (v) => setState(() => _minutes = v),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: AscentButton.ghost(
                                compact: true,
                                label: '-15m',
                                onPressed: () => _nudge(-15),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: AscentButton.ghost(
                                compact: true,
                                label: '+15m',
                                onPressed: () => _nudge(15),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: AscentButton.ghost(
                                compact: true,
                                label: '+30m',
                                onPressed: () => _nudge(30),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AscentButton.tonal(
                          compact: true,
                          icon: AppIcons.event,
                          label: 'Tomorrow',
                          onPressed: _deferTomorrow,
                        ),
                      ),
                      if (widget.isFocusBlock) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: AscentButton.tonal(
                            compact: true,
                            icon: AppIcons.playArrow,
                            label: 'Start focus',
                            onPressed: () {
                              Navigator.of(context).pop();
                              context.push('/focus?taskId=${widget.taskId}');
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          AscentButton.primary(
            key: const ValueKey('block_inspector_save'),
            label: 'Save changes',
            expanded: true,
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    );
  }
}
