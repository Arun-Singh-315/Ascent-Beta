import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/entry/smart_draft.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../core/medicine/medicine_moments.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/medicine/refill.dart';
import '../../core/occurrences/occurrence.dart' as occ;
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../buddy/buddy_pulse_card.dart' show buddyPulseProvider;
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';
import 'care_forms.dart';
import 'medicine_form_screen.dart';
import 'medicine_today.dart';
import 'medicine_summary_screen.dart';

Future<void> openMedicine(BuildContext context, int id) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => MedicineDetailScreen(id: id)));

final _logsProvider = StreamProvider.autoDispose.family<List<MedicineLog>, int>(
  (ref, id) => ref.watch(medicineDaoProvider).watchLogsForMedicine(id),
);

/// Everything about one medicine: how it is taken, its stock, every past
/// dose by month, and Edit, Archive and Delete in plain sight.
class MedicineDetailScreen extends ConsumerStatefulWidget {
  const MedicineDetailScreen({super.key, required this.id});
  final int id;

  @override
  ConsumerState<MedicineDetailScreen> createState() =>
      _MedicineDetailScreenState();
}

class _MedicineDetailScreenState extends ConsumerState<MedicineDetailScreen> {
  /// Deleted here; the page is on its way out.
  bool _leaving = false;

  Future<void> _delete(Medicine medicine) async {
    final confirmed = await AscentDialog.confirm(
      context: context,
      title: 'Remove ${medicine.name}?',
      content:
          'This removes the medicine, dose history, and linked reminders and tasks. You can undo immediately afterwards. Archive the schedule if you want to keep its history long term.',
      confirmLabel: 'Remove',
      cancelLabel: 'Keep medicine',
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    _leaving = true;
    // Outlives this page, for what Undo has to say.
    final root = Navigator.of(context, rootNavigator: true).context;
    try {
      final restore = await ref
          .read(medicineServiceProvider)
          .removeWithUndo(medicine.id);
      if (mounted) {
        AscentSnackBar.undo(
          context,
          message: '${medicine.name} removed',
          onUndo: () async {
            try {
              await restore();
            } catch (_) {
              if (root.mounted) {
                AscentSnackBar.error(
                  root,
                  message: 'Could not restore this medicine.',
                );
              }
            }
          },
        );
        Navigator.of(context).pop();
      }
    } catch (_) {
      _leaving = false;
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not remove this medicine. Try again.',
        );
      }
    }
  }

  Future<void> _refill(Medicine medicine) async {
    try {
      await ref.read(medicineServiceProvider).scheduleRefillReminder(medicine);
      if (!mounted) return;
      AscentSnackBar.show(
        context,
        message: 'Refill reminder set for ${medicine.name}',
        icon: AppIcons.notificationsActive,
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not set the refill reminder',
        );
      }
    }
  }

  Future<void> _archive(Medicine medicine) async {
    final service = ref.read(medicineServiceProvider);
    final revision = service.db.workspaceRevision;
    try {
      await service.updateMedicine(medicine.id, active: !medicine.isActive);
      if (!mounted) return;
      AscentSnackBar.undo(
        context,
        message: medicine.isActive
            ? 'Paused. Reminders are off and history is kept.'
            : 'Resumed. Reminders are back on.',
        onUndo: () async {
          // Another account's data may be open by now.
          if (revision != service.db.workspaceRevision) return;
          try {
            await service.updateMedicine(
              medicine.id,
              active: medicine.isActive,
            );
          } catch (_) {
            // Deleted since; nothing to put back.
          }
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not update it.');
      }
    }
  }

  /// Stock line: how much is left, how long it lasts, restock and refill.
  Widget _stock(Medicine medicine) {
    final g = context.glass;
    final info = refillInfo(medicine, DateTime.now());
    Future<void> setCount({required bool add}) async {
      final n = await showAscentFrostedDialog<int>(
        context: context,
        builder: (_) => _StockDialog(
          title: add ? 'How many did you get?' : 'How many do you have?',
          unit: medicine.type,
        ),
      );
      if (n == null || !mounted) return;
      final service = ref.read(medicineServiceProvider);
      final before = medicine.stockCount;
      await service.setStock(medicine.id, add ? (before ?? 0) + n : n);
      if (!mounted) return;
      showUndoSnackbar(
        context,
        message: add ? 'Restocked $n' : 'Tracking stock',
        onUndo: () => service.setStock(medicine.id, before),
      );
    }

    if (info == null) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.s8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AscentButton.ghost(
            key: ValueKey('medicine_track_stock_${medicine.id}'),
            label: 'Track stock',
            icon: AppIcons.inventory2,
            compact: true,
            onPressed: () => setCount(add: false),
          ),
        ),
      );
    }
    final unit = switch (medicine.type) {
      'syrup' || 'kadha' => 'ml',
      'globules' => 'pills',
      'churna' || 'powder' => 'servings',
      final t when t.endsWith('s') => t,
      final t => '${t}s',
    };
    final line = info.coversCourse
        ? '${info.left} $unit left · enough for this course'
        : info.daysLeft == 0
        ? 'Out of stock · refill today'
        : '${info.left} $unit left · lasts ${info.daysLeft} day${info.daysLeft == 1 ? '' : 's'} (until ${DateFormat.E().format(info.runsOut)})';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                AppIcons.inventory2,
                size: 16,
                color: info.low ? g.coral : g.inkSecondary,
              ),
              const SizedBox(width: AppSpace.s8),
              Expanded(
                child: Text(
                  line,
                  key: ValueKey('medicine_stock_${medicine.id}'),
                  style: AscentTextStyles.caption.copyWith(
                    color: info.low ? g.coral : g.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              AscentButton.secondary(
                key: ValueKey('medicine_restock_${medicine.id}'),
                label: 'Restock',
                icon: AppIcons.add,
                onPressed: () => setCount(add: true),
              ),
              AscentButton.ghost(
                key: ValueKey('medicine_log_cost_${medicine.id}'),
                label: 'Log cost',
                icon: AppIcons.accountBalanceWallet,
                compact: true,
                onPressed: () => context.push('/money'),
              ),
              if (info.low)
                AscentButton.tonal(
                  key: ValueKey('medicine_refill_${medicine.id}'),
                  label: 'Remind me to refill',
                  icon: AppIcons.alarmAdd,
                  compact: true,
                  onPressed: () => _refill(medicine),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allMedicinesStreamProvider);
    final medicine = all.value?.where((m) => m.id == widget.id).firstOrNull;
    return AscentScaffold(
      backdrop: BackdropTone.care,
      title: medicine?.name ?? 'Medicine',
      showFeatureHelp: false,
      body: medicine != null
          ? _page(medicine)
          : all.isLoading || _leaving
          ? const ListSkeleton()
          : all.hasError
          ? Center(
              child: AscentButton.ghost(
                label: 'Couldn’t load it. Try again',
                onPressed: () => ref.invalidate(allMedicinesStreamProvider),
              ),
            )
          : Center(
              child: Text(
                'This medicine was removed.',
                style: AscentTextStyles.body.copyWith(
                  color: context.tokens.labelSecondary,
                ),
              ),
            ),
    );
  }

  Widget _page(Medicine m) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final logs = ref.watch(_logsProvider(m.id));
    final past =
        [
          for (final l in logs.value ?? const <MedicineLog>[])
            if (l.isTaken ||
                (occ.doseTime(l.dateStr, l.timeSlot)?.isBefore(now) ?? false))
              l,
        ]..sort(
          (a, b) => '${b.dateStr}/${b.timeSlot}'.compareTo(
            '${a.dateStr}/${a.timeSlot}',
          ),
        );
    // A skipped dose is stored as taken with a reason.
    final taken = past.where((l) => l.isTaken && l.skipReason == null).length;
    final scheduledDays = {for (final l in past) l.dateStr};
    final takenDays = {
      for (final l in past)
        if (l.isTaken && l.skipReason == null) l.dateStr,
    };
    final months = <String, List<MedicineLog>>{};
    for (final l in past) {
      (months[l.dateStr.substring(0, 7)] ??= []).add(l);
    }
    final start = DateTime(
      m.startDate.year,
      m.startDate.month,
      m.startDate.day,
    );
    final end = lastDay(m) ?? start;
    final left = end.difference(today).inDays;
    return CustomScrollView(
      key: const ValueKey('medicine_detail'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(AppSpace.s16),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: CalmSummary(
                  numbers: [
                    if (!m.isActive)
                      ('–', 'Paused')
                    else if (today.isBefore(start))
                      (DateFormat('d MMM').format(start), 'Starts')
                    else if (left < 0)
                      ('Done', 'Course')
                    else
                      (
                        '${m.durationDays - left}/${m.durationDays}',
                        'Day of course',
                      ),
                    if (logs.hasValue)
                      (
                        '${takenDays.length}/${scheduledDays.length}',
                        'Days taken',
                      ),
                    if (logs.hasValue) ('$taken/${past.length}', 'Doses taken'),
                    if (daysLeft(m) case final d?) ('$d', 'Days of stock'),
                  ],
                ),
              ),
              if (!m.isActive) ...[
                const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
                SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s14,
                      vertical: AppSpace.s10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.tokens.lineFaint),
                    ),
                    child: Text(
                      'This medicine is paused. Reminders are off until you tap Resume; all dose history is kept.',
                      style: AscentTextStyles.meta.copyWith(
                        color: context.tokens.labelSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
              SliverToBoxAdapter(child: _facts(m, start, end)),
              if (m.isActive && left >= 0 && left <= 3)
                SliverToBoxAdapter(child: _ending(m, left)),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s16)),
              SliverToBoxAdapter(
                child: Wrap(
                  spacing: AppSpace.s8,
                  runSpacing: AppSpace.s8,
                  children: [
                    AscentButton.tonal(
                      key: const ValueKey('medicine_edit'),
                      label: 'Edit',
                      icon: AppIcons.edit,
                      onPressed: () => showMedicineForm(context, medicine: m),
                    ),
                    AscentButton.secondary(
                      key: const ValueKey('medicine_archive'),
                      label: m.isActive ? 'Pause' : 'Resume',
                      icon: m.isActive ? AppIcons.pause : AppIcons.playArrow,
                      onPressed: () => _archive(m),
                    ),
                    AscentButton.secondary(
                      key: const ValueKey('medicine_detail_summary'),
                      label: 'Summary',
                      icon: AppIcons.barChart,
                      onPressed: () =>
                          openMedicineSummary(context, focusMedicineId: m.id),
                    ),
                    AscentButton.destructive(
                      key: const ValueKey('medicine_delete'),
                      label: 'Delete',
                      icon: AppIcons.deleteOutline,
                      onPressed: () => _delete(m),
                    ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s16)),
              if (logs.hasError)
                SliverToBoxAdapter(
                  child: AscentButton.ghost(
                    label: 'Couldn’t load its history. Try again',
                    onPressed: () => ref.invalidate(_logsProvider(m.id)),
                  ),
                )
              else if (logs.hasValue && past.isEmpty)
                SliverToBoxAdapter(
                  child: Text(
                    'Past doses will be listed here.',
                    style: AscentTextStyles.meta.copyWith(
                      color: context.tokens.labelSecondary,
                    ),
                  ),
                ),
              CalmGroups(
                groups: [
                  for (final (i, e) in months.entries.indexed)
                    CalmGroup(
                      id: e.key,
                      title: DateFormat(
                        'MMMM y',
                      ).format(DateTime.parse('${e.key}-01')),
                      count: e.value.length,
                      folded: i > 0,
                      row: (_, i) => _dose(e.value[i]),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editPastDose(MedicineLog l) async {
    final st = resolveDoseStatus(l, DateTime.now());
    final choice = await showAscentActionMenu<String>(
      context: context,
      title:
          '${DateFormat('EEE d MMM').format(DateTime.parse(l.dateStr))}, ${MedicineService.formatTimeSlot(l.timeSlot).toLowerCase()}',
      actions: [
        if (st != DoseStatus.taken)
          const AscentAction('taken', 'Mark as taken', AppIcons.check),
        if (st != DoseStatus.missed &&
            st != DoseStatus.upcoming &&
            st != DoseStatus.due)
          const AscentAction('missed', 'Mark as missed', AppIcons.undo),
        if (st != DoseStatus.skipped)
          const AscentAction('skipped', 'Mark as skipped', AppIcons.skipNext),
      ],
    );
    if (!mounted || choice == null) return;
    final service = ref.read(medicineServiceProvider);
    if (choice == 'taken') {
      await service.toggleDose(l.id, true);
    } else if (choice == 'missed') {
      await service.toggleDose(l.id, false);
    } else if (choice == 'skipped') {
      await service.skipDose(l.id, reason: 'Skipped by user');
    }
    ref.invalidate(buddyPulseProvider);
    if (mounted) {
      AscentSnackBar.show(context, message: 'Dose status updated.');
    }
  }

  Widget _dose(MedicineLog l) {
    final t = context.tokens;
    final st = resolveDoseStatus(l, DateTime.now());
    final isMissed = st == DoseStatus.missed;
    final isTaken = st == DoseStatus.taken;
    final isSkipped = st == DoseStatus.skipped;
    final isDue = st == DoseStatus.due;
    final said = isSkipped
        ? 'Skipped'
        : isMissed
        ? 'Missed'
        : isDue
        ? 'Due now'
        : !isTaken
        ? 'Upcoming'
        : l.takenAt == null
        ? 'Taken'
        : 'Taken ${DateFormat('h:mm a').format(l.takenAt!).toLowerCase()}';
    final pillColor = isMissed
        ? t.warning
        : isTaken
        ? t.success
        : isDue
        ? t.care
        : isSkipped
        ? t.labelTertiary
        : t.labelSecondary;
    return GroupedRow(
      key: ValueKey('medicine_past_${l.id}'),
      onTap: () => _editPastDose(l),
      title:
          '${DateFormat('EEE d MMM').format(DateTime.parse(l.dateStr))}, ${MedicineService.formatTimeSlot(l.timeSlot).toLowerCase()}',
      subtitle: l.skipReason ?? (isMissed ? 'Tap to update status' : null),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: pillColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          said,
          style: AscentTextStyles.caption.copyWith(
            color: pillColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _facts(Medicine m, DateTime start, DateTime end) {
    final t = context.tokens;
    final plan = ref
        .watch(carePlansProvider)
        .value
        ?.where((p) => p.id == m.carePlanId)
        .firstOrNull;
    final system = MedicineSystem.from(m.system);
    final times = timesOf(
      m,
    ).map((x) => MedicineService.formatTimeSlot(x).toLowerCase()).join(', ');
    Widget fact(String name, String value) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          Text(value, style: AscentTextStyles.row.copyWith(color: t.label)),
        ],
      ),
    );
    return AscentCard.solid(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          fact('Dose', m.dosage),
          fact('When', switch (m.everyDays) {
            1 => '$times, daily',
            2 => '$times, every other day',
            7 => '$times, ${DateFormat.EEEE().format(start)}s',
            final n => '$times, every $n days',
          }),
          fact(
            'Course',
            '${DateFormat('d MMM').format(start)} to ${DateFormat('d MMM y').format(end)}',
          ),
          if (m.instructions.isNotEmpty) fact('Notes', m.instructions),
          if (m.purpose.isNotEmpty) fact('Helps with', m.purpose),
          if (plan != null)
            fact(
              'Care plan',
              plan.title == 'Medicines for ${plan.person}'
                  ? 'For ${plan.person}'
                  : plan.person == 'My care'
                  ? plan.title
                  : '${plan.person} · ${plan.title}',
            ),
          fact(
            'Kind',
            [system.label, if (m.type.isNotEmpty) m.type].join(' · '),
          ),
          if (m.isActive) _stock(m),
        ],
      ),
    );
  }

  Widget _ending(Medicine m, int left) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s12),
    child: AscentCard.solid(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            left == 0
                ? 'The course ends today.'
                : left == 1
                ? 'The course ends tomorrow.'
                : 'The course ends in $left days.',
            style: AscentTextStyles.row.copyWith(color: context.tokens.label),
          ),
          const SizedBox(height: AppSpace.s8),
          AscentButton.secondary(
            key: const ValueKey('medicine_ending_refill'),
            label: 'Remind me to refill',
            icon: AppIcons.alarmAdd,
            onPressed: () => _refill(m),
          ),
        ],
      ),
    ),
  );
}

/// Asks for a whole number of units (tablets, ml…).
class _StockDialog extends StatefulWidget {
  const _StockDialog({required this.title, required this.unit});
  final String title;
  final String unit;

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  int? get _value {
    final n = int.tryParse(_c.text.trim());
    return n == null || n < 0 || n > 100000 ? null : n;
  }

  @override
  Widget build(BuildContext context) => AscentDialog(
    title: widget.title,
    contentWidget: AppTextField(
      key: const ValueKey('medicine_stock_field'),
      controller: _c,
      autofocus: true,
      keyboardType: TextInputType.number,
      hintText: widget.unit == 'syrup' ? 'e.g. 100 ml' : 'e.g. 15',
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_value != null) Navigator.pop(context, _value);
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
            key: const ValueKey('medicine_stock_save'),
            label: 'Save',
            compact: true,
            onPressed: _value == null
                ? null
                : () => Navigator.pop(context, _value),
          ),
        ],
      ),
    ],
  );
}
