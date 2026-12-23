import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_summary.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import 'medicine_detail_screen.dart';

Future<void> openMedicineSummary(
  BuildContext context, {
  int? focusMedicineId,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => MedicineSummaryScreen(focusMedicineId: focusMedicineId),
  ),
);

/// Clear day-by-day summary showing how many days each medicine was taken,
/// skipped or missed — with quick Pause / Play toggles and 1-tap share.
class MedicineSummaryScreen extends ConsumerStatefulWidget {
  const MedicineSummaryScreen({super.key, this.focusMedicineId});

  /// When opened from one medicine's page, that medicine is shown first.
  final int? focusMedicineId;

  @override
  ConsumerState<MedicineSummaryScreen> createState() =>
      _MedicineSummaryScreenState();
}

class _MedicineSummaryScreenState extends ConsumerState<MedicineSummaryScreen> {
  MedicineSummaryRange _range = MedicineSummaryRange.week;

  Future<void> _togglePause(Medicine m) async {
    AscentHaptics.selectionClick();
    final service = ref.read(medicineServiceProvider);
    final revision = service.db.workspaceRevision;
    final nextActive = !m.isActive;
    try {
      await service.updateMedicine(m.id, active: nextActive);
      if (!mounted) return;
      AscentSnackBar.undo(
        context,
        message: nextActive
            ? '${m.name} resumed. Reminders are back on.'
            : '${m.name} paused. Reminders are off.',
        onUndo: () async {
          if (revision != service.db.workspaceRevision) return;
          try {
            await service.updateMedicine(m.id, active: m.isActive);
          } catch (_) {}
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not update ${m.name}.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final medsAsync = ref.watch(allMedicinesStreamProvider);
    final logsAsync = ref.watch(allMedicineLogsStreamProvider);
    final loading = medsAsync.isLoading || logsAsync.isLoading;
    final hasError = medsAsync.hasError || logsAsync.hasError;

    CareSummary? summary;
    if (medsAsync.hasValue && logsAsync.hasValue) {
      final raw = computeCareSummary(
        medicines: medsAsync.value!,
        logs: logsAsync.value!,
        range: _range,
        now: DateTime.now(),
      );
      final focus = widget.focusMedicineId;
      if (focus != null && raw.items.length > 1) {
        final sorted = [
          ...raw.items.where((i) => i.medicine.id == focus),
          ...raw.items.where((i) => i.medicine.id != focus),
        ];
        summary = CareSummary(
          range: raw.range,
          items: sorted,
          totalDaysTaken: raw.totalDaysTaken,
          totalDaysScheduled: raw.totalDaysScheduled,
          totalDosesTaken: raw.totalDosesTaken,
          totalDosesScheduled: raw.totalDosesScheduled,
          totalSkipped: raw.totalSkipped,
          totalMissed: raw.totalMissed,
        );
      } else {
        summary = raw;
      }
    }

    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: 'Medicine summary',
      subtitle: 'Days taken, streaks & paused schedules',
      showFeatureHelp: false,
      actions: [
        if (summary != null && summary.items.isNotEmpty)
          ShareAction(
            key: const ValueKey('medicine_summary_share'),
            title: 'Share summary',
            tooltip: 'Share summary',
            text: () => careSummaryShareText(summary!),
          ),
      ],
      body: loading
          ? const ListSkeleton()
          : hasError
          ? Center(
              child: AscentButton.ghost(
                label: 'Couldn’t load summary. Try again',
                onPressed: () {
                  ref.invalidate(allMedicinesStreamProvider);
                  ref.invalidate(allMedicineLogsStreamProvider);
                },
              ),
            )
          : summary == null || summary.items.isEmpty
          ? Center(
              child: EmptyState.inline(
                icon: AppIcons.medication,
                title: 'No medicines yet',
                actionLabel: 'Back',
                onAction: () => Navigator.of(context).maybePop(),
              ),
            )
          : _body(summary),
    );
  }

  Widget _body(CareSummary summary) {
    final t = context.tokens;
    return ListView(
      key: const ValueKey('medicine_summary_view'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s16,
        AppSpace.s32,
      ),
      children: [
        AscentSegmentedControl<MedicineSummaryRange>(
          selected: _range,
          accented: true,
          segments: [
            for (final r in MedicineSummaryRange.values)
              AscentSegment(
                value: r,
                label: r.label,
                key: ValueKey('summary_range_${r.name}'),
              ),
          ],
          onChanged: (next) => setState(() => _range = next),
        ),
        const SizedBox(height: AppSpace.s16),
        Container(
          key: const ValueKey('medicine_summary_card'),
          padding: const EdgeInsets.all(AppSpace.s16),
          decoration: BoxDecoration(
            color: t.raised,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: t.lineFaint),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Days taken',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${summary.totalDaysTaken} of ${summary.totalDaysScheduled}',
                    key: const ValueKey('medicine_summary_days'),
                    style: AscentTextStyles.heroNumber.copyWith(
                      fontSize: 30,
                      color: t.label,
                    ),
                  ),
                  const SizedBox(width: AppSpace.s10),
                  if (summary.totalDosesScheduled > 0)
                    Text(
                      '${summary.adherencePercent}%',
                      style: AscentTextStyles.label.copyWith(
                        color: summary.adherencePercent >= 80
                            ? t.success
                            : t.warning,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              Divider(height: 1, color: t.lineFaint),
              const SizedBox(height: AppSpace.s12),
              Row(
                children: [
                  Expanded(
                    child: _StatCell(
                      label: 'Doses taken',
                      value:
                          '${summary.totalDosesTaken}/${summary.totalDosesScheduled}',
                    ),
                  ),
                  Expanded(
                    child: _StatCell(
                      label: 'Skipped',
                      value: '${summary.totalSkipped}',
                    ),
                  ),
                  Expanded(
                    child: _StatCell(
                      label: 'Missed',
                      value: '${summary.totalMissed}',
                      warn: summary.totalMissed > 0,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        Text(
          'By medicine',
          style: AscentTextStyles.label.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s8),
        for (final item in summary.items) ...[
          _MedicineSummaryCard(
            item: item,
            highlight: item.medicine.id == widget.focusMedicineId,
            onOpen: () => openMedicine(context, item.medicine.id),
            onTogglePause: () => _togglePause(item.medicine),
          ),
          const SizedBox(height: AppSpace.s10),
        ],
        const SizedBox(height: AppSpace.s4),
        Text(
          'Skipped doses are not counted as taken. Paused medicines keep all history and stop reminders until resumed.',
          style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
        ),
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    this.warn = false,
  });

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: AscentTextStyles.row.copyWith(
            fontWeight: FontWeight.w600,
            color: warn ? t.warning : t.label,
          ),
        ),
        Text(
          label,
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      ],
    );
  }
}

class _MedicineSummaryCard extends StatelessWidget {
  const _MedicineSummaryCard({
    required this.item,
    required this.highlight,
    required this.onOpen,
    required this.onTogglePause,
  });

  final MedicineAdherence item;
  final bool highlight;
  final VoidCallback onOpen;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = item.medicine;
    final status = item.isPaused
        ? 'Paused'
        : item.ended
        ? 'Ended'
        : null;
    final meta = [
      '${item.daysTaken}/${item.daysScheduled} days',
      '${item.dosesTaken}/${item.dosesScheduled} doses',
      if (item.streakDays >= 2) '${item.streakDays}-day streak',
    ].join(' · ');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('summary_med_${m.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.all(AppSpace.s14),
          decoration: BoxDecoration(
            color: t.raised,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: highlight ? t.action : t.lineFaint,
              width: highlight ? 1.25 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                m.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.row.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: item.isPaused
                                      ? t.labelSecondary
                                      : t.label,
                                ),
                              ),
                            ),
                            if (status != null) ...[
                              const SizedBox(width: AppSpace.s8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: t.lineFaint),
                                ),
                                child: Text(
                                  status,
                                  style: AscentTextStyles.meta.copyWith(
                                    fontSize: 11,
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: ValueKey('summary_toggle_${m.id}'),
                    tooltip: m.isActive ? 'Pause ${m.name}' : 'Play ${m.name}',
                    icon: Icon(
                      m.isActive ? AppIcons.pause : AppIcons.playArrow,
                      size: 20,
                      color: m.isActive ? t.labelSecondary : t.action,
                    ),
                    onPressed: onTogglePause,
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (day, state) in item.recentDays)
                    _DayDot(day: day, state: state),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.day, required this.state});
  final DateTime day;
  final DayAdherence state;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final letter = DateFormat('E').format(day).substring(0, 1);
    final (fill, border) = switch (state) {
      DayAdherence.taken => (t.success, t.success),
      DayAdherence.partial => (t.warning.withValues(alpha: 0.45), t.warning),
      DayAdherence.skipped => (Colors.transparent, t.labelTertiary),
      DayAdherence.missed => (Colors.transparent, t.danger),
      DayAdherence.none => (Colors.transparent, t.lineFaint),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(color: border, width: 1.4),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          letter,
          style: AscentTextStyles.meta.copyWith(
            fontSize: 11,
            color: t.labelTertiary,
          ),
        ),
      ],
    );
  }
}
