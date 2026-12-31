import 'dart:io';
import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/entry/smart_draft.dart';
import '../../core/medicine/care_vitals.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../core/medicine/medicine_moments.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/medicine/medicine_summary.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'care_design.dart';
import 'care_forms.dart';
import 'care_vitals_sheet.dart';
import 'medicine_detail_screen.dart';
import 'medicine_dose_cards.dart' show medicineGlyph;
import 'medicine_form_screen.dart';

String _visitCountdown(DateTime visit) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(visit.year, visit.month, visit.day);
  final diff = day.difference(today).inDays;
  if (diff < 0) return 'Visited ${DateFormat('d MMM').format(visit)}';
  if (diff == 0) return 'Visit today';
  if (diff == 1) return 'Visit tomorrow';
  if (diff <= 14) return 'Visit in $diff days';
  return 'Visit · ${DateFormat('d MMM').format(visit)}';
}

/// Unified **Plans** tab: switches smoothly between **By plan** (rich cards
/// with medical `+` mark, live 7-day adherence %, medicine counts, next visit,
/// and Everyday care for ungrouped medicines) and **All items** (the caller's
/// full categorized medicine cabinet).
class CarePlansView extends ConsumerStatefulWidget {
  const CarePlansView({super.key, this.allItemsBuilder});
  final Widget Function(
    List<Medicine> medicines,
    Map<int, CarePlan> plans,
    List<MedicineLog> logs,
  )?
  allItemsBuilder;

  @override
  ConsumerState<CarePlansView> createState() => _CarePlansViewState();
}

class _CarePlansViewState extends ConsumerState<CarePlansView> {
  int _mode = 0; // 0 = By plan, 1 = All items

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final plansAsync = ref.watch(carePlansProvider);
    final medsAsync = ref.watch(allMedicinesStreamProvider);
    final logsAsync = ref.watch(allMedicineLogsStreamProvider);
    final todayLogsAsync = ref.watch(todayMedicineLogsStreamProvider);

    return plansAsync.when(
      loading: () => const ListSkeleton(),
      error: (_, _) => Center(
        child: AscentButton.ghost(
          label: 'Couldn’t load care plans. Try again',
          onPressed: () => ref.invalidate(carePlansProvider),
        ),
      ),
      data: (plans) {
        final meds = medsAsync.value ?? const <Medicine>[];
        final allLogs = logsAsync.value ?? const <MedicineLog>[];
        final todayLogs = todayLogsAsync.value ?? const <MedicineLog>[];
        final planMap = {for (final p in plans) p.id: p};
        final activePlans = plans.where((p) => !p.isArchived).toList();
        final archivedPlans = plans.where((p) => p.isArchived).toList();
        final ungrouped = meds
            .where((m) => m.carePlanId == null && m.isActive)
            .toList();
        final activeMedsCount = meds
            .where((m) => m.isActive && !hasEnded(m, DateTime.now()))
            .length;
        final upcomingVisits =
            activePlans
                .where(
                  (p) =>
                      p.nextVisit != null &&
                      !p.nextVisit!.isBefore(
                        DateTime(
                          DateTime.now().year,
                          DateTime.now().month,
                          DateTime.now().day,
                        ),
                      ),
                )
                .toList()
              ..sort((a, b) => a.nextVisit!.compareTo(b.nextVisit!));

        final hasAllItems = widget.allItemsBuilder != null;

        return Column(
          children: [
            if (hasAllItems && meds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s16,
                  AppSpace.s10,
                  AppSpace.s16,
                  0,
                ),
                child: AscentSegmentedControl<int>(
                  selected: _mode,
                  segments: const [
                    AscentSegment(
                      value: 0,
                      label: 'By plan',
                      key: ValueKey('care_plans_mode_plan'),
                    ),
                    AscentSegment(
                      value: 1,
                      label: 'All items',
                      key: ValueKey('care_plans_mode_all'),
                    ),
                  ],
                  onChanged: (next) => setState(() => _mode = next),
                ),
              ),
            Expanded(
              child: hasAllItems && _mode == 1 && meds.isNotEmpty
                  ? widget.allItemsBuilder!(meds, planMap, todayLogs)
                  : ListView(
                      key: const ValueKey('care_plans_list'),
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.s16,
                        AppSpace.s12,
                        AppSpace.s16,
                        AppSpace.s32,
                      ),
                      children: [
                        // ── Care Plan Overview Header Card ──────────────────
                        CarePanel(
                          hero: true,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const CareMark(size: 42),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          activePlans.isEmpty
                                              ? 'Organize your care'
                                              : '${activePlans.length} active ${activePlans.length == 1 ? 'plan' : 'plans'}',
                                          style: AscentTextStyles.cardTitle
                                              .copyWith(
                                                color: t.label,
                                                fontSize: 17.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          upcomingVisits.isNotEmpty
                                              ? 'Next: ${upcomingVisits.first.title} · ${_visitCountdown(upcomingVisits.first.nextVisit!)}'
                                              : '$activeMedsCount active ${activeMedsCount == 1 ? 'item' : 'items'} · group by concern or person',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.labelSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              if (MediaQuery.textScalerOf(context).scale(1) >
                                  1.35)
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [
                                    AscentButton.primary(
                                      key: const ValueKey('care_new_plan'),
                                      label: 'New plan',
                                      icon: AppIcons.add,
                                      compact: true,
                                      expanded: true,
                                      onPressed: () => showCareForm(context),
                                    ),
                                    AscentButton.secondary(
                                      key: const ValueKey('care_quick_add_med'),
                                      label: 'Add medicine',
                                      icon: AppIcons.medication,
                                      compact: true,
                                      expanded: true,
                                      onPressed: () =>
                                          showMedicineForm(context),
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  spacing: 8,
                                  children: [
                                    Expanded(
                                      child: AscentButton.primary(
                                        key: const ValueKey('care_new_plan'),
                                        label: 'New plan',
                                        icon: AppIcons.add,
                                        compact: true,
                                        expanded: true,
                                        onPressed: () => showCareForm(context),
                                      ),
                                    ),
                                    Expanded(
                                      child: AscentButton.secondary(
                                        key: const ValueKey(
                                          'care_quick_add_med',
                                        ),
                                        label: 'Add medicine',
                                        icon: AppIcons.medication,
                                        compact: true,
                                        expanded: true,
                                        onPressed: () =>
                                            showMedicineForm(context),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _VitalsAndRefillsCard(
                          plans: activePlans,
                          medicines: meds,
                        ),

                        // ── Active Care Plans ───────────────────────────────
                        if (activePlans.isNotEmpty) ...[
                          CareSectionHeading(
                            'Active plans',
                            icon: AppIcons.medicalServices,
                            count: activePlans.length,
                          ),
                          for (final plan in activePlans)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _PlanCard(
                                plan: plan,
                                meds: meds
                                    .where((m) => m.carePlanId == plan.id)
                                    .toList(),
                                logs: allLogs,
                              ),
                            ),
                        ],

                        // ── Everyday Care (ungrouped active items) ──────────
                        if (ungrouped.isNotEmpty) ...[
                          const CareSectionHeading(
                            'Everyday care',
                            icon: AppIcons.medication,
                          ),
                          _EverydayCareCard(
                            medicines: ungrouped,
                            onTap: () {
                              if (hasAllItems) {
                                AscentHaptics.selectionClick();
                                setState(() => _mode = 1);
                              }
                            },
                            onCreatePlan: () => showCareForm(context),
                          ),
                        ],

                        if (activePlans.isEmpty && ungrouped.isEmpty) ...[
                          const SizedBox(height: 16),
                          EmptyState.inline(
                            icon: AppIcons.medication,
                            title: 'No care plans yet',
                            actionLabel: 'Create your first plan',
                            onAction: () => showCareForm(context),
                          ),
                        ],

                        // ── Archived Plans ──────────────────────────────────
                        if (archivedPlans.isNotEmpty) ...[
                          CareSectionHeading(
                            'Archived',
                            icon: AppIcons.inventory2,
                            count: archivedPlans.length,
                          ),
                          for (final plan in archivedPlans)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _PlanCard(
                                plan: plan,
                                meds: meds
                                    .where((m) => m.carePlanId == plan.id)
                                    .toList(),
                                logs: allLogs,
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _EverydayCareCard extends StatelessWidget {
  const _EverydayCareCard({
    required this.medicines,
    required this.onTap,
    required this.onCreatePlan,
  });
  final List<Medicine> medicines;
  final VoidCallback onTap;
  final VoidCallback onCreatePlan;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final systems = {
      for (final m in medicines) MedicineSystem.from(m.system).label,
    }.toList();
    final preview = medicines.take(3).map((m) => m.name).join(' · ');
    final more = medicines.length > 3 ? ' +${medicines.length - 3}' : '';
    final lowCount = runningLow(medicines, DateTime.now()).length;

    return CarePanel(
      onTap: onTap,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CareMark(size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ungrouped medicines',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$preview$more',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, size: 19, color: t.labelTertiary),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              CarePill('${medicines.length} active', icon: AppIcons.medication),
              for (final s in systems.take(2)) CarePill(s),
              if (lowCount > 0)
                CarePill(
                  '$lowCount low stock',
                  icon: AppIcons.warningAmber,
                  color: t.warning,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends ConsumerWidget {
  const _PlanCard({required this.plan, required this.meds, required this.logs});
  final CarePlan plan;
  final List<Medicine> meds;
  final List<MedicineLog> logs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final recordsCount =
        ref.watch(careRecordsProvider(plan.id)).value?.length ?? 0;
    final activeMeds = meds.where((m) => m.isActive).toList();
    final lowCount = runningLow(activeMeds, DateTime.now()).length;

    final summary = activeMeds.isEmpty
        ? null
        : computeCareSummary(
            medicines: activeMeds,
            logs: logs,
            range: MedicineSummaryRange.week,
            now: DateTime.now(),
          );
    final pct = summary != null && summary.totalDosesScheduled > 0
        ? summary.adherencePercent
        : null;

    return CarePanel(
      key: ValueKey('care_plan_card_${plan.id}'),
      onTap: () {
        AscentHaptics.selectionClick();
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CarePlanScreen(planId: plan.id),
          ),
        );
      },
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              plan.isArchived
                  ? CareIcon(AppIcons.inventory2, size: 38, muted: true)
                  : _MiniPlanRing(
                      percent: pct,
                      color: pct != null && pct >= 80 ? t.success : t.care,
                    ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: plan.isArchived ? t.labelSecondary : t.label,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        plan.person,
                        if (plan.clinician.isNotEmpty) plan.clinician,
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
              Icon(AppIcons.chevronRight, size: 19, color: t.labelTertiary),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              CarePill(
                '${meds.length} ${meds.length == 1 ? 'medicine' : 'medicines'}',
                icon: AppIcons.medication,
              ),
              if (recordsCount > 0)
                CarePill(
                  '$recordsCount ${recordsCount == 1 ? 'record' : 'records'}',
                  icon: AppIcons.description,
                ),
              if (plan.nextVisit != null)
                CarePill(
                  _visitCountdown(plan.nextVisit!),
                  icon: AppIcons.event,
                  color: t.action,
                ),
              if (lowCount > 0)
                CarePill(
                  '$lowCount low stock',
                  icon: AppIcons.warningAmber,
                  color: t.warning,
                ),
              if (plan.isArchived) const CarePill('Archived'),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniPlanRing extends StatelessWidget {
  const _MiniPlanRing({required this.percent, required this.color});
  final int? percent;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (percent == null) return const CareMark(size: 38);
    return SizedBox(
      width: 38,
      height: 38,
      child: CustomPaint(
        painter: _MiniRingPainter(
          value: (percent! / 100).clamp(0.0, 1.0),
          color: color,
          track: t.recessed,
        ),
        child: Center(
          child: Text(
            '$percent%',
            style: AscentTextStyles.tabular(
              AscentTextStyles.caption.copyWith(
                color: t.label,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniRingPainter extends CustomPainter {
  const _MiniRingPainter({
    required this.value,
    required this.color,
    required this.track,
  });
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 3.5;
    final inset = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      inset,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (value > 0) {
      canvas.drawArc(
        inset,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniRingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

/// Global **Records** tab: searchable, filterable vault of every report,
/// prescription photo, and doctor note across all care plans.
class CareRecordsView extends ConsumerStatefulWidget {
  const CareRecordsView({super.key});

  @override
  ConsumerState<CareRecordsView> createState() => _CareRecordsViewState();
}

class _CareRecordsViewState extends ConsumerState<CareRecordsView> {
  final _search = TextEditingController();
  int _kind = 0; // 0 = All, 1 = Files/Reports, 2 = Notes

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openFile(CareRecord record) async {
    try {
      if (record.filePath == null || !await File(record.filePath!).exists()) {
        throw StateError('Missing file');
      }
      final result = await OpenFilex.open(record.filePath!);
      if (result.type != ResultType.done) throw StateError('Cannot open');
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not open this report on your device.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final recordsAsync = ref.watch(allCareRecordsProvider);
    final plans = {
      for (final p in ref.watch(carePlansProvider).value ?? const <CarePlan>[])
        p.id: p,
    };

    return recordsAsync.when(
      loading: () => const ListSkeleton(),
      error: (_, _) => Center(
        child: AscentButton.ghost(
          label: 'Couldn’t load records. Try again',
          onPressed: () => ref.invalidate(allCareRecordsProvider),
        ),
      ),
      data: (all) {
        final q = _search.text.trim().toLowerCase();
        final shown = all.where((r) {
          if (_kind == 1 && r.filePath == null) return false;
          if (_kind == 2 && r.filePath != null) return false;
          if (q.isEmpty) return true;
          final planName = plans[r.carePlanId]?.title.toLowerCase() ?? '';
          return r.title.toLowerCase().contains(q) ||
              r.notes.toLowerCase().contains(q) ||
              planName.contains(q);
        }).toList();

        return ListView(
          key: const ValueKey('care_records_list'),
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s12,
            AppSpace.s16,
            AppSpace.s32,
          ),
          children: [
            CarePanel(
              hero: true,
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  const CareMark(size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reports & notes',
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          all.isEmpty
                              ? 'Keep prescriptions & lab tests handy'
                              : '${all.length} saved privately on your phone',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentButton.primary(
                    key: const ValueKey('care_records_add'),
                    label: 'Add',
                    icon: AppIcons.add,
                    compact: true,
                    onPressed: () =>
                        showCareForm(context, addGlobalRecord: true),
                  ),
                ],
              ),
            ),
            if (all.isNotEmpty) ...[
              const SizedBox(height: AppSpace.s12),
              AppTextField(
                controller: _search,
                hintText: 'Search reports, notes or plan',
                prefixIcon: const Icon(AppIcons.search, size: 18),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpace.s10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, label) in [
                    (0, 'All'),
                    (1, 'Reports'),
                    (2, 'Notes'),
                  ])
                    AppChip(
                      label: label,
                      isSelected: _kind == i,
                      onTap: () => setState(() => _kind = i),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpace.s14),
            if (all.isEmpty)
              EmptyState.inline(
                icon: AppIcons.description,
                title: 'No health records yet',
                actionLabel: 'Add report or note',
                onAction: () => showCareForm(context, addGlobalRecord: true),
              )
            else if (shown.isEmpty)
              EmptyState.inline(
                icon: AppIcons.search,
                title: 'No matching records',
                actionLabel: 'Clear filter',
                onAction: () {
                  _search.clear();
                  setState(() => _kind = 0);
                },
              )
            else
              for (final record in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _RecordCard(
                    record: record,
                    planTitle: plans[record.carePlanId]?.title,
                    onOpenFile: record.filePath == null
                        ? null
                        : () => _openFile(record),
                    onEdit: () => showCareForm(
                      context,
                      recordPlanId: record.carePlanId,
                      record: record,
                    ),
                    onDelete: () => _deleteRecord(context, ref, record),
                  ),
                ),
          ],
        );
      },
    );
  }
}

Future<void> _deleteRecord(
  BuildContext context,
  WidgetRef ref,
  CareRecord record,
) async {
  final repo = ref.read(careRepositoryProvider);
  try {
    final restore = await repo.removeRecordWithUndo(record.id);
    if (!context.mounted) return;
    showUndoSnackbar(
      context,
      message: 'Record removed',
      onUndo: () async {
        try {
          await restore();
        } catch (_) {
          if (context.mounted) {
            AscentSnackBar.error(context, message: 'Could not restore record.');
          }
        }
      },
    );
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(context, message: 'Could not remove this record.');
    }
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.record,
    this.planTitle,
    this.onOpenFile,
    required this.onEdit,
    required this.onDelete,
  });
  final CareRecord record;
  final String? planTitle;
  final VoidCallback? onOpenFile;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasFile = record.filePath != null;
    return CarePanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CareIcon(
                hasFile ? AppIcons.description : AppIcons.historyEdu,
                size: 36,
                color: hasFile ? t.action : t.care,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        DateFormat('d MMM y').format(record.recordedAt),
                        ?planTitle,
                      ].join(' · '),
                      style: AscentTextStyles.caption.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (record.notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              record.notes,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasFile && onOpenFile != null)
                AscentButton.tonal(
                  compact: true,
                  label: record.fileName ?? 'Open report',
                  icon: AppIcons.description,
                  onPressed: onOpenFile,
                ),
              AscentButton.ghost(
                compact: true,
                label: 'Edit',
                icon: AppIcons.edit,
                onPressed: onEdit,
              ),
              AscentButton.ghost(
                compact: true,
                label: 'Delete',
                icon: AppIcons.deleteOutline,
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Full detail page for one **Care Plan**: overview ring, next visit reminder,
/// linked medicines + `Link existing`, notes/visit prep, reports timeline,
/// doctor-ready share summary, Archive and Delete with Undo.
class CarePlanScreen extends ConsumerWidget {
  const CarePlanScreen({super.key, required this.planId});
  final int planId;

  Future<void> _open(BuildContext context, CareRecord record) async {
    try {
      if (record.filePath == null || !await File(record.filePath!).exists()) {
        throw StateError('Missing file');
      }
      final result = await OpenFilex.open(record.filePath!);
      if (result.type != ResultType.done) throw StateError('Cannot open file');
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(
          context,
          message:
              'Could not open this report. Check that a viewer app is available.',
        );
      }
    }
  }

  Future<void> _linkExisting(
    BuildContext context,
    WidgetRef ref,
    List<Medicine> allMeds,
  ) async {
    final candidates =
        allMeds.where((m) => m.carePlanId != planId && m.isActive).toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    if (candidates.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'Every active medicine is already in this plan.',
      );
      return;
    }
    final picked = await showAscentSheet<Medicine>(
      context: context,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Link an existing medicine',
              style: AscentTextStyles.cardTitle.copyWith(
                color: sheet.tokens.label,
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: candidates.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: sheet.tokens.separator),
                itemBuilder: (_, i) {
                  final m = candidates[i];
                  return InkWell(
                    onTap: () => Navigator.of(sheet).pop(m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          CareIcon(medicineGlyph(m), size: 32),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.name,
                                  style: AscentTextStyles.row.copyWith(
                                    color: sheet.tokens.label,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  m.dosage,
                                  style: AscentTextStyles.caption.copyWith(
                                    color: sheet.tokens.labelSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            AppIcons.add,
                            size: 19,
                            color: sheet.tokens.action,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    final repo = ref.read(careRepositoryProvider);
    final prev = picked.carePlanId;
    await repo.linkMedicineToPlan(picked.id, planId);
    if (!context.mounted) return;
    showUndoSnackbar(
      context,
      message: '${picked.name} added to this plan',
      onUndo: () => repo.linkMedicineToPlan(picked.id, prev),
    );
  }

  Future<void> _deletePlan(
    BuildContext context,
    WidgetRef ref,
    CarePlan plan,
  ) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete ${plan.title}?',
      content:
          'Its reports and notes will be removed (with Undo). All medicines stay safe and active in Everyday care.',
      confirmLabel: 'Delete plan',
      cancelLabel: 'Keep plan',
      isDestructive: true,
    );
    if (ok != true || !context.mounted) return;
    final repo = ref.read(careRepositoryProvider);
    try {
      final restore = await repo.deletePlanWithUndo(plan.id);
      if (!context.mounted) return;
      showUndoSnackbar(
        context,
        message: '${plan.title} deleted',
        onUndo: () => restore(),
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not delete this plan.');
      }
    }
  }

  String _shareSummary(
    CarePlan plan,
    List<Medicine> linked,
    CareSummary? summary,
  ) {
    final b = StringBuffer()
      ..writeln('Care Plan: ${plan.title}')
      ..writeln('For: ${plan.person}');
    if (plan.clinician.isNotEmpty) b.writeln('Clinician: ${plan.clinician}');
    if (plan.nextVisit != null) {
      b.writeln('Next visit: ${DateFormat.yMMMd().format(plan.nextVisit!)}');
    }
    if (summary != null && summary.totalDosesScheduled > 0) {
      b.writeln(
        'Last 7 days: ${summary.adherencePercent}% (${summary.totalDosesTaken}/${summary.totalDosesScheduled} doses)',
      );
    }
    if (linked.isNotEmpty) {
      b.writeln();
      b.writeln('Medicines:');
      for (final m in linked) {
        final times = timesOf(m)
            .map((x) => MedicineService.formatTimeSlot(x).toLowerCase())
            .join(', ');
        b.writeln('• ${m.name} — ${m.dosage} ($times)');
      }
    }
    if (plan.notes.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Notes:')
        ..writeln(plan.notes);
    }
    b
      ..writeln()
      ..write('— shared from Ascent');
    return b.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final plans = ref.watch(carePlansProvider);
    final plan = plans.value?.where((p) => p.id == planId).firstOrNull;
    final medicinesAsync = ref.watch(allMedicinesStreamProvider);
    final allLogs = ref.watch(allMedicineLogsStreamProvider).value ?? const [];
    final records = ref.watch(careRecordsProvider(planId));

    final allMeds = medicinesAsync.value ?? const <Medicine>[];
    final linked = allMeds.where((m) => m.carePlanId == planId).toList();
    final reminders =
        ref.watch(allRemindersProvider).value ?? const <Reminder>[];
    final hasVisitReminder =
        plan != null &&
        plan.nextVisit != null &&
        reminders.any(
          (r) =>
              r.isActive &&
              r.title.trim() == 'Visit · ${plan.title}'.trim() &&
              r.scheduledAt.year == plan.nextVisit!.year &&
              r.scheduledAt.month == plan.nextVisit!.month &&
              r.scheduledAt.day == plan.nextVisit!.day,
        );
    final activeLinked = linked.where((m) => m.isActive).toList();
    final summary = activeLinked.isEmpty
        ? null
        : computeCareSummary(
            medicines: activeLinked,
            logs: allLogs,
            range: MedicineSummaryRange.week,
            now: DateTime.now(),
          );
    final pct = summary != null && summary.totalDosesScheduled > 0
        ? summary.adherencePercent
        : null;

    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: plan?.title ?? 'Care Plan',
      subtitle: plan?.person,
      showFeatureHelp: false,
      actions: [
        if (plan != null) ...[
          IconButton(
            tooltip: 'Share summary',
            icon: const Icon(AppIcons.share),
            onPressed: () => showShareMenu(
              context,
              _shareSummary(plan, linked, summary),
              title: plan.title,
            ),
          ),
          IconButton(
            tooltip: 'Edit care plan',
            icon: const Icon(AppIcons.edit),
            onPressed: () => showCareForm(context, plan: plan),
          ),
        ],
      ],
      body: plan == null
          ? Center(
              child: Text(
                plans.hasError
                    ? 'Could not load this care plan.'
                    : plans.isLoading
                    ? 'Loading…'
                    : 'This care plan was removed.',
                style: AscentTextStyles.body.copyWith(color: t.labelSecondary),
              ),
            )
          : ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                // ── Overview Hero Card ──────────────────────────────────────
                CarePanel(
                  hero: true,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _MiniPlanRing(
                            percent: pct,
                            color: pct != null && pct >= 80
                                ? t.success
                                : t.care,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  plan.isArchived
                                      ? 'Archived · ${plan.person}'
                                      : plan.person,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.care,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (plan.clinician.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    plan.clinician,
                                    style: AscentTextStyles.row.copyWith(
                                      color: t.label,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  pct != null
                                      ? '$pct% adherence over last 7 days'
                                      : '${linked.length} ${linked.length == 1 ? 'medicine' : 'medicines'} linked',
                                  style: AscentTextStyles.caption.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (plan.nextVisit != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: t.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: t.separator),
                          ),
                          child: Row(
                            children: [
                              Icon(AppIcons.event, size: 18, color: t.action),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _visitCountdown(plan.nextVisit!),
                                      style: AscentTextStyles.meta.copyWith(
                                        color: t.label,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      DateFormat(
                                        'EEE, d MMM y',
                                      ).format(plan.nextVisit!),
                                      style: AscentTextStyles.caption.copyWith(
                                        color: t.labelSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              hasVisitReminder
                                  ? CarePill(
                                      'Reminder set',
                                      icon: AppIcons.check,
                                      color: t.success,
                                    )
                                  : AscentButton.tonal(
                                      compact: true,
                                      label: 'Remind me',
                                      icon: AppIcons.alarmAdd,
                                      onPressed: () async {
                                        final created =
                                            await scheduleCareVisitReminder(
                                              ref,
                                              planTitle: plan.title,
                                              visitDate: plan.nextVisit!,
                                            );
                                        if (context.mounted) {
                                          AscentSnackBar.show(
                                            context,
                                            message: created
                                                ? 'Visit reminder set for ${DateFormat('d MMM').format(plan.nextVisit!)} at 9:00 am'
                                                : 'Visit reminder is already set',
                                            icon: AppIcons.notificationsActive,
                                          );
                                        }
                                      },
                                    ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // ── Medicines ───────────────────────────────────────────────
                CareSectionHeading(
                  'Medicines in this plan',
                  icon: AppIcons.medication,
                  count: linked.length,
                ),
                if (linked.isNotEmpty)
                  AscentCard.solid(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, m) in linked.indexed) ...[
                          if (i > 0)
                            Divider(height: 1, indent: 58, color: t.separator),
                          InkWell(
                            borderRadius: BorderRadius.vertical(
                              top: i == 0
                                  ? const Radius.circular(20)
                                  : Radius.zero,
                              bottom: i == linked.length - 1
                                  ? const Radius.circular(20)
                                  : Radius.zero,
                            ),
                            onTap: () => openMedicine(context, m.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  CareIcon(
                                    medicineGlyph(m),
                                    size: 34,
                                    muted: !m.isActive,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.name,
                                          style: AscentTextStyles.row.copyWith(
                                            color: m.isActive
                                                ? t.label
                                                : t.labelSecondary,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        Text(
                                          [
                                            m.dosage,
                                            if (!m.isActive)
                                              'Paused'
                                            else
                                              timesOf(m)
                                                  .map(
                                                    (x) =>
                                                        MedicineService.formatTimeSlot(
                                                          x,
                                                        ).toLowerCase(),
                                                  )
                                                  .join(' · '),
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.caption
                                              .copyWith(
                                                color: t.labelSecondary,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    AppIcons.chevronRight,
                                    size: 18,
                                    color: t.labelTertiary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  CarePanel(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Add a medicine here or link one you already track.',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: AscentButton.primary(
                        compact: true,
                        label: 'Add medicine',
                        icon: AppIcons.add,
                        expanded: true,
                        onPressed: () =>
                            showMedicineForm(context, carePlanId: planId),
                      ),
                    ),
                    Expanded(
                      child: AscentButton.secondary(
                        key: const ValueKey('care_plan_link_existing'),
                        compact: true,
                        label: 'Link existing',
                        expanded: true,
                        onPressed: () => _linkExisting(context, ref, allMeds),
                      ),
                    ),
                  ],
                ),

                // ── Visit prep & Notes ──────────────────────────────────────
                if (plan.notes.isNotEmpty) ...[
                  const CareSectionHeading(
                    'Visit prep & notes',
                    icon: AppIcons.historyEdu,
                  ),
                  CarePanel(
                    padding: const EdgeInsets.all(15),
                    child: SelectableText(
                      plan.notes,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],

                // ── Reports & Care Journal ──────────────────────────────────
                CareSectionHeading(
                  'Reports & journal',
                  icon: AppIcons.description,
                  count: records.value?.length,
                  trailing: AscentButton.ghost(
                    compact: true,
                    label: 'Add',
                    icon: AppIcons.add,
                    onPressed: () =>
                        showCareForm(context, recordPlanId: planId),
                  ),
                ),
                records.when(
                  loading: () => const ListSkeleton(),
                  error: (_, _) => AscentButton.ghost(
                    label: 'Couldn’t load records. Try again',
                    onPressed: () =>
                        ref.invalidate(careRecordsProvider(planId)),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return CarePanel(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          'Save prescriptions, lab reports or visit notes right here.',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (final record in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _RecordCard(
                              record: record,
                              onOpenFile: record.filePath == null
                                  ? null
                                  : () => _open(context, record),
                              onEdit: () => showCareForm(
                                context,
                                recordPlanId: planId,
                                record: record,
                              ),
                              onDelete: () =>
                                  _deleteRecord(context, ref, record),
                            ),
                          ),
                      ],
                    );
                  },
                ),

                // ── Plain-sight Plan Controls ───────────────────────────────
                const SizedBox(height: 18),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: AscentButton.secondary(
                        label: plan.isArchived ? 'Restore' : 'Archive',
                        icon: plan.isArchived
                            ? AppIcons.unarchive
                            : AppIcons.archive,
                        expanded: true,
                        onPressed: () async {
                          final repo = ref.read(careRepositoryProvider);
                          final revision = repo.db.workspaceRevision;
                          try {
                            await repo.archive(planId, !plan.isArchived);
                            if (context.mounted) {
                              AscentSnackBar.undo(
                                context,
                                message: plan.isArchived
                                    ? 'Care plan restored'
                                    : 'Archived. Medicine reminders stay active.',
                                onUndo: () async {
                                  if (revision != repo.db.workspaceRevision) {
                                    return;
                                  }
                                  await repo.archive(planId, plan.isArchived);
                                },
                              );
                            }
                          } catch (_) {
                            if (context.mounted) {
                              AscentSnackBar.error(
                                context,
                                message: 'Could not update this care plan.',
                              );
                            }
                          }
                        },
                      ),
                    ),
                    Expanded(
                      child: AscentButton.destructive(
                        key: const ValueKey('care_plan_delete'),
                        label: 'Delete',
                        icon: AppIcons.deleteOutline,
                        expanded: true,
                        onPressed: () => _deletePlan(context, ref, plan),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _VitalsAndRefillsCard extends ConsumerWidget {
  const _VitalsAndRefillsCard({required this.plans, required this.medicines});

  final List<CarePlan> plans;
  final List<Medicine> medicines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final vitals = ref.watch(careVitalsProvider);
    final latest = latestVitalsByKind(vitals);
    final now = DateTime.now();
    final lowCount = runningLow(medicines, now, within: 7).length;
    final planTitles = {for (final p in plans) p.id: p.title};
    final preview = latest.values.take(2).toList();

    return CarePanel(
      padding: const EdgeInsets.all(14),
      onTap: () => showCareVitalsHistorySheet(context, plans: plans),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(AppIcons.favoriteOutline, size: 17, color: t.care),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'VITALS & REFILLS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              if (lowCount > 0)
                Text(
                  '$lowCount low',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (preview.isEmpty)
            Text(
              'Track BP, sugar, pulse or weight alongside your plans.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < preview.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview[i].kind.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.body.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        preview[i].displayValue,
                        style: AscentTextStyles.body.copyWith(
                          color: switch (preview[i].zone) {
                            VitalZone.typical => t.success,
                            VitalZone.high => t.warning,
                            VitalZone.low => t.action,
                          },
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          const SizedBox(height: 12),
          if (MediaQuery.textScalerOf(context).scale(1) > 1.35)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                AscentButton.secondary(
                  key: const ValueKey('care_log_vital_btn'),
                  label: 'Log reading',
                  icon: AppIcons.add,
                  compact: true,
                  expanded: true,
                  onPressed: () => showCareVitalSheet(context, plans: plans),
                ),
                AscentButton.outlined(
                  key: const ValueKey('care_refill_summary_btn'),
                  label: lowCount > 0 ? 'Pharmacy list' : 'Doctor summary',
                  icon: AppIcons.share,
                  compact: true,
                  expanded: true,
                  onPressed: () => showCareRefillAndSummarySheet(
                    context,
                    medicines: medicines,
                    planTitles: planTitles,
                    vitals: vitals,
                    startOnDoctor: lowCount == 0,
                  ),
                ),
              ],
            )
          else
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: AscentButton.secondary(
                    key: const ValueKey('care_log_vital_btn'),
                    label: 'Log reading',
                    icon: AppIcons.add,
                    compact: true,
                    expanded: true,
                    onPressed: () => showCareVitalSheet(context, plans: plans),
                  ),
                ),
                Expanded(
                  child: AscentButton.outlined(
                    key: const ValueKey('care_refill_summary_btn'),
                    label: lowCount > 0 ? 'Pharmacy list' : 'Doctor summary',
                    icon: AppIcons.share,
                    compact: true,
                    expanded: true,
                    onPressed: () => showCareRefillAndSummarySheet(
                      context,
                      medicines: medicines,
                      planTitles: planTitles,
                      vitals: vitals,
                      startOnDoctor: lowCount == 0,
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
