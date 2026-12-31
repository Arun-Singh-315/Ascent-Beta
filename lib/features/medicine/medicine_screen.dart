import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'care_design.dart';
import 'care_forms.dart';
import 'care_plans_view.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../../shared/widgets/glass_surface.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../shared/widgets/ascent_card.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/surface_tokens.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../core/occurrences/dose_alarm_sync.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/medicine/medicine_summary.dart';
import '../../core/providers/database_provider.dart';
import '../../core/travel/travel_providers.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../core/entry/smart_draft.dart';
import '../../core/medicine/medicine_moments.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/grouped_list.dart';
import 'medicine_detail_screen.dart';
import 'medicine_form_screen.dart';
import 'medicine_dose_cards.dart';
import 'medicine_heads_up.dart';
import 'medicine_share.dart';
import 'medicine_summary_screen.dart';
import '../../shared/share/share_out.dart';
import 'medicine_today.dart';
import 'missed_doses.dart';
import '../buddy/buddy_pulse_card.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';

enum _Filter {
  all('All'),
  today('Today'),
  week('This week'),
  low('Low stock');

  const _Filter(this.label);
  final String label;
}

enum _ShelfGroup {
  plan('By plan'),
  kind('By kind');

  const _ShelfGroup(this.label);
  final String label;
}

class MedicineScreen extends ConsumerStatefulWidget {
  const MedicineScreen({super.key});
  @override
  ConsumerState<MedicineScreen> createState() => _MedicineScreenState();
}

class _MedicineScreenState extends ConsumerState<MedicineScreen>
    with WidgetsBindingObserver {
  final _updating = <int>{};
  int _view = 0;

  /// Show only one person's medicines; null shows everyone.
  String? _person;
  Timer? _dayTimer;
  Timer? _minuteTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayChange();
    _startMinuteTick();
  }

  void _startMinuteTick() {
    _minuteTimer?.cancel();
    _minuteTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  void _scheduleDayChange() {
    _dayTimer?.cancel();
    final now = DateTime.now();
    _dayTimer = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) {
          setState(() {});
          ref.invalidate(todayMedicineLogsStreamProvider);
          _scheduleDayChange();
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      ref.invalidate(todayMedicineLogsStreamProvider);
      _scheduleDayChange();
      _startMinuteTick();
    } else if (state == AppLifecycleState.paused) {
      _minuteTimer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dayTimer?.cancel();
    _minuteTimer?.cancel();
    super.dispose();
  }

  Future<void> _toggleDose(MedicineLog log) async {
    if (_updating.contains(log.id)) return;
    setState(() => _updating.add(log.id));
    try {
      final service = ref.read(medicineServiceProvider);
      await service.toggleDose(log.id, !log.isTaken);
      ref.invalidate(buddyPulseProvider);
      AscentHaptics.selectionClick();
      if (!log.isTaken && mounted) {
        showUndoSnackbar(
          context,
          message: 'Dose taken',
          onUndo: () async {
            await service.toggleDose(log.id, false);
            if (mounted) ref.invalidate(buddyPulseProvider);
          },
        );
      }
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not update this dose. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(log.id));
    }
  }

  /// Takes every currently-due dose (within the 30-min real-time window) at
  /// once. Missed (>30 min) and future doses are never auto-taken in bulk.
  Future<void> _takeAll(List<MedicineLog> logs) async {
    final now = DateTime.now();
    final due = [
      for (final l in logs)
        if (resolveDoseStatus(l, now) == DoseStatus.due) l,
    ];
    if (due.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    try {
      await service.setDoses([for (final l in due) l.id], true);
      ref.invalidate(buddyPulseProvider);
      if (!mounted) return;
      showUndoSnackbar(
        context,
        message: due.length == 1 ? 'Dose taken' : '${due.length} doses taken',
        onUndo: () async {
          await service.setDoses([for (final l in due) l.id], false);
          if (mounted) ref.invalidate(buddyPulseProvider);
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not take these doses.');
      }
    }
  }

  /// "Later" on a time: every dose still due comes back after [wait].
  Future<void> _remindLater(List<MedicineLog> due, Duration wait) async {
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    try {
      for (final l in due) {
        await service.snoozeDose(l.id, duration: wait);
      }
      unawaited(DoseAlarmSync.device(ref.read(databaseProvider)).sync());
      if (!mounted) return;
      final at = DateFormat('h:mm a').format(DateTime.now().add(wait));
      AscentSnackBar.show(
        context,
        message: 'I’ll remind you at ${at.toLowerCase()}',
        icon: AppIcons.snooze,
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not set the reminder.');
      }
    }
  }

  Future<void> _snoozeDose(MedicineLog log, Duration duration) async {
    try {
      await ref
          .read(medicineServiceProvider)
          .snoozeDose(log.id, duration: duration);
      AscentHaptics.lightImpact();
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'Dose snoozed for ${duration.inMinutes} minutes',
          icon: AppIcons.snooze,
        );
      }
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not snooze dose.');
      }
    }
  }

  /// Marks an earlier-today missed slot as taken (always explicit user tap,
  /// never auto-taken with due doses), with Undo.
  Future<void> _takeMissedSlot(List<MedicineLog> missed) async {
    if (missed.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    final ids = [for (final l in missed) l.id];
    try {
      await service.setDoses(ids, true);
      ref.invalidate(buddyPulseProvider);
      if (!mounted) return;
      showUndoSnackbar(
        context,
        message: missed.length == 1
            ? 'Marked taken — all caught up'
            : '${missed.length} missed doses marked taken',
        onUndo: () async {
          await service.setDoses(ids, false);
          if (mounted) ref.invalidate(buddyPulseProvider);
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not update these doses.');
      }
    }
  }

  /// Skips an entire missed slot from earlier today with a friendly reason.
  Future<void> _skipMissedSlot(List<MedicineLog> missed) async {
    if (missed.isEmpty) return;
    const reasons = [
      'Forgot / missed it',
      'Empty stomach / fasting',
      'Doctor advised a pause',
      'Didn’t feel well',
      'Other reason',
    ];
    final reason = await showAscentActionMenu<String>(
      context: context,
      title: missed.length == 1
          ? 'Skip this missed dose?'
          : 'Skip ${missed.length} missed doses?',
      actions: [
        for (final r in reasons) AscentAction(r, r, AppIcons.chevronRight),
      ],
    );
    if (reason == null || !mounted) return;
    AscentHaptics.mediumImpact();
    final service = ref.read(medicineServiceProvider);
    try {
      for (final l in missed) {
        await service.skipDose(l.id, reason: reason);
      }
      ref.invalidate(buddyPulseProvider);
      if (!mounted) return;
      showUndoSnackbar(
        context,
        message: missed.length == 1
            ? 'Marked skipped ($reason)'
            : '${missed.length} doses skipped ($reason)',
        onUndo: () async {
          for (final l in missed) {
            await service.toggleDose(l.id, false);
          }
          if (mounted) ref.invalidate(buddyPulseProvider);
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not skip these doses.');
      }
    }
  }

  Future<void> _skipDose(MedicineLog log, Medicine medicine) async {
    final reasons = [
      'Empty stomach / fasting',
      'Doctor advised a pause',
      'Didn’t feel well',
      'Feeling recovered',
      'Other reason',
    ];
    final selectedReason = await showAscentActionMenu<String>(
      context: context,
      title: 'Skip ${medicine.name}?',
      actions: [
        for (final r in reasons) AscentAction(r, r, AppIcons.chevronRight),
      ],
    );

    if (selectedReason == null || !mounted) return;

    if (_updating.contains(log.id)) return;
    setState(() => _updating.add(log.id));
    try {
      await ref
          .read(medicineServiceProvider)
          .skipDose(log.id, reason: selectedReason);
      ref.invalidate(buddyPulseProvider);
      AscentHaptics.mediumImpact();
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'Dose marked skipped ($selectedReason)',
          icon: AppIcons.skipNext,
        );
      }
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not skip dose. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _updating.remove(log.id));
    }
  }

  Widget _surface({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(18),
  }) => GlassSurface(radius: 20, padding: padding, child: child);

  /// "For Mum" or "Mum · Heart care" under a medicine, when it has a plan.
  String? _careLine(Medicine medicine) {
    final plan = ref
        .watch(carePlansProvider)
        .value
        ?.where((p) => p.id == medicine.carePlanId)
        .firstOrNull;
    if (plan == null) return null;
    return plan.title == 'Medicines for ${plan.person}'
        ? 'For ${plan.person}'
        : '${plan.person} · ${plan.title}';
  }

  Future<void> _doseMenu(MedicineLog log, Medicine medicine) async {
    final now = DateTime.now();
    final status = resolveDoseStatus(log, now);
    final isPastCutoff = status == DoseStatus.missed;
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: '${medicine.name} · ${medicine.dosage}',
      actions: [
        if (status == DoseStatus.taken) ...const [
          AscentAction('unmark', 'Mark not taken', AppIcons.undo),
          AscentAction('skip', 'Change to skipped', AppIcons.skipNext),
        ] else if (status == DoseStatus.skipped) ...const [
          AscentAction('take', 'Actually took it', AppIcons.check),
          AscentAction('unmark', 'Mark not taken', AppIcons.undo),
        ] else if (isPastCutoff) ...const [
          AscentAction('take', 'I took it earlier', AppIcons.check),
          AscentAction('skip', 'Skip this dose', AppIcons.skipNext),
        ] else if (status == DoseStatus.due) ...const [
          AscentAction('take', 'Take now', AppIcons.check),
          AscentAction('snooze', 'Snooze 10 minutes', AppIcons.snooze),
          AscentAction('skip', 'Skip this dose', AppIcons.skipNext),
        ],
        const AscentAction('open', 'Medicine details', AppIcons.medication),
      ],
    );
    if (!mounted) return;
    final service = ref.read(medicineServiceProvider);
    if (choice == 'take') {
      await service.toggleDose(log.id, true);
      ref.invalidate(buddyPulseProvider);
      if (mounted) {
        showUndoSnackbar(
          context,
          message: isPastCutoff ? 'Updated to taken' : 'Dose taken',
          onUndo: () async {
            if (status == DoseStatus.skipped) {
              await service.skipDose(
                log.id,
                reason: log.skipReason ?? 'Skipped',
              );
            } else {
              await service.toggleDose(log.id, false);
            }
            if (mounted) ref.invalidate(buddyPulseProvider);
          },
        );
      }
    } else if (choice == 'unmark') {
      await service.toggleDose(log.id, false);
      ref.invalidate(buddyPulseProvider);
      if (mounted) {
        AscentSnackBar.show(context, message: 'Dose marked not taken');
      }
    } else if (choice == 'open') {
      openMedicine(context, medicine.id);
    } else if (choice == 'snooze') {
      await _snoozeDose(log, const Duration(minutes: 10));
    } else if (choice == 'skip') {
      await _skipDose(log, medicine);
    }
  }

  _Filter _filter = _Filter.all;
  _ShelfGroup _groupBy = _ShelfGroup.plan;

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

  /// Every medicine: personal summary, category grouping (by care plan or
  /// kind), filters, and calm rich rows. A row opens that medicine's own page.
  Widget _shelf(
    List<Medicine> medicines,
    Map<int, CarePlan> plans,
    List<MedicineLog> logs,
  ) {
    final t = context.tokens;
    final now = DateTime.now();
    final low = {for (final (m, _) in runningLow(medicines, now)) m.id};
    final due = dueDoses(logs, now);
    final systemCount = {
      for (final m in medicines) MedicineSystem.from(m.system),
    }.length;
    final useKindGrouping = _groupBy == _ShelfGroup.kind && systemCount > 1;
    final activeCount = medicines
        .where((m) => m.isActive && !hasEnded(m, now))
        .length;
    final pausedCount = medicines
        .where((m) => !m.isActive && !hasEnded(m, now))
        .length;
    final shown = [
      for (final m in medicines)
        if (switch (_filter) {
          _Filter.all => true,
          _Filter.today => takenWithin(m, now),
          _Filter.week => takenWithin(m, now, days: 7),
          _Filter.low => low.contains(m.id),
        })
          m,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final today = DateTime(now.year, now.month, now.day);
    const loose = 'Your medicines', paused = 'Paused', ended = 'Ended';
    final byGroup = <String, List<Medicine>>{};
    for (final m in shown) {
      final pastEnd = lastDay(m)?.isBefore(today) ?? false;
      final key = pastEnd
          ? ended
          : !m.isActive
          ? paused
          : useKindGrouping
          ? MedicineSystem.from(m.system).label
          : plans[m.carePlanId]?.title ?? loose;
      (byGroup[key] ??= []).add(m);
    }
    int rank(String k) =>
        k == ended ? 3 : (k == paused ? 2 : (k == loose ? 1 : 0));
    final names = byGroup.keys.toList()
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.compareTo(b);
      });
    final slots = {for (final l in due) l.timeSlot};
    return CustomScrollView(
      key: const ValueKey('medicine_shelf'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(AppSpace.s16),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CalmSummary(
                      key: const ValueKey('medicine_summary'),
                      sentence: shelfLine(
                        taking: activeCount,
                        left: logs.where((l) => !l.isTaken).length,
                        low: [
                          for (final (m, n) in runningLow(medicines, now))
                            (m.name, n),
                        ],
                      ),
                      actionKey: const ValueKey('medicine_take_due'),
                      actionLabel: due.isEmpty
                          ? null
                          : slots.length > 1
                          ? 'Take ${due.length} due doses'
                          : 'Take ${MedicineService.formatTimeSlot(slots.single).toLowerCase()} ${due.length == 1 ? 'dose' : 'doses'}',
                      onAction: () => _takeAll(due),
                    ),
                    const SizedBox(height: AppSpace.s10),
                    Wrap(
                      spacing: AppSpace.s8,
                      runSpacing: AppSpace.s8,
                      children: [
                        _MiniShelfBadge(
                          label: '$activeCount active',
                          color: t.care,
                        ),
                        if (low.isNotEmpty)
                          _MiniShelfBadge(
                            label: '${low.length} low stock',
                            color: t.warning,
                          ),
                        if (pausedCount > 0)
                          _MiniShelfBadge(
                            label: '$pausedCount paused',
                            color: t.labelSecondary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (systemCount > 1)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s12),
                    child: AscentSegmentedControl<_ShelfGroup>(
                      selected: _groupBy,
                      segments: [
                        for (final g in _ShelfGroup.values)
                          AscentSegment(
                            value: g,
                            label: g.label,
                            key: ValueKey('medicine_group_${g.name}'),
                          ),
                      ],
                      onChanged: (next) => setState(() => _groupBy = next),
                    ),
                  ),
                ),
              // Filters help only a long list.
              if (medicines.length >= 6)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s12),
                    child: Wrap(
                      spacing: AppSpace.s8,
                      runSpacing: AppSpace.s8,
                      children: [
                        for (final f in _Filter.values)
                          AppChip(
                            key: ValueKey('medicine_show_${f.name}'),
                            label: f.label,
                            height: 44,
                            isSelected: _filter == f,
                            onTap: () {
                              AscentHaptics.selectionClick();
                              setState(() => _filter = f);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s8)),
              if (shown.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState.inline(
                    key: const ValueKey('medicine_none_shown'),
                    icon: AppIcons.medication,
                    title: switch (_filter) {
                      _Filter.low => 'Nothing is running low',
                      _Filter.week => 'No doses in the next 7 days',
                      _ => 'No doses due today',
                    },
                    actionLabel: 'Show all',
                    onAction: () => setState(() => _filter = _Filter.all),
                  ),
                ),
              CalmGroups(
                groups: [
                  for (final name in names)
                    CalmGroup(
                      id: name,
                      title: name,
                      count: byGroup[name]!.length,
                      folded: name == ended,
                      row: (context, i) => _row(
                        byGroup[name]![i],
                        low.contains(byGroup[name]![i].id),
                      ),
                    ),
                ],
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
              const SliverToBoxAdapter(
                child: AscentCard.solid(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: KeepRemindingSwitch(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(Medicine m, bool low) {
    final t = context.tokens;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(
      m.startDate.year,
      m.startDate.month,
      m.startDate.day,
    );
    final end = lastDay(m);
    final courseMeta =
        end != null && !today.isBefore(start) && !end.isBefore(today)
        ? 'Day ${today.difference(start).inDays + 1}/${m.durationDays}'
        : null;
    final when = timesOf(
      m,
    ).map((x) => MedicineService.formatTimeSlot(x).toLowerCase()).join(' · ');
    final sub = [
      if (!m.isActive) 'Paused · reminders off' else if (when.isNotEmpty) when,
      m.dosage,
      if (m.instructions.trim().isNotEmpty) m.instructions.trim(),
      ?courseMeta,
    ].join(' · ');
    final iconColor = !m.isActive
        ? t.labelTertiary
        : low
        ? t.warning
        : t.care;
    return GroupedRow(
      key: ValueKey('medicine_row_${m.id}'),
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(medicineGlyph(m), size: 17, color: iconColor),
      ),
      title: m.name,
      subtitle: sub,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (low && m.isActive)
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.s4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: t.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${m.stockCount} left',
                  style: AscentTextStyles.caption.copyWith(
                    color: t.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          IconButton(
            key: ValueKey('medicine_toggle_${m.id}'),
            tooltip: m.isActive ? 'Pause ${m.name}' : 'Play ${m.name}',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: Icon(
              m.isActive ? AppIcons.pause : AppIcons.playArrow,
              size: 19,
              color: m.isActive ? t.labelSecondary : t.action,
            ),
            onPressed: () => _togglePause(m),
          ),
        ],
      ),
      onTap: () => openMedicine(context, m.id),
    );
  }

  Widget _emptyMedicines() => Column(
    children: [
      const CareMark(size: 48),
      const SizedBox(height: 12),
      Text(
        'Your Care Plan starts here',
        textAlign: TextAlign.center,
        style: AscentTextStyles.cardTitle.copyWith(
          color: context.tokens.label,
          fontSize: 17.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Add a daily dose, build a care plan for yourself or family, and keep lab reports handy.',
        textAlign: TextAlign.center,
        style: AscentTextStyles.meta.copyWith(
          color: context.tokens.labelSecondary,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          AscentButton.primary(
            label: 'Add medicine',
            icon: AppIcons.add,
            compact: true,
            onPressed: () => showMedicineForm(context),
          ),
          AscentButton.secondary(
            label: 'New plan',
            compact: true,
            onPressed: () => showCareForm(context),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final medicines = ref.watch(allMedicinesStreamProvider);
    final today = ref.watch(todayMedicineLogsStreamProvider);
    final userName = firstNameOf(
      ref.watch(userProfileStreamProvider).value?.name,
    );
    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: 'Care Plan',
      subtitle: 'Ascent Care · doses, plans & records',
      showFeatureHelp: false,
      actions: [
        IconButton(
          key: const ValueKey('medicine_summary_button'),
          tooltip: 'Summary',
          onPressed: () => openMedicineSummary(context),
          icon: const Icon(AppIcons.barChart),
        ),
        IconButton(
          key: const ValueKey('medicine_more_button'),
          tooltip: 'More',
          onPressed: () async {
            final pick = await showAscentActionMenu<String>(
              context: context,
              title: 'Care Plan',
              actions: const [
                AscentAction(
                  'new_plan',
                  'New care plan',
                  AppIcons.medicalServices,
                ),
                AscentAction('share', 'Share care list', AppIcons.share),
                AscentAction('history', 'History', AppIcons.history),
              ],
            );
            if (!context.mounted || pick == null) return;
            if (pick == 'new_plan') {
              await showCareForm(context);
            } else if (pick == 'share') {
              await showShareMenu(
                context,
                medicineShareText(
                  medicines:
                      ref.read(allMedicinesStreamProvider).value ?? const [],
                  today:
                      ref.read(todayMedicineLogsStreamProvider).value ??
                      const [],
                ),
                title: 'Share Care Plan',
              );
            } else if (pick == 'history') {
              context.push('/history?module=medicines');
            }
          },
          icon: const Icon(AppIcons.moreHoriz),
        ),
        IconButton(
          tooltip: 'Add medicine',
          onPressed: () => showMedicineForm(context),
          icon: const Icon(AppIcons.add),
        ),
      ],
      body: medicines.when(
        loading: () => const ListSkeleton(),
        error: (_, _) => Center(
          child: AscentButton.ghost(
            label: 'Couldn’t load medicines. Try again',
            onPressed: () => ref.invalidate(allMedicinesStreamProvider),
          ),
        ),
        data: (allMedicines) {
          // Whose medicine is it? Medicines without a care plan are "Me".
          final plans = <int, CarePlan>{
            for (final p
                in ref.watch(carePlansProvider).value ?? const <CarePlan>[])
              p.id: p,
          };
          String personOf(Medicine m) {
            final who = plans[m.carePlanId]?.person;
            return who == null || who == 'My care' ? 'Me' : who;
          }

          final people = {for (final m in allMedicines) personOf(m)}.toList()
            ..sort((a, b) => a == 'Me' ? -1 : (b == 'Me' ? 1 : a.compareTo(b)));
          final person = people.contains(_person) ? _person : null;
          final medicines = person == null
              ? allMedicines
              : allMedicines.where((m) => personOf(m) == person).toList();
          final byId = {
            for (final medicine in medicines) medicine.id: medicine,
          };
          final logs =
              (today.value ?? [])
                  .where((log) => byId[log.medicineId]?.isActive == true)
                  .toList()
                ..sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: AscentSegmentedControl<int>(
                  selected: _view,
                  accented: true,
                  segments: const [
                    AscentSegment(
                      value: 0,
                      label: 'Today',
                      key: ValueKey('medicine_view_today'),
                    ),
                    AscentSegment(
                      value: 1,
                      label: 'Plans',
                      key: ValueKey('medicine_view_plans'),
                    ),
                    AscentSegment(
                      value: 2,
                      label: 'Records',
                      key: ValueKey('medicine_view_records'),
                    ),
                  ],
                  onChanged: (view) => setState(() => _view = view),
                ),
              ),
              if (people.length > 1 && _view == 0)
                SizedBox(
                  height: 52,
                  child: ListView(
                    key: const ValueKey('medicine_people'),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.s16,
                      AppSpace.s8,
                      AppSpace.s16,
                      0,
                    ),
                    children: [
                      for (final p in [null, ...people]) ...[
                        AppChip(
                          key: ValueKey('medicine_filter_${p ?? 'everyone'}'),
                          label: p ?? 'Everyone',
                          isSelected: person == p,
                          onTap: () => setState(() => _person = p),
                        ),
                        const SizedBox(width: AppSpace.s8),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: _view == 1
                    ? CarePlansView(allItemsBuilder: _shelf)
                    : _view == 2
                    ? const CareRecordsView()
                    : medicines.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                        children: [_surface(child: _emptyMedicines())],
                      )
                    : ListView(
                        key: const ValueKey('medicine_today_list'),
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                        children: [
                          if (today.hasError)
                            AscentButton.ghost(
                              label: 'Couldn’t load today’s doses. Try again',
                              onPressed: () => ref.invalidate(
                                todayMedicineLogsStreamProvider,
                              ),
                            ),
                          _UpcomingVisitBanner(plans: plans.values.toList()),
                          _UpcomingTripPackBanner(
                            activeCount: medicines
                                .where(
                                  (m) =>
                                      m.isActive &&
                                      !hasEnded(m, DateTime.now()),
                                )
                                .length,
                          ),
                          if (today.hasValue && logs.isEmpty)
                            EmptyState.inline(
                              key: const ValueKey('medicine_none_today'),
                              icon: AppIcons.medication,
                              title: 'No doses due today',
                              actionLabel: 'Open Plans',
                              onAction: () => setState(() => _view = 1),
                            ),
                          MedicineHeadsUp(medicines: medicines),
                          if (logs.isNotEmpty)
                            MedicineDoseCards(
                              logs: logs,
                              byId: byId,
                              updating: _updating,
                              onToggle: _toggleDose,
                              onTakeAll: _takeAll,
                              onTakeMissedSlot: _takeMissedSlot,
                              onSkipMissedSlot: _skipMissedSlot,
                              onMenu: _doseMenu,
                              onLater: _remindLater,
                              forWhom: _careLine,
                              planOf: (m) => plans[m.carePlanId]?.title,
                              userFirstName: userName,
                            ),
                          const MissedDosesRow(
                            padding: EdgeInsets.only(top: 4, bottom: 10),
                          ),
                          const SizedBox(height: 2),
                          _ThisWeekMedicineCard(
                            onOpenSummary: () => openMedicineSummary(context),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The Medicines tab in one or two sentences: "You take 3 medicines. 2
/// doses left today. Iron runs out in 2 days."
String shelfLine({
  required int taking,
  required int left,
  required List<(String, int)> low,
}) => [
  'You take $taking ${taking == 1 ? 'medicine' : 'medicines'}.',
  if (left > 0) '$left ${left == 1 ? 'dose' : 'doses'} left today.',
  if (low.isEmpty)
    'Nothing is running low.'
  else if (low.length == 1)
    '${low.single.$1} runs out ${low.single.$2 <= 0
        ? 'today'
        : low.single.$2 == 1
        ? 'tomorrow'
        : 'in ${low.single.$2} days'}.'
  else
    '${low.length} are running low: ${[for (final (n, _) in low) n].join(', ')}.',
].join(' ');

/// "Morning", "Afternoon", "Evening" or "Night" for an "HH:mm" slot, so the
/// day reads in a few calm groups instead of one card per clock time.
String partOfDay(String slot) {
  final h = int.tryParse(slot.split(':').first) ?? 0;
  if (h >= 5 && h < 12) return 'Morning';
  if (h >= 12 && h < 17) return 'Afternoon';
  if (h >= 17 && h < 21) return 'Evening';
  return 'Night';
}

final _allMedicineLogsProvider = StreamProvider.autoDispose<List<MedicineLog>>(
  (ref) => ref.watch(medicineDaoProvider).watchAllLogs(),
);

class _UpcomingVisitBanner extends StatelessWidget {
  const _UpcomingVisitBanner({required this.plans});
  final List<CarePlan> plans;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final upcoming = plans.where((p) {
      if (p.isArchived || p.nextVisit == null) return false;
      final d = DateTime(
        p.nextVisit!.year,
        p.nextVisit!.month,
        p.nextVisit!.day,
      ).difference(today).inDays;
      return d >= 0 && d <= 7;
    }).toList()..sort((a, b) => a.nextVisit!.compareTo(b.nextVisit!));
    if (upcoming.isEmpty) return const SizedBox.shrink();
    final plan = upcoming.first;
    final diff = DateTime(
      plan.nextVisit!.year,
      plan.nextVisit!.month,
      plan.nextVisit!.day,
    ).difference(today).inDays;
    final when = switch (diff) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => 'In $diff days · ${DateFormat('EEE d MMM').format(plan.nextVisit!)}',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CarePanel(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CarePlanScreen(planId: plan.id),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            CareIcon(AppIcons.event, size: 34, color: t.action),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Next visit · ${plan.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      when,
                      if (plan.clinician.isNotEmpty) plan.clinician,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
          ],
        ),
      ),
    );
  }
}

class _UpcomingTripPackBanner extends ConsumerWidget {
  const _UpcomingTripPackBanner({required this.activeCount});
  final int activeCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (activeCount <= 0) return const SizedBox.shrink();
    final trips = ref.watch(tripsProvider).value ?? const [];
    if (trips.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final soon = trips.where((tv) {
      final start = tv.trip.startDay;
      if (start == null) return false;
      final d = DateTime(
        start.year,
        start.month,
        start.day,
      ).difference(today).inDays;
      return d >= 0 && d <= 7;
    }).toList()..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
    if (soon.isEmpty) return const SizedBox.shrink();
    final trip = soon.first;
    final start = DateTime(
      trip.trip.startDay!.year,
      trip.trip.startDay!.month,
      trip.trip.startDay!.day,
    );
    final end = trip.trip.endDay == null
        ? start
        : DateTime(
            trip.trip.endDay!.year,
            trip.trip.endDay!.month,
            trip.trip.endDay!.day,
          );
    final tripDays = (end.difference(start).inDays + 1).clamp(1, 365);
    final away = start.difference(today).inDays;
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CarePanel(
        onTap: () => context.push('/travel/trip?id=${trip.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            CareIcon(AppIcons.inventory2, size: 34, color: t.warning),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pack for ${trip.trip.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${away == 0
                        ? 'Leaves today'
                        : away == 1
                        ? 'Leaves tomorrow'
                        : 'In $away days'} · bring $tripDays ${tripDays == 1 ? 'day' : 'days'} of $activeCount ${activeCount == 1 ? 'item' : 'items'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(
                      color: t.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
          ],
        ),
      ),
    );
  }
}

class _MiniShelfBadge extends StatelessWidget {
  const _MiniShelfBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: AscentTextStyles.caption.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Compact 7-day adherence strip directly below Today's doses so the screen
/// feels purposeful and complete with zero empty half-screen void.
class _ThisWeekMedicineCard extends ConsumerWidget {
  const _ThisWeekMedicineCard({required this.onOpenSummary});
  final VoidCallback onOpenSummary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final medicines =
        ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[];
    final logs =
        ref.watch(_allMedicineLogsProvider).value ?? const <MedicineLog>[];
    if (medicines.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final summary = computeCareSummary(
      medicines: medicines,
      logs: logs,
      range: MedicineSummaryRange.week,
      now: now,
    );
    final days = [
      for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    final byDate = <String, List<MedicineLog>>{};
    for (final l in logs) {
      (byDate[l.dateStr] ??= []).add(l);
    }

    int streak = 0;
    for (final d in days.reversed) {
      final list = byDate[DateFormat('yyyy-MM-dd').format(d)] ?? const [];
      if (list.isEmpty) continue;
      if (list.every((l) => l.isTaken && l.skipReason == null)) {
        streak++;
      } else {
        break;
      }
    }

    return AscentCard.solid(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpenSummary,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'This week',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    'Summary ›',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in days)
                    Builder(
                      builder: (_) {
                        final key = DateFormat('yyyy-MM-dd').format(d);
                        final dayLogs = byDate[key] ?? const <MedicineLog>[];
                        final allDone =
                            dayLogs.isNotEmpty &&
                            dayLogs.every(
                              (l) => l.isTaken && l.skipReason == null,
                            );
                        final someDone = dayLogs.any(
                          (l) => l.isTaken && l.skipReason == null,
                        );
                        final color = allDone
                            ? t.success
                            : someDone
                            ? t.warning
                            : t.recessed;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              DateFormat('E').format(d).characters.first,
                              style: AscentTextStyles.meta.copyWith(
                                fontSize: 11,
                                color: t.labelTertiary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: allDone || someDone
                                    ? null
                                    : Border.all(color: t.separator),
                              ),
                              alignment: Alignment.center,
                              child: allDone
                                  ? Icon(
                                      AppIcons.check,
                                      size: 13,
                                      color: t.onAction,
                                    )
                                  : null,
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                streak > 0
                    ? '${summary.adherencePercent}% adherence · $streak day streak'
                    : '${summary.adherencePercent}% adherence across the last 7 days',
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
