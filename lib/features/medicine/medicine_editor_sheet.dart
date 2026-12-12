import 'package:ascent/core/services/haptics.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/app_text_field.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:intl/intl.dart';
import 'care_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../shared/widgets/app_chip.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import 'medicine_time_dialog.dart';
import 'package:ascent/shared/widgets/ascent_popup_menu.dart';

Future<void> showMedicineEditor(
  BuildContext context, {
  Medicine? medicine,
  int? carePlanId,
}) => showAscentCenteredForm<void>(
  context: context,
  maxWidth: 420,
  barrierDismissible: false,
  builder: (_) =>
      MedicineEditorSheet(medicine: medicine, carePlanId: carePlanId),
);

class MedicineEditorSheet extends ConsumerStatefulWidget {
  const MedicineEditorSheet({
    super.key,
    this.medicine,
    this.isDialog = true,
    this.carePlanId,
  });
  final Medicine? medicine;
  final int? carePlanId;
  final bool isDialog;
  @override
  ConsumerState<MedicineEditorSheet> createState() =>
      _MedicineEditorSheetState();
}

class _MedicineEditorSheetState extends ConsumerState<MedicineEditorSheet> {
  late final _name = TextEditingController(text: widget.medicine?.name);
  late final _dose = TextEditingController(text: widget.medicine?.dosage);
  late final _instructions = TextEditingController(
    text: widget.medicine?.instructions,
  );
  late final _type = TextEditingController(
    text: widget.medicine?.type ?? 'tablet',
  );
  late final _duration = TextEditingController(
    text: '${widget.medicine?.durationDays ?? 7}',
  );
  late final _purpose = TextEditingController(text: widget.medicine?.purpose);
  late MedicineSystem _system = MedicineSystem.from(widget.medicine?.system);
  late int _everyDays = widget.medicine?.everyDays ?? 1;
  late int? _carePlanId = widget.medicine?.carePlanId ?? widget.carePlanId;
  late DateTime _start = widget.medicine?.startDate ?? DateTime.now();
  late List<String> _times;
  int _step = 0;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _times = widget.medicine == null
        ? ['09:00']
        : List<String>.from(
            jsonDecode(widget.medicine!.scheduledTimes) as List,
          );
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _dose,
      _instructions,
      _duration,
      _type,
      _purpose,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _validateDetails() {
    final valid = _name.text.trim().isNotEmpty && _dose.text.trim().isNotEmpty;
    setState(
      () => _error = valid
          ? null
          : 'Enter a medicine name and your prescribed dose.',
    );
    return valid;
  }

  Future<void> _pickTime(int index) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final parts = (index < _times.length ? _times[index] : '09:00').split(':');
    final time = await showAscentFrostedDialog<TimeOfDay>(
      context: context,
      builder: (_) => MedicineTimeDialog(
        initialTime: TimeOfDay(
          hour: int.parse(parts[0]),
          minute: int.parse(parts[1]),
        ),
        dose: index + 1,
      ),
    );
    if (!mounted || time == null) return;
    final value =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    if (_times.asMap().entries.any((e) => e.key != index && e.value == value)) {
      setState(() => _error = 'That time is already on your schedule.');
      return;
    }
    setState(() {
      if (index == _times.length) {
        _times.add(value);
      } else {
        _times[index] = value;
      }
      _error = null;
    });
  }

  /// Removes this medicine, its doses and reminders, with Undo.
  Future<void> _delete() async {
    final med = widget.medicine!;
    AscentHaptics.mediumImpact();
    final restore = await ref
        .read(medicineServiceProvider)
        .removeWithUndo(med.id);
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: '${med.name} removed',
      onUndo: () => restore(),
    );
    Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_validateDetails()) {
      setState(() => _step = 0);
      return;
    }
    final days = int.tryParse(_duration.text);
    if (days == null || days < 1 || days > 366 || _times.isEmpty) {
      setState(
        () => _error = 'Add a time and a duration between 1 and 366 days.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final service = ref.read(medicineServiceProvider);
      final times = [..._times]..sort();
      final med = widget.medicine;
      if (med == null) {
        await service.addMedicine(
          name: _name.text.trim(),
          dosage: _dose.text.trim(),
          scheduledTimes: times,
          durationDays: days,
          startDate: _start,
          carePlanId: _carePlanId,
          purpose: _purpose.text,
          instructions: _instructions.text.trim(),
          type: _type.text.trim(),
          system: _system.name,
          everyDays: _everyDays,
        );
      } else {
        await service.updateMedicine(
          med.id,
          name: _name.text.trim(),
          dosage: _dose.text.trim(),
          scheduledTimes: times,
          durationDays: days,
          startDate: _start,
          carePlanId: Value(_carePlanId),
          purpose: _purpose.text,
          instructions: _instructions.text.trim(),
          type: _type.text.trim(),
          system: _system.name,
          everyDays: _everyDays,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Your details are still here.';
        });
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller,
    String hint, {
    TextInputType? keyboard,
    int? maxLength,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: FieldLabel(
      label: label,
      child: TextField(
        key: ValueKey(
          'medicine_${label == 'Medicine name'
              ? 'name'
              : label == 'Dose'
              ? 'dosage'
              : label == 'Instructions (optional)'
              ? 'instructions'
              : label == 'What is it for? (optional)'
              ? 'purpose'
              : label == 'Form (optional)'
              ? 'type'
              : 'duration'}',
        ),
        controller: controller,
        enabled: !_saving,
        keyboardType: keyboard,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: maxLength,
        decoration: InputDecoration(
          hintText: hint,
          counterText: '',
          filled: true,
          fillColor: context.glass.ink.withValues(alpha: .035),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return PopScope(
      canPop: !_saving,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.medicine == null
                          ? 'Add medicine'
                          : 'Edit medicine',
                      style: TextStyle(
                        color: g.ink,
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.6,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(AppIcons.close, size: 20),
                  ),
                ],
              ),
              Text(
                'Your prescription, in your own words.',
                style: TextStyle(color: g.inkMuted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              AscentSegmentedControl<int>(
                segments: const [
                  AscentSegment(value: 0, label: 'Details'),
                  AscentSegment(value: 1, label: 'Schedule'),
                  AscentSegment(value: 2, label: 'Care'),
                ],
                selected: _step,
                enabled: !_saving,
                accented: true,
                onChanged: (value) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() {
                    _step = value;
                    _error = null;
                  });
                },
              ),
              if (_step == 0) ...[
                _field(
                  'Medicine name',
                  _name,
                  'Type any medicine or remedy',
                  maxLength: 200,
                ),
                _field(
                  'Dose',
                  _dose,
                  'As written on your prescription',
                  maxLength: 100,
                ),
                _field(
                  'Instructions (optional)',
                  _instructions,
                  'Food, water, or other notes',
                  maxLength: 2000,
                ),
              ] else if (_step == 2) ...[
                _field(
                  'What is it for? (optional)',
                  _purpose,
                  'Purpose explained by your clinician',
                  maxLength: 1000,
                ),
                const SizedBox(height: 12),
                ref
                    .watch(carePlansProvider)
                    .when(
                      loading: () => const LinearProgressIndicator(),
                      error: (_, _) => TextButton(
                        onPressed: () => ref.invalidate(carePlansProvider),
                        child: const Text('Could not load care plans. Retry'),
                      ),
                      data: (plans) => AscentSelectField<int?>(
                        key: ValueKey('care_plan_$_carePlanId'),
                        label: 'Care plan (optional)',
                        value: plans.any((p) => p.id == _carePlanId)
                            ? _carePlanId
                            : null,
                        options: [
                          const AscentSelectOption<int?>(null, 'No care plan'),
                          for (final plan in plans)
                            AscentSelectOption<int?>(plan.id, plan.title),
                        ],
                        onChanged: _saving
                            ? null
                            : (id) => setState(() => _carePlanId = id),
                      ),
                    ),
                const SizedBox(height: 12),
                Text(
                  'Record the purpose and instructions given by your clinician.',
                  style: TextStyle(color: g.inkMuted, height: 1.5),
                ),
              ] else ...[
                const SizedBox(height: 14),
                Text(
                  'Reminder times',
                  style: TextStyle(color: g.inkSecondary, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < _times.length; i++)
                      InputChip(
                        key: ValueKey('medicine_time_$i'),
                        label: Text(_times[i]),
                        onPressed: _saving ? null : () => _pickTime(i),
                        onDeleted: _saving || _times.length == 1
                            ? null
                            : () => setState(() => _times.removeAt(i)),
                        backgroundColor: g.fill,
                        side: BorderSide(color: g.line),
                      ),
                    AscentButton.ghost(
                      label: 'Add time',
                      icon: AppIcons.add,
                      compact: true,
                      onPressed: _saving
                          ? null
                          : () => _pickTime(_times.length),
                    ),
                  ],
                ),
                _field(
                  'Duration (days)',
                  _duration,
                  '1–366 days, as prescribed',
                  keyboard: TextInputType.number,
                ),
                const SizedBox(height: 12),
                _ChipGroup<MedicineSystem>(
                  label: 'Kind',
                  values: MedicineSystem.values,
                  selected: _system,
                  name: (s) => s.label,
                  keyPrefix: 'medicine_editor_system',
                  onTap: _saving
                      ? null
                      : (s) => setState(() {
                          _system = s;
                          if (!s.forms.contains(_type.text)) {
                            _type.text = s.forms.first;
                          }
                        }),
                ),
                _ChipGroup<String>(
                  label: 'Form',
                  values: [
                    ..._system.forms,
                    if (!_system.forms.contains(_type.text)) _type.text,
                  ],
                  selected: _type.text,
                  name: (f) => '${f[0].toUpperCase()}${f.substring(1)}',
                  keyPrefix: 'medicine_editor_form',
                  onTap: _saving ? null : (f) => setState(() => _type.text = f),
                ),
                _ChipGroup<int>(
                  label: 'Repeats',
                  values: const [1, 2, 7],
                  selected: _everyDays,
                  name: (n) => switch (n) {
                    1 => 'Every day',
                    2 => 'Every other day',
                    _ => 'Once a week',
                  },
                  keyPrefix: 'medicine_editor_every',
                  onTap: _saving ? null : (n) => setState(() => _everyDays = n),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(AppIcons.event),
                  title: const Text('Course starts'),
                  subtitle: Text(DateFormat.yMMMd().format(_start)),
                  onTap: _saving
                      ? null
                      : () async {
                          final date = await showAscentDatePicker(
                            context: context,
                            initialDate: _start,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(
                              DateTime.now().year + 20,
                              12,
                              31,
                            ),
                          );
                          if (mounted && date != null) {
                            setState(() => _start = date);
                          }
                        },
                ),
                const SizedBox(height: 10),
                Text(
                  '${_name.text.trim().isEmpty ? 'Medicine' : _name.text.trim()} · ${_dose.text.trim()}\n${_times.length} reminder${_times.length == 1 ? '' : 's'} each day',
                  style: TextStyle(
                    color: g.inkSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: SharedControlColors.dueRed),
                  ),
                ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (widget.medicine != null && _step == 0)
                    AscentButton.destructive(
                      key: const ValueKey('medicine_edit_delete'),
                      compact: true,
                      icon: AppIcons.deleteOutline,
                      label: 'Delete',
                      onPressed: _saving ? null : _delete,
                    ),
                  AscentButton.ghost(
                    label: _step == 0 ? 'Cancel' : 'Back',
                    compact: true,
                    onPressed: _saving
                        ? null
                        : () {
                            if (_step == 0) {
                              Navigator.pop(context);
                            } else {
                              setState(() => _step = 0);
                            }
                          },
                  ),
                  AscentButton.tonal(
                    label: _step == 0 ? 'Continue' : 'Save medicine',
                    compact: true,
                    loading: _saving,
                    onPressed: _saving
                        ? null
                        : () {
                            if (_step == 0) {
                              if (_validateDetails()) {
                                FocusManager.instance.primaryFocus?.unfocus();
                                setState(() => _step = 1);
                              }
                            } else {
                              _save();
                            }
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A labelled row of choice chips (shared AppChip).
class _ChipGroup<T> extends StatelessWidget {
  const _ChipGroup({
    required this.label,
    required this.values,
    required this.selected,
    required this.name,
    required this.keyPrefix,
    required this.onTap,
  });
  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) name;
  final String keyPrefix;
  final ValueChanged<T>? onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final v in values)
                AppChip(
                  key: ValueKey('${keyPrefix}_$v'),
                  label: name(v),
                  isSelected: v == selected,
                  onTap: onTap == null ? null : () => onTap!(v),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
