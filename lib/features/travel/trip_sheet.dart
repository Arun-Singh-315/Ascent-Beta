import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_split.dart';
import '../../core/validation/input_validators.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/step_flow.dart';
import 'travel_ui.dart';

/// New trip (or edit when [editing] is set), one question at a time:
/// where and when, who's coming (with food and drinks, so bills split
/// fairly), an optional budget, then a check. Only the name is needed.
Future<void> showTripSheet(
  BuildContext context, {
  TripView? editing,
  int initialStep = 0,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TripSheet(editing: editing, initialStep: initialStep),
  ),
);

/// A person in the form: an existing one (with [id]) or a new one.
class _Person {
  _Person(this.name, {this.id, this.diet = Diet.nonveg, this.drinks = false});
  final String? id;
  String name;
  Diet diet;
  bool drinks;
}

class TripSheet extends ConsumerStatefulWidget {
  const TripSheet({super.key, this.editing, this.initialStep = 0});
  final TripView? editing;

  /// Open on a later step (1: Who's coming).
  final int initialStep;

  @override
  ConsumerState<TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends ConsumerState<TripSheet> {
  late final TextEditingController _name;
  final _person = TextEditingController();
  final _budget = TextEditingController();
  late final List<_Person> _people;
  DateTime? _start;
  int? _days;
  String? _error;
  bool _saving = false;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    final now = DateTime.now();
    _name = TextEditingController(text: e?.trip.name ?? '');
    _start = e == null
        ? DateTime(now.year, now.month, now.day)
        : e.trip.startDay;
    final end = e?.trip.endDay;
    _days = e == null
        ? 3
        : (end == null || _start == null)
        ? null
        : end.difference(_start!).inDays + 1;
    if (e?.trip.budget case final b?) _budget.text = b.round().toString();
    _people = e == null
        ? [_Person('You')]
        : [
            for (final p in e.people)
              _Person(
                p.isMe ? 'You' : p.name,
                id: p.id,
                diet: Diet.from(p.diet) ?? Diet.nonveg,
                drinks: p.drinks,
              ),
          ];
  }

  @override
  void dispose() {
    _name.dispose();
    _person.dispose();
    _budget.dispose();
    super.dispose();
  }

  void _addPeople() {
    final n = _person.text.trim();
    if (n.isEmpty) return;
    AscentHaptics.selectionClick();
    setState(() {
      for (final part in n.split(',')) {
        if (part.trim().isNotEmpty) _people.add(_Person(part.trim()));
      }
      _person.clear();
    });
  }

  DateTime? get _end => (_days == null || _start == null)
      ? null
      : _start!.add(Duration(days: _days! - 1));

  double? get _budgetValue {
    final v = double.tryParse(_budget.text.replaceAll(RegExp(r'[₹,\s]'), ''));
    return v == null || v <= 0 ? null : v;
  }

  Future<void> _save() async {
    _addPeople();
    final nameErr = validateTitle(_name.text, field: 'Trip name');
    if (nameErr != null) {
      setState(() => _error = nameErr);
      return;
    }
    final budgetErr = validateAmount(
      _budget.text,
      field: 'Budget',
      min: 1,
      max: 100000000,
      required: false,
    );
    if (budgetErr != null) {
      setState(() => _error = budgetErr);
      return;
    }
    final dateErr = validateDateRange(_start, _end);
    if (dateErr != null) {
      setState(() => _error = dateErr);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final travel = ref.read(travelServiceProvider);
    try {
      if (_isEdit) {
        final id = widget.editing!.id;
        await travel.editTrip(
          id,
          name: _name.text,
          start: Value(_start),
          end: Value(_end),
          budget: Value(_budgetValue),
        );
        for (final p in _people) {
          if (p.id == null) {
            await travel.addPerson(id, p.name, diet: p.diet, drinks: p.drinks);
          } else {
            await travel.editPerson(
              p.id!,
              diet: Value(p.diet),
              drinks: p.drinks,
            );
          }
        }
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final me = _people.first;
      final id = await travel.createTrip(
        name: _name.text,
        start: _start,
        end: _end,
        me: PersonDraft('You', diet: me.diet, drinks: me.drinks),
        party: [
          for (final p in _people.skip(1))
            PersonDraft(p.name, diet: p.diet, drinks: p.drinks),
        ],
        budget: _budgetValue,
      );
      AscentHaptics.lightImpact();
      if (!mounted) return;
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (root.mounted) {
        root.open('/travel/trip?id=$id');
        AscentSnackBar.undo(
          root,
          message: 'Trip started. Tap I’m here wherever you go.',
          onUndo: () => travel.deleteTrip(id),
        );
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final f = DateFormat('EEE d MMM');
    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: StepFlow(
          title: _isEdit ? 'Edit trip' : 'New trip',
          color: travelTint(context),
          busy: _saving,
          finishLabel: _isEdit ? 'Save changes' : 'Start trip',
          initialStep: widget.initialStep,
          onFinish: _save,
          steps: [
            FlowStep(
              title: 'Where are you going?',
              hint: 'A name and roughly when. Dates can change later.',
              canContinue: _name.text.trim().isNotEmpty,
              builder: (_) => _WhereStep(
                name: _name,
                start: _start,
                days: _days,
                onName: () => setState(() => _error = null),
                onStart: (d) => setState(() => _start = d),
                onDays: (d) => setState(() => _days = d),
              ),
            ),
            FlowStep(
              title: 'Who’s coming?',
              hint: 'Food and drinks help split bills fairly.',
              builder: (_) => _PeopleStep(
                people: _people,
                input: _person,
                onAdd: _addPeople,
                onChanged: () => setState(() {}),
              ),
            ),
            FlowStep(
              title: 'Any budget?',
              hint: 'Optional. Ascent shows how you’re pacing.',
              builder: (_) => _BudgetStep(
                budget: _budget,
                onChanged: () => setState(() {}),
              ),
            ),
            FlowStep(
              title: _isEdit ? 'Looks right?' : 'Ready to go',
              builder: (_) => _ReadyStep(
                lines: [
                  (AppIcons.luggage, _name.text.trim()),
                  (
                    AppIcons.dateRange,
                    _start == null
                        ? 'Dates flexible'
                        : _end == null
                        ? 'From ${f.format(_start!)}'
                        : '${f.format(_start!)} – ${f.format(_end!)}'
                              ' · $_days ${_days == 1 ? 'day' : 'days'}',
                  ),
                  (
                    AppIcons.groups,
                    _people.length == 1
                        ? 'Just you'
                        : _people.map((p) => p.name).join(', '),
                  ),
                  if (_budgetValue != null)
                    (AppIcons.accountBalanceWallet, rupees(_budgetValue)),
                ],
                error: _error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhereStep extends StatelessWidget {
  const _WhereStep({
    required this.name,
    required this.start,
    required this.days,
    required this.onName,
    required this.onStart,
    required this.onDays,
  });
  final TextEditingController name;
  final DateTime? start;
  final int? days;
  final VoidCallback onName;
  final ValueChanged<DateTime> onStart;
  final ValueChanged<int?> onDays;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: const ValueKey('trip_name'),
          controller: name,
          autofocus: true,
          hintText: 'e.g. Goa with college friends',
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => onName(),
        ),
        const SizedBox(height: AppSpace.s20),
        Text(
          'Starts',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Align(
          alignment: Alignment.centerLeft,
          child: AscentButton.tonal(
            key: const ValueKey('trip_start'),
            label: start == null
                ? 'Flexible · pick date'
                : DateFormat('EEE d MMM').format(start!),
            icon: AppIcons.event,
            compact: true,
            onPressed: () async {
              final now = DateTime.now();
              final d = await showAscentDatePicker(
                context: context,
                initialDate: start ?? now,
                firstDate: DateTime(now.year - 5),
                lastDate: DateTime(now.year + 3),
                helpText: 'Trip starts',
              );
              if (d != null) onStart(d);
            },
          ),
        ),
        const SizedBox(height: AppSpace.s20),
        Text(
          'How long?',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Wrap(
          spacing: AppSpace.s8,
          runSpacing: AppSpace.s8,
          children: [
            for (final (d, label) in [
              (1, '1 day'),
              (2, 'Weekend'),
              (3, '3 days'),
              (5, '5 days'),
              (7, 'A week'),
              (null, 'Not sure'),
            ])
              AppChip(
                key: ValueKey('trip_days_${d ?? 'open'}'),
                label: label,
                isSelected: days == d,
                onTap: () {
                  AscentHaptics.selectionClick();
                  onDays(d);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _PeopleStep extends StatelessWidget {
  const _PeopleStep({
    required this.people,
    required this.input,
    required this.onAdd,
    required this.onChanged,
  });
  final List<_Person> people;
  final TextEditingController input;
  final VoidCallback onAdd, onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppTextField(
                key: const ValueKey('trip_person'),
                controller: input,
                hintText: 'Add names, e.g. Ravi, Neha',
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => onAdd(),
              ),
            ),
            const SizedBox(width: 8),
            AscentButton.primary(
              key: const ValueKey('trip_person_add'),
              label: 'Add',
              icon: AppIcons.add,
              compact: true,
              onPressed: onAdd,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s16),
        for (final (i, p) in people.indexed)
          Container(
            key: ValueKey('trip_person_row_${p.name}'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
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
                        p.name,
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                    ),
                    if (i > 0 && p.id == null)
                      AscentButton.icon(
                        key: ValueKey('trip_person_remove_${p.name}'),
                        icon: AppIcons.close,
                        tooltip: 'Remove ${p.name}',
                        onPressed: () {
                          people.removeAt(i);
                          onChanged();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in Diet.values)
                      AppChip(
                        key: ValueKey('trip_diet_${p.name}_${d.name}'),
                        label: d.label,
                        isSelected: p.diet == d,
                        onTap: () {
                          AscentHaptics.selectionClick();
                          p.diet = d;
                          onChanged();
                        },
                      ),
                    AppChip(
                      key: ValueKey('trip_drinks_${p.name}'),
                      label: 'Drinks',
                      icon: AppIcons.localDrink,
                      isSelected: p.drinks,
                      onTap: () {
                        AscentHaptics.selectionClick();
                        p.drinks = !p.drinks;
                        onChanged();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BudgetStep extends StatelessWidget {
  const _BudgetStep({required this.budget, required this.onChanged});
  final TextEditingController budget;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppTextField(
        key: const ValueKey('trip_budget'),
        controller: budget,
        hintText: '₹ e.g. 30000',
        keyboardType: TextInputType.number,
        onChanged: (_) => onChanged(),
      ),
      const SizedBox(height: AppSpace.s12),
      Wrap(
        spacing: AppSpace.s8,
        runSpacing: AppSpace.s8,
        children: [
          for (final v in [10000, 25000, 50000, 100000])
            AppChip(
              key: ValueKey('trip_budget_$v'),
              label: rupees(v.toDouble()),
              isSelected: budget.text == '$v',
              onTap: () {
                AscentHaptics.selectionClick();
                budget.text = '$v';
                onChanged();
              },
            ),
          AppChip(
            key: const ValueKey('trip_budget_none'),
            label: 'No budget',
            isSelected: budget.text.trim().isEmpty,
            onTap: () {
              budget.clear();
              onChanged();
            },
          ),
        ],
      ),
    ],
  );
}

class _ReadyStep extends StatelessWidget {
  const _ReadyStep({required this.lines, this.error});
  final List<(IconData, String)> lines;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: t.separator),
          ),
          child: Column(
            children: [
              for (final (icon, text) in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 20, color: travelTint(context)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          text,
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpace.s8),
          Text(error!, style: AscentTextStyles.meta.copyWith(color: t.danger)),
        ],
      ],
    );
  }
}
