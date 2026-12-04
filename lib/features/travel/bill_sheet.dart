import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_split.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/step_flow.dart';
import 'travel_ui.dart';

/// Adds a bill in a few short steps: how much and what for, how to split
/// it (with every person's share shown live), then a check. Only the
/// amount is needed; the rest has smart defaults.
Future<void> showBillSheet(
  BuildContext context, {
  String? tripId,
  String? visitId,
  String title = '',
}) => Navigator.of(context, rootNavigator: true).push<void>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => BillSheet(tripId: tripId, visitId: visitId, title: title),
  ),
);

double? _money(String s) =>
    double.tryParse(s.replaceAll(RegExp(r'[₹,\s]'), ''));

class BillSheet extends ConsumerStatefulWidget {
  const BillSheet({super.key, this.tripId, this.visitId, this.title = ''});
  final String? tripId, visitId;
  final String title;

  @override
  ConsumerState<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends ConsumerState<BillSheet> {
  final _amount = TextEditingController();
  late final TextEditingController _title;
  final _veg = TextEditingController();
  final _custom = <String, TextEditingController>{};
  BillCategory? _category;
  bool _categoryPicked = false;
  String? _paidBy;
  Set<String>? _shared;
  SplitMode? _mode;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.title);
    _category = guessBillCategory(widget.title);
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _veg.dispose();
    for (final c in _custom.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _customFor(String id) =>
      _custom.putIfAbsent(id, TextEditingController.new);

  double? get _value => _money(_amount.text);

  List<TripPersonRow> _sharers(TripView trip) {
    final ids =
        _shared ??
        (widget.visitId == null ? trip.people : trip.peopleAt(widget.visitId!))
            .map((p) => p.id)
            .toSet();
    return trip.people.where((p) => ids.contains(p.id)).toList();
  }

  SplitMode _modeFor(TripView trip) =>
      _mode ?? defaultSplitMode(_category, trip.splitPeople(_sharers(trip)));

  /// Every sharer's part, or the reason it can't be split yet.
  (Map<String, double>?, String?) _preview(TripView trip) {
    final amount = _value;
    if (amount == null || amount <= 0) return (null, 'Enter the amount first.');
    final who = _sharers(trip);
    if (who.isEmpty) return (null, 'Choose who shares this bill.');
    try {
      return (
        computeSplit(
          amount: amount,
          people: trip.splitPeople(who),
          mode: _modeFor(trip),
          vegPart: _money(_veg.text),
          custom: {
            for (final e in _custom.entries)
              if (_money(e.value.text) != null) e.key: _money(e.value.text)!,
          },
          tripNights: trip.nights,
        ),
        null,
      );
    } on ArgumentError catch (e) {
      return (null, '${e.message}');
    }
  }

  Future<void> _save(TripView? trip) async {
    final amount = _value;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter how much it was, e.g. 1200.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final travel = ref.read(travelServiceProvider);
    try {
      final id = await travel.addBill(
        tripId: widget.tripId,
        visitId: widget.visitId,
        title: _title.text.trim().isEmpty
            ? (_category?.label ?? 'Bill')
            : _title.text,
        amount: amount,
        category: _category,
        paidBy: _paidBy ?? trip?.me?.id,
        sharedWith: trip == null
            ? null
            : _sharers(trip).map((p) => p.id).toList(),
        splitMode: trip == null ? null : _modeFor(trip),
        vegPart: _money(_veg.text),
        custom: {
          for (final e in _custom.entries)
            if (_money(e.value.text) != null) e.key: _money(e.value.text)!,
        },
      );
      HapticFeedback.lightImpact();
      if (widget.visitId != null) await travel.settleVisit(widget.visitId!);
      if (!mounted) return;
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (root.mounted) {
        AscentSnackBar.undo(
          root,
          message: 'Bill added: ${rupees(amount)}',
          onUndo: () => travel.deleteBill(id),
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
    final trip = widget.tripId == null
        ? null
        : ref.watch(tripProvider(widget.tripId!)).value;
    final group = trip != null && trip.people.length > 1;
    final amountOk = (_value ?? 0) > 0;

    final whatStep = FlowStep(
      title: 'How much, and for what?',
      hint: group
          ? 'You paid and it’s shared fairly, unless you change it.'
          : null,
      canContinue: amountOk,
      builder: (_) => _WhatStep(
        amount: _amount,
        title: _title,
        category: _category,
        error: _error,
        people: trip?.people ?? const [],
        paidBy: _paidBy ?? trip?.me?.id,
        onAmount: () => setState(() => _error = null),
        onTitle: () => setState(() {
          if (!_categoryPicked) _category = guessBillCategory(_title.text);
        }),
        onCategory: (c) => setState(() {
          _category = c;
          _categoryPicked = true;
          _mode = null;
        }),
        onPayer: (id) => setState(() => _paidBy = id),
      ),
    );

    final steps = <FlowStep>[
      whatStep,
      if (group) ...[
        FlowStep(
          title: 'How should it be split?',
          hint: 'Each person’s share updates as you choose.',
          canContinue: _preview(trip).$1 != null,
          builder: (_) => _SplitStep(
            trip: trip,
            sharers: _sharers(trip),
            mode: _modeFor(trip),
            veg: _veg,
            customFor: _customFor,
            preview: _preview(trip),
            onShare: (id) => setState(() {
              final next = _sharers(trip).map((p) => p.id).toSet();
              if (!next.remove(id)) next.add(id);
              _shared = next;
            }),
            onMode: (m) => setState(() => _mode = m),
            onChanged: () => setState(() {}),
          ),
        ),
        FlowStep(
          title: 'Check and save',
          canContinue: _preview(trip).$1 != null,
          builder: (_) => _CheckStep(
            trip: trip,
            title: _title.text.trim().isEmpty
                ? (_category?.label ?? 'Bill')
                : _title.text.trim(),
            amount: _value ?? 0,
            category: _category,
            payer: trip.nameOf(_paidBy ?? trip.me?.id),
            mode: _modeFor(trip),
            parts: _preview(trip).$1 ?? const {},
            error: _error,
          ),
        ),
      ],
    ];

    return Scaffold(
      backgroundColor: t.canvas,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: StepFlow(
          title: 'Add bill',
          color: t.money,
          busy: _saving,
          finishLabel: 'Save bill',
          onFinish: () => _save(trip),
          steps: steps,
        ),
      ),
    );
  }
}

class _WhatStep extends StatelessWidget {
  const _WhatStep({
    required this.amount,
    required this.title,
    required this.category,
    required this.error,
    required this.people,
    required this.paidBy,
    required this.onAmount,
    required this.onTitle,
    required this.onCategory,
    required this.onPayer,
  });
  final TextEditingController amount, title;
  final BillCategory? category;
  final String? error;
  final List<TripPersonRow> people;
  final String? paidBy;
  final VoidCallback onAmount, onTitle;
  final ValueChanged<BillCategory> onCategory;
  final ValueChanged<String> onPayer;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = context.glass.isDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: const ValueKey('bill_amount'),
          controller: amount,
          autofocus: true,
          hintText: '₹ e.g. 1200',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          style: AscentTextStyles.tabular(
            AscentTextStyles.pageTitle,
          ).copyWith(color: t.label),
          onChanged: (_) => onAmount(),
        ),
        const SizedBox(height: AppSpace.s12),
        AppTextField(
          key: const ValueKey('bill_title'),
          controller: title,
          hintText: 'What for? e.g. Dinner',
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => onTitle(),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpace.s8),
          Text(error!, style: AscentTextStyles.meta.copyWith(color: t.danger)),
        ],
        const SizedBox(height: AppSpace.s20),
        Text(
          'Category',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Wrap(
          spacing: AppSpace.s8,
          runSpacing: AppSpace.s8,
          children: [
            for (final c in BillCategory.values)
              AppChip(
                key: ValueKey('bill_category_${c.name}'),
                label: c.label,
                icon: billIcon(c.name),
                iconColor: KindTints.of(c.name, dark: dark),
                isSelected: category == c,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onCategory(c);
                },
              ),
          ],
        ),
        if (people.length > 1) ...[
          const SizedBox(height: AppSpace.s20),
          Text(
            'Who paid?',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final p in people)
                AppChip(
                  key: ValueKey('bill_payer_${p.name}'),
                  label: p.name,
                  isSelected: paidBy == p.id,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onPayer(p.id);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SplitStep extends StatelessWidget {
  const _SplitStep({
    required this.trip,
    required this.sharers,
    required this.mode,
    required this.veg,
    required this.customFor,
    required this.preview,
    required this.onShare,
    required this.onMode,
    required this.onChanged,
  });
  final TripView trip;
  final List<TripPersonRow> sharers;
  final SplitMode mode;
  final TextEditingController veg;
  final TextEditingController Function(String id) customFor;
  final (Map<String, double>?, String?) preview;
  final ValueChanged<String> onShare;
  final ValueChanged<SplitMode> onMode;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final split = trip.splitPeople(sharers);
    final modes = [
      SplitMode.equal,
      if (split.any((p) => p.vegOnly) && split.any((p) => !p.vegOnly))
        SplitMode.diet,
      if (split.any((p) => p.drinks)) SplitMode.drinks,
      if (trip.nights != null) SplitMode.nights,
      SplitMode.custom,
    ];
    final ids = sharers.map((p) => p.id).toSet();
    final parts = preview.$1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Shared by',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Wrap(
          spacing: AppSpace.s8,
          runSpacing: AppSpace.s8,
          children: [
            for (final p in trip.people)
              AppChip(
                key: ValueKey('bill_share_${p.name}'),
                label: p.name,
                icon: ids.contains(p.id) ? AppIcons.check : null,
                isSelected: ids.contains(p.id),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onShare(p.id);
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpace.s20),
        Text(
          'Split',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Wrap(
          spacing: AppSpace.s8,
          runSpacing: AppSpace.s8,
          children: [
            for (final m in modes)
              AppChip(
                key: ValueKey('bill_mode_${m.name}'),
                label: m.label,
                isSelected: mode == m,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onMode(m);
                },
              ),
          ],
        ),
        if (mode == SplitMode.diet) ...[
          const SizedBox(height: AppSpace.s16),
          AppTextField(
            key: const ValueKey('bill_veg_part'),
            controller: veg,
            hintText: '₹ veg part, e.g. 600',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 4),
          Text(
            'Everyone shares the veg part; only non-veg eaters share the rest.',
            style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
          ),
        ],
        const SizedBox(height: AppSpace.s20),
        Text(
          'Each person pays',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.separator),
          ),
          child: Column(
            children: [
              for (final p in sharers)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            p.name,
                            if (Diet.from(p.diet) case final d?) d.label,
                            if (p.drinks) 'drinks',
                          ].join(' · '),
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                      ),
                      if (mode == SplitMode.custom)
                        SizedBox(
                          width: 110,
                          child: AppTextField(
                            key: ValueKey('bill_custom_${p.name}'),
                            controller: customFor(p.id),
                            hintText: parts == null
                                ? '₹'
                                : rupees(parts[p.id] ?? 0),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => onChanged(),
                          ),
                        )
                      else
                        Text(
                          parts == null ? '–' : rupees(parts[p.id] ?? 0),
                          key: ValueKey('bill_part_${p.name}'),
                          style: AscentTextStyles.value.copyWith(
                            color: t.label,
                            fontSize: 16,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (preview.$2 != null) ...[
          const SizedBox(height: AppSpace.s8),
          Text(
            preview.$2!,
            style: AscentTextStyles.meta.copyWith(color: t.danger),
          ),
        ],
      ],
    );
  }
}

class _CheckStep extends StatelessWidget {
  const _CheckStep({
    required this.trip,
    required this.title,
    required this.amount,
    required this.category,
    required this.payer,
    required this.mode,
    required this.parts,
    required this.error,
  });
  final TripView trip;
  final String title, payer;
  final double amount;
  final BillCategory? category;
  final SplitMode mode;
  final Map<String, double> parts;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconTile(
                icon: billIcon(category?.name),
                tint: KindTints.of(category?.name, dark: context.glass.isDark),
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    Text(
                      'Paid by $payer · ${mode.label.toLowerCase()}',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                rupees(amount),
                key: const ValueKey('bill_check_total'),
                style: AscentTextStyles.value.copyWith(color: t.label),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final e in parts.entries)
            if (e.value > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        trip.nameOf(e.key),
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                    ),
                    Text(
                      rupees(e.value),
                      style: AscentTextStyles.row.copyWith(color: t.label),
                    ),
                  ],
                ),
              ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
        ],
      ),
    );
  }
}
