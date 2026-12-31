import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/entry/photo_text.dart';
import '../../core/entry/smart_draft.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/voice_input.dart';
import '../../core/validation/input_validators.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'care_forms.dart';

/// Adds a medicine, or edits [medicine], on one screen. Returns the last
/// id added.
Future<int?> showMedicineForm(
  BuildContext context, {
  Medicine? medicine,
  int? carePlanId,
}) => showAscentSheet<int>(
  context: context,
  fullScreen: true,
  builder: (_) =>
      MedicineFormScreen(medicine: medicine, carePlanId: carePlanId),
);

/// One field, then a card with everything filled in: each value is a chip
/// that opens its choices in place. The line can be typed, spoken, picked,
/// repeated from before, pasted as a list or read from a photo; the
/// [MedicineEntry] engine fills the rest. What is rarely needed waits under
/// More details.
class MedicineFormScreen extends ConsumerStatefulWidget {
  const MedicineFormScreen({
    super.key,
    this.medicine,
    this.carePlanId,
    this.clock,
  });
  final Medicine? medicine;
  final int? carePlanId;
  final DateTime Function()? clock;

  @override
  ConsumerState<MedicineFormScreen> createState() => _MedicineFormScreenState();
}

typedef _Owner = ({String person, String? course});

class _MedicineFormScreenState extends ConsumerState<MedicineFormScreen> {
  late final _line = TextEditingController(text: widget.medicine?.name);
  VoiceInput? _voice;
  bool _listening = false, _reading = false, _scanned = false;
  bool _saving = false, _more = false;

  /// What was changed by hand, by field, over whatever the line says. Typing
  /// on keeps it.
  final _changes = <String, MedicineEntry Function(MedicineEntry)>{};

  /// The chip whose choices are open.
  String? _open;

  /// The suggestion taken, so the list doesn't offer it again.
  String? _picked;

  /// Lines of a list that were unticked.
  final _skipped = <String>{};

  /// Whose and what for, once chosen here; null keeps what it came with.
  _Owner? _owner;
  final _newPeople = <String>[], _newCourses = <String>[];
  late DateTime _start = widget.medicine?.startDate ?? _now;
  String _stock = '';
  int? _lastId;
  int _added = 0;

  bool get _editing => widget.medicine != null;
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void dispose() {
    if (_listening) _voice?.stop();
    _line.dispose();
    super.dispose();
  }

  // ── What the line means ──────────────────────────────────────────────

  List<String> get _lines => [
    for (final l in _line.text.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];

  bool get _isList => !_editing && _lines.length > 1;

  MedicineEntry? _entry(List<Medicine> history) {
    final MedicineEntry base;
    if (widget.medicine case final m?) {
      base = MedicineEntry.fromMedicine(m).copyWith(name: _line.text.trim());
    } else {
      if (_lines.isEmpty) return null;
      base = medicineEntry(_lines.first, history: history);
    }
    return _changes.values.fold<MedicineEntry>(base, (e, f) => f(e));
  }

  /// Puts a change last, so it wins over the ones before it.
  void _change(String field, MedicineEntry Function(MedicineEntry) f) =>
      setState(() {
        _changes.remove(field);
        _changes[field] = f;
      });

  void _typed(String text) => setState(() {
    if (_editing) return;
    if (text.trim().isEmpty) {
      _changes.clear();
      _open = null;
      _picked = null;
      _scanned = false;
    }
  });

  void _setLine(String text) {
    _line.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _typed(text);
  }

  void _pick(String name, {List<String> aliases = const []}) {
    AscentHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    _setLine(pickedLine(_line.text, name, aliases: aliases));
    setState(() => _picked = name);
  }

  // ── Other ways in ────────────────────────────────────────────────────

  Future<void> _listen() async {
    final VoiceInput voice = _voice ?? ref.read(voiceInputProvider);
    _voice = voice;
    if (_listening) return voice.stop();
    final typed = _line.text.trimRight();
    final base = typed.isEmpty ? '' : '$typed ';
    setState(() => _listening = true);
    final ok = await voice.start(
      onText: (words) {
        if (mounted) _setLine('$base$words');
      },
      onDone: () {
        if (mounted && _listening) setState(() => _listening = false);
      },
    );
    if (ok || !mounted) return;
    setState(() => _listening = false);
    AscentSnackBar.show(
      context,
      message: 'Voice isn’t available. Allow the microphone, or type instead.',
      icon: AppIcons.micOff,
    );
  }

  Future<void> _scan(List<Medicine> history) async {
    FocusScope.of(context).unfocus();
    final camera = await showAscentActionMenu<bool>(
      context: context,
      title: 'Read a prescription or strip',
      actions: const [
        AscentAction(true, 'Take a photo', AppIcons.cameraAlt),
        AscentAction(false, 'Choose photos', AppIcons.photoLibrary),
      ],
    );
    if (camera == null || !mounted) return;
    setState(() => _reading = true);
    String? text;
    var failed = false;
    try {
      text = await ref.read(photoTextProvider).read(camera: camera);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _reading = false);
    if (failed) {
      AscentSnackBar.error(context, message: 'Couldn’t read the photo.');
      return;
    }
    if (text == null) return;
    final found = medicineLinesIn(text, history: history);
    if (found.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'No medicine found in the photo. Try closer, or type it.',
        icon: AppIcons.image,
      );
      return;
    }
    _setLine([..._lines, ...found].join('\n'));
    setState(() => _scanned = true);
  }

  // ── Whose and what for ───────────────────────────────────────────────

  static const _mine = 'My care', _everyday = 'Medicines for ';

  _Owner _ownerOf(MedicineEntry? e, List<CarePlan> plans) {
    if (_owner case final o?) return o;
    final id = widget.carePlanId ?? e?.planId;
    final p = plans
        .where((p) => p.id == id && (_editing || !p.isArchived))
        .firstOrNull;
    if (p == null) return (person: 'Me', course: null);
    return (
      person: p.person == _mine ? 'Me' : p.person,
      course: p.title.startsWith(_everyday) ? null : p.title,
    );
  }

  /// The plan [e] goes into, made when it isn't there yet. Untouched, it
  /// stays exactly where it was.
  Future<int?> _planFor(MedicineEntry e) async {
    final repo = ref.read(careRepositoryProvider);
    if (_owner == null) {
      if (_editing) return widget.medicine!.carePlanId;
      final id = widget.carePlanId ?? e.planId;
      if (id == null) return null;
      final plans = await repo.watchPlans().first;
      return plans.any((p) => p.id == id && !p.isArchived) ? id : null;
    }
    final (:person, :course) = _owner!;
    if (person == 'Me' && course == null) return null;
    final owner = person == 'Me' ? _mine : person;
    final title = course ?? '$_everyday$person';
    final plans = await repo.watchPlans().first;
    return plans
            .where(
              (p) => !p.isArchived && p.person == owner && p.title == title,
            )
            .firstOrNull
            ?.id ??
        await repo.savePlan(
          title: title,
          person: owner,
          clinician: '',
          notes: '',
        );
  }

  Future<String?> _ask(String title, String hint) async {
    final said = await showAscentFrostedDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: title, hint: hint),
    );
    return said == null || said.trim().isEmpty ? null : said.trim();
  }

  // ── Saving ───────────────────────────────────────────────────────────

  Future<int> _add(MedicineEntry e, {int? stock}) async => ref
      .read(medicineServiceProvider)
      .addMedicine(
        name: e.name.trim(),
        dosage: e.dose.trim(),
        scheduledTimes: e.times,
        durationDays: e.days,
        startDate: _start,
        instructions: e.instructions,
        type: e.form,
        purpose: e.purpose,
        carePlanId: await _planFor(e),
        stockCount: stock,
        system: e.system.name,
        everyDays: e.everyDays,
      );

  /// What stops [e] from being saved, opening its chip.
  String? _problem(MedicineEntry e) {
    final nameErr = validateTitle(e.name, field: 'Medicine name', maxLen: 80);
    final (field, says) = nameErr != null
        ? ('name', nameErr)
        : e.dose.trim().isEmpty
        ? ('dose', 'Say how much to take.')
        : e.days < 1 || e.days > 366
        ? ('days', 'Use 1 to 366 days.')
        : (null, null);
    if (field != null) setState(() => _open = field);
    return says;
  }

  Future<void> _save(MedicineEntry e, {bool another = false}) async {
    if (_saving) return;
    final stockErr = validateWholeNumber(
      _stock,
      field: 'Stock',
      min: 0,
      max: 10000,
    );
    final stock = _stock.trim().isEmpty ? null : int.tryParse(_stock.trim());
    final wrong = _problem(e) ?? stockErr;
    if (wrong != null) {
      AscentSnackBar.error(context, message: wrong);
      return;
    }
    setState(() => _saving = true);
    final service = ref.read(medicineServiceProvider);
    try {
      if (widget.medicine case final m?) {
        await service.updateMedicine(
          m.id,
          name: e.name,
          dosage: e.dose.trim(),
          scheduledTimes: e.times,
          durationDays: e.days,
          startDate: _start,
          instructions: e.instructions,
          type: e.form,
          purpose: e.purpose,
          carePlanId: Value(await _planFor(e)),
          system: e.system.name,
          everyDays: e.everyDays,
        );
        if (!mounted) return;
        AscentHaptics.lightImpact();
        Navigator.of(context).pop(m.id);
        return;
      }
      final id = await _add(e, stock: stock);
      if (!mounted) return;
      AscentHaptics.lightImpact();
      showUndoSnackbar(
        context,
        message: '${e.name} added',
        onUndo: () => service.deleteMedicine(id),
      );
      if (!another) {
        Navigator.of(context).pop(id);
        return;
      }
      _setLine('');
      setState(() {
        _lastId = id;
        _added++;
        _stock = '';
        _more = false;
        _saving = false;
      });
    } catch (error) {
      _failed(error);
    }
  }

  void _failed(Object error) {
    if (!mounted) return;
    setState(() => _saving = false);
    AscentSnackBar.error(
      context,
      message: error is ArgumentError
          ? '${error.message}'
          : 'Couldn’t save. What you wrote is still here.',
    );
  }

  /// Saves every ticked line, with one Undo. All or none.
  Future<void> _saveAll(List<MedicineEntry> list) async {
    if (_saving) return;
    setState(() => _saving = true);
    final service = ref.read(medicineServiceProvider);
    final ids = <int>[];
    try {
      for (final e in list) {
        ids.add(await _add(e));
      }
      if (!mounted) return;
      AscentHaptics.lightImpact();
      showUndoSnackbar(
        context,
        message: '${ids.length} medicines added',
        onUndo: () async {
          for (final id in ids) {
            await service.deleteMedicine(id);
          }
        },
      );
      Navigator.of(context).pop(ids.last);
    } catch (error) {
      for (final id in ids) {
        await service.deleteMedicine(id);
      }
      _failed(error);
    }
  }

  /// Removes this medicine, its doses and reminders, with Undo.
  Future<void> _delete() async {
    final med = widget.medicine!;
    setState(() => _saving = true);
    AscentHaptics.mediumImpact();
    try {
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
    } catch (error) {
      _failed(error);
    }
  }

  // ── The screen ───────────────────────────────────────────────────────

  String _clock(String hhmm) => TimeOfDay(
    hour: int.parse(hhmm.substring(0, 2)),
    minute: int.parse(hhmm.substring(3)),
  ).format(context).toLowerCase();

  static String _often(int n) => switch (n) {
    1 => 'Daily',
    2 => 'Every other day',
    7 => 'Weekly',
    _ => 'Every $n days',
  };

  static String _cap(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final history = ref.watch(allMedicinesStreamProvider).value ?? const [];
    final plans = ref.watch(carePlansProvider).value ?? const <CarePlan>[];
    final entry = _isList ? null : _entry(history);
    final list = _isList
        ? [for (final l in _lines) (l, medicineEntry(l, history: history))]
        : const <(String, MedicineEntry)>[];
    final chosen = [
      for (final (l, e) in list)
        if (!_skipped.contains(l)) e,
    ];
    final canSave = _isList
        ? chosen.isNotEmpty
        : entry != null && entry.name.trim().isNotEmpty;

    return PopScope(
      canPop: !_saving,
      child: Column(
        key: const ValueKey('medicine_form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.s8),
            child: Row(
              children: [
                AscentButton.ghost(
                  key: const ValueKey('medicine_form_close'),
                  label: _added == 0 ? 'Cancel' : 'Done',
                  compact: true,
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(_lastId),
                ),
                Expanded(
                  child: Text(
                    _editing
                        ? 'Edit medicine'
                        : _added == 0
                        ? 'Add medicine'
                        : '$_added added',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.dialogTitle.copyWith(
                      color: t.label,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.s74),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _field(history),
                  if (_reading)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.s12),
                      child: _note('Reading the photo on your phone…'),
                    ),
                  if (!_editing && _lines.isEmpty) _starters(history),
                  if (entry != null && !_editing) _suggestions(entry, history),
                  if (entry != null) _card(entry, history),
                  if (_isList) _listCard(list),
                  if (entry != null || _isList)
                    _details(entry, _ownerOf(entry, plans), plans),
                  if (entry != null && !_editing) ...[
                    const SizedBox(height: AppSpace.s8),
                    AscentButton.ghost(
                      key: const ValueKey('medicine_save_another'),
                      label: 'Save and add another',
                      expanded: true,
                      onPressed: _saving || !canSave
                          ? null
                          : () => _save(entry, another: true),
                    ),
                  ],
                  if (_editing) ...[
                    const SizedBox(height: AppSpace.s24),
                    AscentButton.destructive(
                      key: const ValueKey('medicine_edit_delete'),
                      icon: AppIcons.deleteOutline,
                      label: 'Delete medicine',
                      onPressed: _saving ? null : _delete,
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s8,
              AppSpace.s16,
              AppSpace.s12,
            ),
            child: AscentButton.primary(
              key: const ValueKey('medicine_save'),
              label: !_isList
                  ? 'Save'
                  : chosen.length == list.length
                  ? 'Add all ${list.length}'
                  : 'Add ${chosen.length}',
              expanded: true,
              loading: _saving,
              onPressed: _saving || !canSave
                  ? null
                  : () => _isList ? _saveAll(chosen) : _save(entry!),
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(String text, {Key? key}) => Text(
    text,
    key: key,
    style: AscentTextStyles.caption.copyWith(
      color: context.tokens.labelSecondary,
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s16, bottom: AppSpace.s8),
    child: _note(text),
  );

  Widget _wrap(List<Widget> chips) =>
      Wrap(spacing: AppSpace.s8, runSpacing: AppSpace.s8, children: chips);

  Widget _chip(
    String key,
    String label,
    VoidCallback onTap, {
    bool on = false,
    IconData? icon,
  }) => Semantics(
    selected: on,
    child: AppChip(
      key: ValueKey(key),
      label: label,
      icon: icon,
      height: 44,
      isSelected: on,
      onTap: _saving
          ? null
          : () {
              AscentHaptics.selectionClick();
              onTap();
            },
    ),
  );

  Widget _field(List<Medicine> history) {
    if (_editing) {
      return AppTextField(
        key: const ValueKey('medicine_line'),
        controller: _line,
        labelText: 'Medicine name',
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [LengthLimitingTextInputFormatter(200)],
        onChanged: _typed,
      );
    }
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: const ValueKey('medicine_line'),
          controller: _line,
          autofocus: true,
          hintText: 'Name, or the whole line',
          minLines: 1,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          onChanged: _typed,
        ),
        Row(
          children: [
            IconButton(
              key: const ValueKey('medicine_speak'),
              tooltip: _listening ? 'Stop listening' : 'Speak',
              onPressed: _saving ? null : _listen,
              icon: Icon(
                _listening ? AppIcons.stop : AppIcons.mic,
                color: t.action,
              ),
            ),
            IconButton(
              key: const ValueKey('medicine_scan'),
              tooltip: 'Read a photo',
              onPressed: _saving || _reading ? null : () => _scan(history),
              icon: Icon(AppIcons.cameraAlt, color: t.action),
            ),
            const SizedBox(width: AppSpace.s4),
            Expanded(
              child: _note(
                _listening
                    ? 'Listening…'
                    : 'Speak, read a photo, or paste a list',
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Before anything is typed: what they took before, then common ones.
  Widget _starters(List<Medicine> history) {
    final before = repeatable(history, _now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (before.isNotEmpty) ...[
          _label('Taken before'),
          _wrap([
            for (final m in before)
              _chip(
                'medicine_before_${m.id}',
                m.name,
                () => _pick(m.name),
                icon: AppIcons.history,
              ),
          ]),
        ],
        _label('Common'),
        _wrap([
          for (final m in [
            ...popularFor(MedicineSystem.allopathy, limit: 3),
            ...popularFor(MedicineSystem.supplement, limit: 3),
            ...popularFor(MedicineSystem.homeopathy, limit: 1),
            ...popularFor(MedicineSystem.ayurveda, limit: 1),
          ])
            _chip(
              'medicine_popular_${m.name}',
              m.name,
              () => _pick(m.name, aliases: m.aliases),
            ),
        ]),
      ],
    );
  }

  Widget _suggestions(MedicineEntry entry, List<Medicine> history) {
    final line = _lines.first;
    if (_picked != null && line.startsWith(_picked!)) {
      return const SizedBox.shrink();
    }
    final (:mine, :known) = suggestMedicines(line, history);
    Widget row(String name, String detail, IconData icon, VoidCallback onTap) =>
        InkWell(
          key: ValueKey('medicine_suggestion_$name'),
          onTap: onTap,
          borderRadius: AppGeometry.roundedr10,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s8),
              child: Row(
                children: [
                  Icon(icon, color: context.tokens.care),
                  const SizedBox(width: AppSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: AscentTextStyles.row.copyWith(
                            color: context.tokens.label,
                          ),
                        ),
                        _note(detail),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in mine)
          if (m.name != entry.name)
            row(
              m.name,
              '${m.dosage} · as last time',
              AppIcons.history,
              () => _pick(m.name),
            ),
        for (final m in known)
          if (m.name != entry.name)
            row(
              m.name,
              [
                if (m.strength.isNotEmpty) m.strength,
                m.purpose,
                m.frequency.label.toLowerCase(),
              ].join(' · '),
              m.system.icon,
              () => _pick(m.name, aliases: m.aliases),
            ),
      ],
    );
  }

  /// Everything filled in, each value a chip that opens its choices here.
  Widget _card(MedicineEntry e, List<Medicine> history) {
    final t = context.tokens;
    void toggle(String field) =>
        setState(() => _open = _open == field ? null : field);
    final last = DateTime(_start.year, _start.month, _start.day + e.days - 1);
    final weekly = e.everyDays == 7
        ? '${DateFormat.EEEE().format(_start)}s, '
        : '';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: AscentCard.solid(
        hasShadow: false,
        padding: const EdgeInsets.all(AppSpace.s16),
        child: Column(
          key: const ValueKey('medicine_card'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_editing)
              Semantics(
                button: true,
                label: 'Name: ${e.name}. Change',
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('medicine_name_edit'),
                  onTap: _saving ? null : () => toggle('name'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.name.isEmpty ? 'Name' : e.name,
                            style: AscentTextStyles.cardTitle.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                        Icon(AppIcons.edit, size: 18, color: t.labelTertiary),
                      ],
                    ),
                  ),
                ),
              ),
            if (_open == 'name') ...[
              _OwnField(
                key: const ValueKey('medicine_name'),
                value: e.name,
                hint: 'Name',
                maxLength: 200,
                onChanged: (v) => _change('name', (x) => x.copyWith(name: v)),
              ),
              const SizedBox(height: AppSpace.s12),
            ],
            _wrap([
              for (final (field, label) in [
                ('often', _often(e.everyDays)),
                ('times', e.times.map(_clock).join(' · ')),
                ('dose', e.dose.trim().isEmpty ? 'How much?' : e.dose),
                ('days', e.days < 1 ? 'How long?' : _days(e.days)),
                (
                  'food',
                  e.food == FoodTiming.any
                      ? 'With or without food'
                      : e.food.label,
                ),
              ])
                _chip(
                  'medicine_chip_$field',
                  label,
                  () => toggle(field),
                  on: _open == field,
                ),
            ]),
            if (_open != null && _open != 'name')
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.s12),
                child: _choices(e, history),
              ),
            const SizedBox(height: AppSpace.s12),
            if (e.days > 0)
              _note(
                '${weekly.isEmpty ? 'Until' : '${weekly}until'} ${DateFormat('EEE d MMM').format(last)}',
                key: const ValueKey('medicine_until'),
              ),
            if (!_editing)
              _note(switch (e.from) {
                EntrySource.history => 'Filled in as you had it last time.',
                EntrySource.catalog =>
                  'Usual timing filled in. ${e.system.tip}',
                EntrySource.typed => e.system.tip,
              }, key: const ValueKey('medicine_source')),
          ],
        ),
      ),
    );
  }

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  Widget _choices(MedicineEntry e, List<Medicine> history) {
    switch (_open) {
      case 'often':
        return _wrap([
          for (final n in {1, 2, 7, e.everyDays})
            _chip(
              'medicine_often_$n',
              _often(n),
              () => _change(
                'often',
                (x) => x.copyWith(
                  everyDays: n,
                  // Weekly over a few days would be a single dose.
                  days: n == 7 && x.days < 28 ? 56 : null,
                ),
              ),
              on: e.everyDays == n,
            ),
        ]);
      case 'times':
        final usual = usualTimes(history);
        void set(List<String> times) =>
            _change('times', (x) => x.copyWith(times: times));
        // The last one stays: a medicine needs a time.
        void flip(String time) => e.times.contains(time)
            ? e.times.length > 1
                  ? set([...e.times]..remove(time))
                  : null
            : set([...e.times, time]);
        return _wrap([
          for (final s in DaySlot.values)
            _chip(
              'medicine_slot_${s.name}',
              '${s.label} ${_clock(usual[s]!)}',
              () => flip(usual[s]!),
              on: e.times.contains(usual[s]),
            ),
          for (final time in e.times)
            if (!usual.containsValue(time))
              _chip(
                'medicine_time_$time',
                _clock(time),
                () => flip(time),
                on: true,
                icon: e.times.length > 1 ? AppIcons.close : null,
              ),
          if (e.times.length < 10)
            _chip('medicine_time_other', 'Other', () async {
              final at = await showAscentTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(_now),
                helpText: 'When do you take it?',
                minuteStep: 1,
              );
              if (at == null || !mounted) return;
              set([
                ...e.times,
                '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}',
              ]);
            }, icon: AppIcons.add),
        ]);
      case 'dose':
        return _OwnField(
          key: const ValueKey('medicine_dose'),
          value: e.dose,
          hint: 'As on your prescription, e.g. 1 tablet',
          maxLength: 100,
          onChanged: (v) => _change('dose', (x) => x.copyWith(dose: v)),
        );
      case 'days':
        void set(int n) => _change('days', (x) => x.copyWith(days: n));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _wrap([
              for (final n
                  in e.everyDays == 7
                      ? const [28, 56, 84]
                      : const [3, 5, 7, 14, 30, 90])
                _chip(
                  'medicine_days_$n',
                  e.everyDays == 7 ? '${n ~/ 7} weeks' : _days(n),
                  () => set(n),
                  on: e.days == n,
                ),
            ]),
            const SizedBox(height: AppSpace.s12),
            _OwnField(
              key: const ValueKey('medicine_days_exact'),
              value: e.days < 1 ? '' : '${e.days}',
              hint: 'Days, 1 to 366',
              maxLength: 3,
              number: true,
              onChanged: (v) => set(int.tryParse(v) ?? 0),
            ),
          ],
        );
      default:
        return _wrap([
          for (final f in FoodTiming.values)
            _chip(
              'medicine_food_${f.name}',
              f.label,
              () => _change('food', (x) => x.copyWith(food: f)),
              on: e.food == f,
            ),
        ]);
    }
  }

  /// Several medicines at once: one row each, ticked.
  Widget _listCard(List<(String, MedicineEntry)> list) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: AscentCard.solid(
        hasShadow: false,
        padding: const EdgeInsets.all(AppSpace.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_scanned)
              Padding(
                padding: const EdgeInsets.all(AppSpace.s8),
                child: _note(
                  'Read from your photo. Check each one against the paper; '
                  'fix a line above if it is wrong.',
                  key: const ValueKey('medicine_scan_check'),
                ),
              ),
            for (final (i, (line, e)) in list.indexed)
              Semantics(
                checked: !_skipped.contains(line),
                child: InkWell(
                  key: ValueKey('medicine_row_$i'),
                  borderRadius: AppGeometry.roundedr10,
                  onTap: _saving
                      ? null
                      : () => setState(
                          () => _skipped.contains(line)
                              ? _skipped.remove(line)
                              : _skipped.add(line),
                        ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpace.s8),
                      child: Row(
                        children: [
                          AscentTick(done: !_skipped.contains(line)),
                          const SizedBox(width: AppSpace.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.name,
                                  style: AscentTextStyles.row.copyWith(
                                    color: t.label,
                                  ),
                                ),
                                _note(
                                  [
                                    _often(e.everyDays),
                                    ...e.times.map(_clock),
                                    e.dose,
                                    _days(e.days),
                                    if (e.instructions.isNotEmpty)
                                      e.instructions,
                                  ].join(' · '),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Form, notes, whose it is, stock and start: closed until wanted. A list
  /// only has the parts its medicines share.
  Widget _details(MedicineEntry? e, _Owner owner, List<CarePlan> plans) {
    final t = context.tokens;
    final open = [
      for (final p in plans)
        if (!p.isArchived) p,
    ];
    final people = {
      'Me',
      for (final p in open)
        if (p.person != _mine) p.person,
      ..._newPeople,
      owner.person,
    };
    final care = owner.person == 'Me' ? _mine : owner.person;
    final courses = {
      for (final p in open)
        if (p.person == care && !p.title.startsWith(_everyday)) p.title,
      ..._newCourses,
      ?owner.course,
    };
    final shut = [
      if (owner.person != 'Me') 'For ${owner.person}',
      ?owner.course,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.s8),
        Semantics(
          button: true,
          expanded: _more,
          child: InkWell(
            key: const ValueKey('medicine_more'),
            borderRadius: AppGeometry.roundedr10,
            onTap: () => setState(() => _more = !_more),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'More details',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                        if (!_more && shut.isNotEmpty) _note(shut),
                      ],
                    ),
                  ),
                  Icon(
                    _more ? AppIcons.expandLess : AppIcons.expandMore,
                    color: t.labelSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_more) ...[
          _label('Who it’s for'),
          _wrap([
            for (final p in people)
              _chip(
                'medicine_person_$p',
                p,
                () => setState(() => _owner = (person: p, course: null)),
                on: owner.person == p,
              ),
            _chip('medicine_person_add', 'Someone else', () async {
              final name = await _ask('Who is it for?', 'e.g. Mum');
              if (name == null || !mounted) return;
              setState(() {
                _newPeople.add(name);
                _owner = (person: name, course: null);
              });
            }, icon: AppIcons.add),
          ]),
          _label('Care plan'),
          _wrap([
            for (final c in courses)
              _chip(
                'medicine_course_$c',
                c,
                () => setState(
                  () => _owner = (
                    person: owner.person,
                    course: owner.course == c ? null : c,
                  ),
                ),
                on: owner.course == c,
              ),
            _chip('medicine_course_add', 'New, e.g. Fever', () async {
              final name = await _ask(
                'What is it for?',
                'e.g. Fever, Back pain',
              );
              if (name == null || !mounted) return;
              setState(() {
                _newCourses.add(name);
                _owner = (person: owner.person, course: name);
              });
            }, icon: AppIcons.add),
          ]),
          if (e != null) ...[
            _label('Kind'),
            _wrap([
              for (final s in MedicineSystem.values)
                _chip(
                  'medicine_system_${s.name}',
                  s.label,
                  () => _change('system', (x) => x.withSystem(s)),
                  on: e.system == s,
                  icon: s.icon,
                ),
            ]),
            _label('Form'),
            _wrap([
              for (final f in {...e.system.forms, e.form})
                _chip(
                  'medicine_form_$f',
                  _cap(f),
                  () => _change('form', (x) => x.withForm(f)),
                  on: e.form == f,
                ),
            ]),
            _label('Notes'),
            _OwnField(
              key: const ValueKey('medicine_note'),
              value: e.note,
              hint: 'e.g. with warm water',
              maxLength: 1900,
              onChanged: (v) => _change('note', (x) => x.copyWith(note: v)),
            ),
            _label('What it helps with'),
            _OwnField(
              key: const ValueKey('medicine_purpose'),
              value: e.purpose,
              hint: 'As your doctor explained it',
              maxLength: 1000,
              onChanged: (v) =>
                  _change('purpose', (x) => x.copyWith(purpose: v)),
            ),
            if (!_editing) ...[
              _label('How many you have'),
              _OwnField(
                key: const ValueKey('medicine_stock'),
                value: _stock,
                hint: e.form == 'syrup' ? 'e.g. 100 (ml)' : 'e.g. 15',
                maxLength: 6,
                number: true,
                onChanged: (v) => setState(() => _stock = v),
              ),
            ],
          ],
          _label('Starts'),
          Align(
            alignment: Alignment.centerLeft,
            child: _chip(
              'medicine_start',
              DateFormat('EEE d MMM y').format(_start),
              () async {
                final date = await showAscentDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(_now.year + 20, 12, 31),
                );
                if (date != null && mounted) setState(() => _start = date);
              },
              icon: AppIcons.event,
            ),
          ),
        ],
      ],
    );
  }
}

/// A field that shows [value] until it is typed in, and follows it when it
/// changes from outside (a chip, another medicine picked).
class _OwnField extends StatefulWidget {
  const _OwnField({
    super.key,
    required this.value,
    required this.hint,
    required this.maxLength,
    required this.onChanged,
    this.number = false,
  });
  final String value, hint;
  final int maxLength;
  final bool number;
  final ValueChanged<String> onChanged;

  @override
  State<_OwnField> createState() => _OwnFieldState();
}

class _OwnFieldState extends State<_OwnField> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_OwnField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _c.text) {
      _c.text = widget.value;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppTextField(
    controller: _c,
    hintText: widget.hint,
    keyboardType: widget.number ? TextInputType.number : null,
    textCapitalization: TextCapitalization.sentences,
    inputFormatters: [
      LengthLimitingTextInputFormatter(widget.maxLength),
      if (widget.number) FilteringTextInputFormatter.digitsOnly,
    ],
    onChanged: widget.onChanged,
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.hint});
  final String title, hint;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AscentDialog(
    title: widget.title,
    contentWidget: AppTextField(
      key: const ValueKey('medicine_person_name'),
      controller: _c,
      autofocus: true,
      hintText: widget.hint,
      textCapitalization: TextCapitalization.words,
      onChanged: (_) => setState(() {}),
      onSubmitted: (v) {
        if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
      },
    ),
    actions: [
      Wrap(
        alignment: WrapAlignment.end,
        spacing: AppSpace.s8,
        children: [
          AscentButton.secondary(
            label: 'Cancel',
            onPressed: () => Navigator.pop(context),
          ),
          AscentButton.tonal(
            key: const ValueKey('medicine_person_save'),
            label: 'Add',
            compact: true,
            onPressed: _c.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, _c.text.trim()),
          ),
        ],
      ),
    ],
  );
}
