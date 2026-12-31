import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/care_vitals.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// Opens the clean, chip-free form to add or edit a Care vital reading.
Future<void> showCareVitalSheet(
  BuildContext context, {
  CareVitalEntry? editing,
  VitalKind? initialKind,
  List<CarePlan> plans = const [],
}) => showAscentSheet<void>(
  context: context,
  builder: (_) =>
      _CareVitalSheet(editing: editing, initialKind: initialKind, plans: plans),
);

/// Opens the pharmacy refill list + doctor summary sheet with Copy & Share.
Future<void> showCareRefillAndSummarySheet(
  BuildContext context, {
  required List<Medicine> medicines,
  required Map<int, String> planTitles,
  required List<CareVitalEntry> vitals,
  bool startOnDoctor = false,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => _RefillSummarySheet(
    medicines: medicines,
    planTitles: planTitles,
    vitals: vitals,
    startOnDoctor: startOnDoctor,
  ),
);

/// Opens the full recent vitals log sheet with edit/delete + Undo.
Future<void> showCareVitalsHistorySheet(
  BuildContext context, {
  required List<CarePlan> plans,
}) => showAscentSheet<void>(
  context: context,
  builder: (_) => _VitalsHistorySheet(plans: plans),
);

class _CareVitalSheet extends ConsumerStatefulWidget {
  const _CareVitalSheet({
    this.editing,
    this.initialKind,
    this.plans = const [],
  });

  final CareVitalEntry? editing;
  final VitalKind? initialKind;
  final List<CarePlan> plans;

  @override
  ConsumerState<_CareVitalSheet> createState() => _CareVitalSheetState();
}

class _CareVitalSheetState extends ConsumerState<_CareVitalSheet> {
  late VitalKind _kind =
      widget.editing?.kind ?? widget.initialKind ?? VitalKind.bloodPressure;
  late String _contextLabel =
      widget.editing?.contextLabel ?? _kind.contextOptions.first;
  late DateTime _recordedAt = widget.editing?.recordedAt ?? DateTime.now();
  late int? _planId = widget.editing?.planId;

  late final _primary = TextEditingController(
    text: widget.editing == null ? '' : _fmtNum(widget.editing!.value),
  );
  late final _secondary = TextEditingController(
    text: widget.editing?.secondaryValue == null
        ? ''
        : _fmtNum(widget.editing!.secondaryValue!),
  );
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  String? _error;
  bool _saving = false;

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  void dispose() {
    _primary.dispose();
    _secondary.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickKind() async {
    final picked = await showAscentActionMenu<VitalKind>(
      context: context,
      title: 'Reading type',
      actions: [
        for (final k in VitalKind.values)
          AscentAction(k, '${k.label} (${k.unit})', _vitalIcon(k)),
      ],
    );
    if (picked == null || picked == _kind) return;
    setState(() {
      _kind = picked;
      _contextLabel = picked.contextOptions.first;
      _error = null;
      if (!picked.needsPair) _secondary.clear();
    });
  }

  Future<void> _pickContext() async {
    final picked = await showAscentActionMenu<String>(
      context: context,
      title: 'When',
      actions: [
        for (final opt in _kind.contextOptions)
          AscentAction(opt, opt, AppIcons.schedule),
      ],
    );
    if (picked == null) return;
    setState(() => _contextLabel = picked);
  }

  Future<void> _pickPlan() async {
    if (widget.plans.isEmpty) return;
    final picked = await showAscentActionMenu<int>(
      context: context,
      title: 'Link care plan',
      actions: [
        const AscentAction(-1, 'None (General)', AppIcons.removeCircleOutline),
        for (final p in widget.plans)
          AscentAction(p.id, p.title, AppIcons.medicalServices),
      ],
    );
    if (picked == null) return;
    setState(() => _planId = picked < 0 ? null : picked);
  }

  Future<void> _pickDate() async {
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _recordedAt,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _recordedAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _recordedAt.hour,
        _recordedAt.minute,
      );
    });
  }

  Future<void> _save() async {
    final err = validateVitalInput(
      kind: _kind,
      primaryText: _primary.text,
      secondaryText: _secondary.text,
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final v = double.parse(_primary.text.trim());
    final v2 = _kind.needsPair ? double.parse(_secondary.text.trim()) : null;
    final notifier = ref.read(careVitalsProvider.notifier);
    if (widget.editing != null) {
      await notifier.update(
        widget.editing!.copyWith(
          kind: _kind,
          value: v,
          secondaryValue: v2,
          clearSecondary: v2 == null,
          contextLabel: _contextLabel,
          note: _note.text.trim(),
          planId: _planId,
          clearPlanId: _planId == null,
          recordedAt: _recordedAt,
        ),
      );
    } else {
      await notifier.add(
        kind: _kind,
        value: v,
        secondaryValue: v2,
        contextLabel: _contextLabel,
        note: _note.text.trim(),
        planId: _planId,
        recordedAt: _recordedAt,
      );
    }
    AscentHaptics.selectionClick();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final e = widget.editing;
    if (e == null) return;
    final ok =
        await AscentDialog.confirm(
          context: context,
          title: 'Delete reading?',
          content: 'Remove ${e.kind.label} (${e.displayValue}) from your log.',
          confirmLabel: 'Delete',
          isDestructive: true,
        ) ??
        false;
    if (!ok || !mounted) return;
    final removed = await ref.read(careVitalsProvider.notifier).delete(e.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (removed != null) {
      AscentSnackBar.undo(
        context,
        message: 'Reading deleted.',
        onUndo: () => ref.read(careVitalsProvider.notifier).restore(removed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final planName = _planId == null
        ? 'None'
        : widget.plans
                  .where((p) => p.id == _planId)
                  .map((p) => p.title)
                  .firstOrNull ??
              'None';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        MediaQuery.viewInsetsOf(context).bottom + AppSpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.editing == null ? 'Log reading' : 'Edit reading',
            style: AscentTextStyles.cardTitle.copyWith(
              color: t.label,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          Container(
            decoration: BoxDecoration(
              color: t.recessed.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.separator),
            ),
            child: Column(
              children: [
                _SelectorRow(
                  label: 'Type',
                  value: _kind.label,
                  onTap: _pickKind,
                ),
                Divider(height: 1, color: t.separator),
                _SelectorRow(
                  label: 'When',
                  value: _contextLabel,
                  onTap: _pickContext,
                ),
                Divider(height: 1, color: t.separator),
                _SelectorRow(
                  label: 'Date',
                  value: DateFormat('d MMM yyyy').format(_recordedAt),
                  onTap: _pickDate,
                ),
                if (widget.plans.isNotEmpty) ...[
                  Divider(height: 1, color: t.separator),
                  _SelectorRow(
                    label: 'Care plan',
                    value: planName,
                    onTap: _pickPlan,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          if (_kind.needsPair)
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: AppTextField(
                    key: const ValueKey('vital_primary_input'),
                    controller: _primary,
                    autofocus: widget.editing == null,
                    labelText: 'Systolic',
                    hintText: '120',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ),
                Expanded(
                  child: AppTextField(
                    key: const ValueKey('vital_secondary_input'),
                    controller: _secondary,
                    labelText: 'Diastolic',
                    hintText: '80',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ),
              ],
            )
          else
            AppTextField(
              key: const ValueKey('vital_primary_input'),
              controller: _primary,
              autofocus: widget.editing == null,
              labelText: '${_kind.label} (${_kind.unit})',
              hintText: switch (_kind) {
                VitalKind.bloodSugar => 'e.g. 96',
                VitalKind.pulse => 'e.g. 72',
                VitalKind.weight => 'e.g. 68.5',
                VitalKind.spo2 => 'e.g. 98',
                VitalKind.bloodPressure => '120',
              },
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ],
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            controller: _note,
            labelText: 'Note (optional)',
            hintText: 'e.g. Felt slightly dizzy',
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            key: const ValueKey('vital_save_btn'),
            label: widget.editing == null ? 'Save reading' : 'Save changes',
            expanded: true,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
          if (widget.editing != null) ...[
            const SizedBox(height: AppSpace.s8),
            AscentButton.outlined(
              key: const ValueKey('vital_delete_btn'),
              label: 'Delete reading',
              expanded: true,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }
}

class _RefillSummarySheet extends StatefulWidget {
  const _RefillSummarySheet({
    required this.medicines,
    required this.planTitles,
    required this.vitals,
    required this.startOnDoctor,
  });

  final List<Medicine> medicines;
  final Map<int, String> planTitles;
  final List<CareVitalEntry> vitals;
  final bool startOnDoctor;

  @override
  State<_RefillSummarySheet> createState() => _RefillSummarySheetState();
}

class _RefillSummarySheetState extends State<_RefillSummarySheet> {
  late bool _doctorMode = widget.startOnDoctor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final text = _doctorMode
        ? doctorSummaryText(
            medicines: widget.medicines,
            planTitles: widget.planTitles,
            vitals: widget.vitals,
            now: now,
          )
        : pharmacyBuyListText(
            medicines: widget.medicines,
            planTitles: widget.planTitles,
            now: now,
          );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _doctorMode ? 'Doctor summary' : 'Pharmacy refill list',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _doctorMode = !_doctorMode),
                child: Text(_doctorMode ? 'Refill list' : 'Doctor view'),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.recessed.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.separator),
            ),
            child: SelectableText(
              text,
              style: AscentTextStyles.body.copyWith(
                color: t.label,
                height: 1.45,
                fontSize: 13.5,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s14),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: AscentButton.secondary(
                  label: 'Copy',
                  icon: AppIcons.copy,
                  compact: true,
                  expanded: true,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    AscentHaptics.selectionClick();
                    if (!context.mounted) return;
                    AscentSnackBar.show(
                      context,
                      message: 'Copied to clipboard.',
                    );
                  },
                ),
              ),
              Expanded(
                child: AscentButton.primary(
                  label: 'Share',
                  icon: AppIcons.share,
                  compact: true,
                  expanded: true,
                  onPressed: () => showShareMenu(
                    context,
                    text,
                    subject: _doctorMode
                        ? 'Health summary'
                        : 'Pharmacy refill list',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VitalsHistorySheet extends ConsumerWidget {
  const _VitalsHistorySheet({required this.plans});
  final List<CarePlan> plans;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final entries = ref.watch(careVitalsProvider);
    final planMap = {for (final p in plans) p.id: p.title};
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Vitals log',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              AscentButton.primary(
                label: 'Log',
                icon: AppIcons.add,
                compact: true,
                onPressed: () => showCareVitalSheet(context, plans: plans),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No readings logged yet. Tap Log to track BP, sugar, pulse or weight.',
                style: AscentTextStyles.body.copyWith(color: t.labelSecondary),
              ),
            )
          else
            for (final e in entries.take(30)) ...[
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () =>
                    showCareVitalSheet(context, editing: e, plans: plans),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 6,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _vitalIcon(e.kind),
                        size: 18,
                        color: _zoneColor(t, e.zone),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.kind.label,
                              style: AscentTextStyles.body.copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              [
                                if (e.contextLabel.isNotEmpty) e.contextLabel,
                                if (e.planId != null &&
                                    planMap.containsKey(e.planId))
                                  planMap[e.planId]!,
                                DateFormat(
                                  'd MMM · h:mm a',
                                ).format(e.recordedAt),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        e.shortValue,
                        style: AscentTextStyles.body.copyWith(
                          color: _zoneColor(t, e.zone),
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: t.separator.withValues(alpha: 0.65)),
            ],
        ],
      ),
    );
  }
}

class _SelectorRow extends StatelessWidget {
  const _SelectorRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.body.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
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
    );
  }
}

IconData _vitalIcon(VitalKind k) => switch (k) {
  VitalKind.bloodPressure => AppIcons.favoriteOutline,
  VitalKind.bloodSugar => AppIcons.waterDrop,
  VitalKind.pulse => AppIcons.insights,
  VitalKind.weight => AppIcons.fitnessCenter,
  VitalKind.spo2 => AppIcons.air,
};

Color _zoneColor(AscentTokens t, VitalZone zone) => switch (zone) {
  VitalZone.typical => t.success,
  VitalZone.high => t.warning,
  VitalZone.low => t.action,
};
