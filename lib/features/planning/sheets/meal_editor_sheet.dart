import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/planning/meal_plan_engine.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../../../shared/widgets/ascent_action_menu.dart';
import '../../../../shared/widgets/ascent_button.dart';
import '../../../../shared/widgets/ascent_dialog.dart';
import '../../../../shared/widgets/ascent_sheet.dart';
import '../../../../shared/widgets/ascent_switch_row.dart';
import '../../../../shared/widgets/voice_mic_button.dart';
import '../../nourish/nourish_models.dart';

/// Opens the properly padded Meal Editor panel tied straight to **Ascent Nourish**.
Future<void> showMealEditorSheet(
  BuildContext context, {
  required String dateKey,
  required MealSlotPlan slot,
}) {
  AscentHaptics.selectionClick();
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (_) => MealEditorSheet(dateKey: dateKey, initial: slot),
  );
}

class MealEditorSheet extends ConsumerStatefulWidget {
  const MealEditorSheet({
    super.key,
    required this.dateKey,
    required this.initial,
  });

  final String dateKey;
  final MealSlotPlan initial;

  @override
  ConsumerState<MealEditorSheet> createState() => _MealEditorSheetState();
}

class _MealEditorSheetState extends ConsumerState<MealEditorSheet> {
  late final _titleCtrl = TextEditingController(text: widget.initial.title);
  late final _ingCtrl = TextEditingController(text: widget.initial.ingredients);
  late final _noteCtrl = TextEditingController(text: widget.initial.note);
  late String _category = widget.initial.category;
  late int _minute = widget.initial.effectiveMinute;
  late int _duration = widget.initial.effectiveDuration;
  late bool _logFluidToWater = (widget.initial.fluidMl ?? 0) > 0;
  String? _error;

  bool get _isDirty =>
      _titleCtrl.text.trim() != widget.initial.title.trim() ||
      _ingCtrl.text.trim() != widget.initial.ingredients.trim() ||
      _noteCtrl.text.trim() != widget.initial.note.trim() ||
      _category != widget.initial.category ||
      _minute != widget.initial.effectiveMinute ||
      _duration != widget.initial.effectiveDuration ||
      _logFluidToWater != ((widget.initial.fluidMl ?? 0) > 0);

  Future<void> _confirmClose() async {
    if (!_isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await AscentDialog.confirm(
      context: context,
      title: 'Discard meal edits?',
      content: 'Your unsaved changes to this meal will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      isDestructive: true,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDuration() async {
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Meal duration',
      actions: [
        for (final m in const [15, 30, 45, 60, 90])
          AscentAction(
            m,
            formatDurationCompact(m),
            _duration == m ? AppIcons.check : AppIcons.schedule,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _duration = picked);
  }

  static const _commonSuggestions = <String>[
    'Oats & seasonal fruit',
    'Poha with peanuts',
    'Vegetable dal & roti',
    'Paneer salad bowl',
    'Soaked nuts & green tea',
    'Fresh coconut water',
    'Khichdi & curd',
    'Sprouts chaat',
    'Fresh orange juice',
  ];

  @override
  void dispose() {
    _titleCtrl.dispose();
    _ingCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<String> get _typeahead {
    final q = _titleCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _commonSuggestions
        .where((s) => s.toLowerCase().contains(q) && s.toLowerCase() != q)
        .take(3)
        .toList();
  }

  Future<void> _pickCategory() async {
    final picked = await showAscentActionMenu<NourishCategory>(
      context: context,
      title: 'Nourish category',
      actions: [
        for (final c in NourishCategory.values)
          AscentAction(
            c,
            c.label,
            c.name == _category ? AppIcons.check : c.icon,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _category = picked.name);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60),
    );
    if (picked == null || !mounted) return;
    setState(() => _minute = picked.hour * 60 + picked.minute);
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Enter a meal or snack name.');
      return;
    }
    final cat = NourishCategory.from(_category);
    await ref
        .read(mealPlanDayProvider(widget.dateKey).notifier)
        .updateSlot(
          widget.initial.copyWith(
            title: title,
            category: _category,
            minuteOfDay: _minute,
            durationMinutes: _duration,
            ingredients: _ingCtrl.text.trim(),
            note: _noteCtrl.text.trim(),
            fluidMl: _logFluidToWater
                ? ((cat.defaultFluidMl ?? 0) > 0 ? cat.defaultFluidMl : 200)
                : 0,
            enabled: true,
          ),
        );
    AscentHaptics.lightImpact();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _clear() async {
    await ref
        .read(mealPlanDayProvider(widget.dateKey).notifier)
        .clearSlot(widget.initial.kind);
    AscentHaptics.selectionClick();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cat = NourishCategory.from(_category);
    final matches = _typeahead;

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (did, _) {
        if (!did) _confirmClose();
      },
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Plan ${widget.initial.kind.label}',
                    style: AscentTextStyles.section.copyWith(
                      color: t.label,
                      fontSize: 20,
                    ),
                  ),
                ),
                if (widget.initial.isPlanned)
                  IconButton(
                    tooltip: 'Clear meal',
                    icon: Icon(AppIcons.deleteOutline, color: t.danger),
                    onPressed: _clear,
                  ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(AppIcons.close, color: t.labelSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppTextField(
              key: const ValueKey('meal_editor_title'),
              controller: _titleCtrl,
              labelText: 'What are you having?',
              hintText: 'e.g. Oats with fruit & nuts',
              autofocus: !widget.initial.isPlanned,
              suffixIcon: VoiceMicButton(
                controller: _titleCtrl,
                tooltip: 'Speak meal',
                onChanged: (_) => setState(() {}),
              ),
              onChanged: (v) {
                setState(() {
                  _error = null;
                  if (v.trim().length >= 3) {
                    _category = guessNourishCategory(v);
                  }
                });
              },
            ),
            // Live typeahead shown ONLY while typing (zero upfront chip walls!).
            if (matches.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: t.recessed,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.separator),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < matches.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: t.separator),
                      InkWell(
                        onTap: () {
                          _titleCtrl.text = matches[i];
                          setState(
                            () => _category = guessNourishCategory(matches[i]),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                AppIcons.restaurant,
                                size: 15,
                                color: t.success,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  matches[i],
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.label,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: AscentTextStyles.caption.copyWith(color: t.danger),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Column(
                children: [
                  InkWell(
                    onTap: _pickCategory,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(cat.icon, size: 18, color: cat.tint(t)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Category',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                          ),
                          Text(
                            cat.label,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            AppIcons.chevronRight,
                            size: 16,
                            color: t.labelTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: t.separator),
                  InkWell(
                    onTap: _pickTime,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.schedule, size: 18, color: t.success),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Time',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                          ),
                          Text(
                            formatMinuteOfDay(_minute),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            AppIcons.chevronRight,
                            size: 16,
                            color: t.labelTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: t.separator),
                  InkWell(
                    onTap: _pickDuration,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.schedule, size: 18, color: t.action),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Duration',
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                          ),
                          Text(
                            formatDurationCompact(_duration),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            AppIcons.chevronRight,
                            size: 16,
                            color: t.labelTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: t.separator),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: AscentSwitchRow(
                      title: 'Count fluid toward Water',
                      helper: (cat.defaultFluidMl ?? 0) > 0
                          ? 'Adds ${cat.defaultFluidMl} ml when marked Had it'
                          : 'Only turn on for drinks, soups, or juicy items',
                      value: _logFluidToWater,
                      onChanged: (v) => setState(() => _logFluidToWater = v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _ingCtrl,
              labelText: 'Ingredients (auto-adds to grocery list)',
              hintText: 'e.g. Oats, banana, almonds',
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _noteCtrl,
              labelText: 'Serving or prep note (optional)',
              hintText: 'e.g. Prep night before, warm bowl',
            ),
            const SizedBox(height: 18),
            AscentButton.primary(
              key: const ValueKey('meal_editor_save'),
              label: 'Save meal',
              expanded: true,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
