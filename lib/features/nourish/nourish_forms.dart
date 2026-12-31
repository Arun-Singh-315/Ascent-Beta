import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/notifications/nourish_alerts.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/validation/input_validators.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'nourish_memory.dart';
import 'nourish_models.dart';
import 'nourish_providers.dart';

Future<void> showNourishHabitForm(
  BuildContext context, {
  NourishHabit? editing,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => _NourishHabitSheet(editing: editing),
);

Future<void> showNourishLogForm(
  BuildContext context, {
  required NourishLog editing,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => _NourishLogSheet(editing: editing),
);

class _NourishHabitSheet extends ConsumerStatefulWidget {
  const _NourishHabitSheet({this.editing});
  final NourishHabit? editing;

  @override
  ConsumerState<_NourishHabitSheet> createState() => _NourishHabitSheetState();
}

class _NourishHabitSheetState extends ConsumerState<_NourishHabitSheet> {
  late final _title = TextEditingController(text: widget.editing?.title ?? '');
  late final _serving = TextEditingController(
    text: widget.editing?.servingNote ?? '',
  );
  late final _fluidCtrl = TextEditingController(
    text: widget.editing?.fluidMl?.toString() ?? '250',
  );
  late NourishCategory _category = NourishCategory.from(
    widget.editing?.category ?? 'fruit',
  );
  late String _slot = widget.editing?.timeSlot ?? '11:00';
  late bool _linkWater = widget.editing?.fluidMl != null;
  late final Set<int> _days = (widget.editing?.daysOfWeek ?? '1,2,3,4,5,6,7')
      .split(',')
      .map((s) => int.tryParse(s.trim()))
      .whereType<int>()
      .toSet();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _serving.dispose();
    _fluidCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final parts = _slot.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 11,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null && mounted) {
      setState(() {
        _slot =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _save() async {
    final titleErr = validateTitle(
      _title.text,
      field: 'Habit name',
      maxLen: 80,
    );
    if (titleErr != null) {
      setState(() => _error = titleErr);
      return;
    }
    final ml = _linkWater ? int.tryParse(_fluidCtrl.text.trim()) : null;
    if (_linkWater && (ml == null || ml <= 0 || ml > 5000)) {
      setState(() => _error = 'Enter a valid amount between 1 and 5000 ml.');
      return;
    }
    if (_days.isEmpty) {
      setState(() => _error = 'Pick at least one day.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final sorted = _days.toList()..sort();
      await ref
          .read(nourishDaoProvider)
          .saveHabit(
            id: widget.editing?.id,
            title: _title.text,
            category: _category.name,
            servingNote: _serving.text,
            timeSlot: _slot,
            fluidMl: ml,
            daysOfWeek: sorted.join(','),
            isActive: widget.editing?.isActive ?? true,
          );
      NourishAlerts.syncSoon(ref.read(databaseProvider));
      AscentHaptics.lightImpact();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save this habit. Try again.';
        });
      }
    }
  }

  Future<void> _delete() async {
    final h = widget.editing;
    if (h == null) return;
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete "${h.title}"?',
      content: 'You can undo right after deleting it.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final dao = ref.read(nourishDaoProvider);
    final restore = await dao.deleteHabitWithUndo(h.id);
    final db = ref.read(databaseProvider);
    NourishAlerts.syncSoon(db);
    if (!mounted) return;
    showUndoSnackbar(
      context,
      message: '${h.title} removed',
      onUndo: () async {
        await restore();
        NourishAlerts.syncSoon(db);
      },
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    const dayLetters = [
      (1, 'M'),
      (2, 'T'),
      (3, 'W'),
      (4, 'T'),
      (5, 'F'),
      (6, 'S'),
      (7, 'S'),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.editing == null ? 'New healthy habit' : 'Edit habit',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(AppIcons.close),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          FieldLabel(
            label: 'What do you want to have?',
            child: AppTextField(
              key: const ValueKey('nourish_habit_title'),
              controller: _title,
              hintText: 'e.g. Fresh ABC juice or Seasonal fruit',
              autofocus: widget.editing == null,
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final picked = await showAscentActionMenu<NourishCategory>(
                context: context,
                title: 'Category',
                actions: [
                  for (final c in NourishCategory.values)
                    AscentAction(c, c.label, c.icon),
                ],
              );
              if (picked == null) return;
              setState(() {
                _category = picked;
                if (widget.editing == null && picked.defaultFluidMl != null) {
                  _linkWater = true;
                  _fluidCtrl.text = '${picked.defaultFluidMl}';
                }
              });
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: t.recessed.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Row(
                children: [
                  Text(
                    'Category',
                    style: AscentTextStyles.body.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AscentTextStyles.body.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    AppIcons.keyboardArrowDown,
                    size: 18,
                    color: t.labelTertiary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          FieldLabel(
            label: 'Serving or note (optional)',
            child: AppTextField(
              controller: _serving,
              hintText: 'e.g. 1 bowl, no sugar, before lunch',
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Container(
            decoration: BoxDecoration(
              color: t.recessed.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.separator),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _pickTime,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Icon(AppIcons.schedule, size: 18, color: t.action),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Preferred time',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      formatNourishSlot(_slot),
                      style: AscentTextStyles.row.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (day, letter) in dayLetters)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() {
                    if (_days.contains(day) && _days.length > 1) {
                      _days.remove(day);
                    } else {
                      _days.add(day);
                    }
                  }),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: _days.contains(day) ? t.actionFill : t.recessed,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      letter,
                      style: AscentTextStyles.meta.copyWith(
                        color: _days.contains(day) ? t.onAction : t.label,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          AscentSwitchRow(
            title: 'Also count toward Water',
            helper: 'Adds ml to Hydration & removes it on Undo/Delete',
            value: _linkWater,
            onChanged: (v) => setState(() => _linkWater = v),
          ),
          if (_linkWater) ...[
            const SizedBox(height: 8),
            FieldLabel(
              label: 'Fluid amount (ml)',
              child: AppTextField(
                controller: _fluidCtrl,
                keyboardType: TextInputType.number,
                hintText: 'e.g. 250',
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          const SizedBox(height: AppSpace.s16),
          Row(
            spacing: 8,
            children: [
              if (widget.editing != null)
                AscentButton.destructive(
                  label: 'Delete',
                  icon: AppIcons.deleteOutline,
                  onPressed: _delete,
                ),
              Expanded(
                child: AscentButton.primary(
                  key: const ValueKey('nourish_habit_save'),
                  label: widget.editing == null ? 'Add habit' : 'Save changes',
                  loading: _saving,
                  expanded: true,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NourishLogSheet extends ConsumerStatefulWidget {
  const _NourishLogSheet({required this.editing});
  final NourishLog editing;

  @override
  ConsumerState<_NourishLogSheet> createState() => _NourishLogSheetState();
}

class _NourishLogSheetState extends ConsumerState<_NourishLogSheet> {
  late final _title = TextEditingController(text: widget.editing.title);
  late final _note = TextEditingController(text: widget.editing.note);
  late final _fluid = TextEditingController(
    text: widget.editing.fluidMl?.toString() ?? '',
  );
  late NourishCategory _category = NourishCategory.from(
    widget.editing.category,
  );
  late String _status = widget.editing.status;
  late bool _linkWater = widget.editing.fluidMl != null;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _fluid.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      AscentSnackBar.error(context, message: 'Enter a name for this entry.');
      return;
    }
    setState(() => _saving = true);
    final ml = _linkWater ? int.tryParse(_fluid.text.trim()) : null;
    await ref
        .read(nourishDaoProvider)
        .updateLog(
          id: widget.editing.id,
          title: _title.text,
          category: _category.name,
          status: _status,
          note: _note.text,
          fluidMl: (ml != null && ml > 0) ? ml : null,
        );
    await NourishItemMemory.remember(
      title: _title.text,
      category: _category,
      fluidMl: (ml != null && ml > 0) ? ml : null,
    );
    AscentHaptics.lightImpact();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final dao = ref.read(nourishDaoProvider);
    final restore = await dao.deleteLogWithUndo(widget.editing.id);
    if (!mounted) return;
    showUndoSnackbar(
      context,
      message: '${widget.editing.title} deleted',
      onUndo: restore,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Edit entry',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(AppIcons.close),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          FieldLabel(
            label: 'Item',
            child: AppTextField(controller: _title),
          ),
          const SizedBox(height: AppSpace.s12),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final picked = await showAscentActionMenu<NourishCategory>(
                context: context,
                title: 'Category',
                actions: [
                  for (final c in NourishCategory.values)
                    AscentAction(c, c.label, c.icon),
                ],
              );
              if (picked == null) return;
              setState(() => _category = picked);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: t.recessed.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Row(
                children: [
                  Text(
                    'Category',
                    style: AscentTextStyles.body.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AscentTextStyles.body.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    AppIcons.keyboardArrowDown,
                    size: 18,
                    color: t.labelTertiary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Row(
            spacing: 8,
            children: [
              AppChip(
                label: 'Had it',
                isSelected: _status == 'done',
                onTap: () => setState(() => _status = 'done'),
              ),
              AppChip(
                label: 'Skipped',
                isSelected: _status == 'skipped',
                onTap: () => setState(() => _status = 'skipped'),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          AscentSwitchRow(
            title: 'Also count toward Water',
            helper: 'Keeps linked Hydration ml in sync automatically',
            value: _linkWater,
            onChanged: (v) => setState(() {
              _linkWater = v;
              if (v && _fluid.text.trim().isEmpty) {
                _fluid.text = '${_category.defaultFluidMl ?? 250}';
              }
            }),
          ),
          if (_linkWater) ...[
            const SizedBox(height: AppSpace.s8),
            FieldLabel(
              label: 'Water link (ml)',
              child: AppTextField(
                controller: _fluid,
                keyboardType: TextInputType.number,
                hintText: 'e.g. 250',
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s12),
          FieldLabel(
            label: 'Note (optional)',
            child: AppTextField(
              controller: _note,
              hintText: 'e.g. Fresh pomegranate, no sugar',
            ),
          ),
          const SizedBox(height: AppSpace.s16),
          Row(
            spacing: 8,
            children: [
              AscentButton.destructive(
                key: const ValueKey('nourish_log_delete'),
                label: 'Delete',
                icon: AppIcons.deleteOutline,
                onPressed: _delete,
              ),
              Expanded(
                child: AscentButton.primary(
                  key: const ValueKey('nourish_log_save'),
                  label: 'Update',
                  loading: _saving,
                  expanded: true,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
