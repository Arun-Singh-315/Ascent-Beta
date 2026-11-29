import 'package:flutter/material.dart';

import '../../shared/widgets/scroll_card.dart';
import 'package:flutter/services.dart';

import '../../app/theme/brand_palette.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/glass_card.dart';
import '../../shared/widgets/group_header.dart';

/// Where a dose stands right now.
enum DoseState {
  /// Taken.
  taken,

  /// More than an hour past its time and not taken.
  late,

  /// Its time has come (within the last hour).
  due,

  /// Still ahead.
  later,
}

int _minutes(String slot) {
  final parts = slot.split(':');
  return (int.tryParse(parts.first) ?? 0) * 60 +
      (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
}

DoseState doseState(MedicineLog log, DateTime now) {
  if (log.isTaken) return DoseState.taken;
  final diff = now.hour * 60 + now.minute - _minutes(log.timeSlot);
  if (diff < 0) return DoseState.later;
  return diff > 60 ? DoseState.late : DoseState.due;
}

/// The dose to act on now: the earliest late or due one, else the next.
MedicineLog? nextDose(List<MedicineLog> logs, DateTime now) {
  final open = logs.where((l) => !l.isTaken).toList()
    ..sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
  return open.firstOrNull;
}

Color medicineTint(BuildContext context) =>
    BrandPalette.pillarTint('medicine', dark: context.glass.isDark);

/// The big Today card (the Promise style): the dose to take now in large
/// type, a dot per dose today, and one Take button.
class MedicineTodayHero extends StatelessWidget {
  const MedicineTodayHero({
    super.key,
    required this.logs,
    required this.byId,
    required this.updating,
    required this.onTake,
    required this.onSnooze,
  });
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final Set<int> updating;
  final ValueChanged<MedicineLog> onTake;
  final ValueChanged<MedicineLog> onSnooze;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final tint = medicineTint(context);
    final now = DateTime.now();
    final taken = logs.where((l) => l.isTaken).length;
    final late = logs.where((l) => doseState(l, now) == DoseState.late).length;
    final next = nextDose(logs, now);
    final med = next == null ? null : byId[next.medicineId];
    final state = next == null ? DoseState.taken : doseState(next, now);
    final String title;
    final String line;
    Color lineColor = g.inkSecondary;
    if (logs.isEmpty) {
      title = 'No doses today';
      line = 'Your medicines rest today.';
    } else if (next == null || med == null) {
      title = 'All doses taken';
      line = 'Well done. See you tomorrow.';
    } else {
      final time = MedicineService.formatTimeSlot(next.timeSlot);
      title = state == DoseState.later ? 'Next: ${med.name}' : med.name;
      switch (state) {
        case DoseState.late:
          line = 'Late · $time · ${med.dosage}';
          lineColor = g.warningInk;
        case DoseState.due:
          line = 'Due now · $time · ${med.dosage}';
          lineColor = g.actionInk;
        default:
          line = '$time · ${med.dosage}';
      }
    }
    final canTake =
        next != null &&
        med != null &&
        (state == DoseState.due || state == DoseState.late);
    final busy = next != null && updating.contains(next.id);
    return GlassCard(
      key: const ValueKey('medicine_hero'),
      padding: const EdgeInsets.all(AppSpace.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.medication_outlined, size: 18, color: tint),
              ),
              const SizedBox(width: AppSpace.s8),
              Expanded(
                child: Text(
                  logs.isEmpty
                      ? 'Today'
                      : 'Today · $taken of ${logs.length} taken',
                  style: AscentTextStyles.caption.copyWith(
                    color: g.inkSecondary,
                  ),
                ),
              ),
              if (late > 0)
                Text(
                  '$late late',
                  style: AscentTextStyles.caption.copyWith(color: g.warningInk),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s8),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.pageTitle.copyWith(color: g.ink),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            line,
            style: AscentTextStyles.supportingText.copyWith(color: lineColor),
          ),
          if (logs.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s16),
            Semantics(
              label: '$taken of ${logs.length} doses taken today',
              child: ExcludeSemantics(
                // Up to 10 doses read as dots; more become one slim bar
                // so the line never wraps.
                child: logs.length <= 10
                    ? Wrap(
                        spacing: AppSpace.s8,
                        runSpacing: AppSpace.s8,
                        children: [
                          for (final l in logs)
                            _DoseDot(
                              state: doseState(l, now),
                              isNext: l == next,
                            ),
                        ],
                      )
                    : Row(
                        key: const ValueKey('medicine_dose_bar'),
                        children: [
                          for (final (i, l) in logs.indexed) ...[
                            if (i > 0) const SizedBox(width: 3),
                            Expanded(
                              child: _DoseTick(state: doseState(l, now)),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
          if (canTake) ...[
            const SizedBox(height: AppSpace.s16),
            _Buttons(
              take: AscentButton.primary(
                key: const ValueKey('medicine_hero_take'),
                label: 'Take',
                icon: Icons.check_rounded,
                expanded: true,
                loading: busy,
                onPressed: busy ? null : () => onTake(next),
              ),
              snooze: AscentButton.secondary(
                key: const ValueKey('medicine_hero_snooze'),
                label: 'Snooze',
                expanded: true,
                onPressed: busy ? null : () => onSnooze(next),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.take, required this.snooze});
  final Widget take, snooze;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          take,
          const SizedBox(height: AppSpace.s8),
          snooze,
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 3, child: take),
        const SizedBox(width: AppSpace.s8),
        Expanded(flex: 2, child: snooze),
      ],
    );
  }
}

class _DoseDot extends StatelessWidget {
  const _DoseDot({required this.state, required this.isNext});
  final DoseState state;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final tint = medicineTint(context);
    final (Color fill, Color? ring) = switch (state) {
      DoseState.taken => (tint, null),
      DoseState.late => (Colors.transparent, g.warningInk),
      DoseState.due => (Colors.transparent, g.actionInk),
      DoseState.later => (
        g.inkMuted.withValues(alpha: isNext ? .0 : .16),
        isNext ? g.inkMuted : null,
      ),
    };
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: ring == null ? null : Border.all(color: ring, width: 1.6),
      ),
    );
  }
}

class _DoseTick extends StatelessWidget {
  const _DoseTick({required this.state});
  final DoseState state;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final color = switch (state) {
      DoseState.taken => medicineTint(context),
      DoseState.late => g.warningInk,
      DoseState.due => g.actionInk,
      DoseState.later => g.inkMuted.withValues(alpha: .22),
    };
    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

/// Doses due now or late in [logs] (what "Take all" takes).
List<MedicineLog> dueDoses(List<MedicineLog> logs, DateTime now) => [
  for (final l in logs)
    if (doseState(l, now) == DoseState.due ||
        doseState(l, now) == DoseState.late)
      l,
];

/// Today's doses grouped the way a prescription reads: each course (a care
/// plan such as "Fever") together, with "Take all" for what is due, then
/// anything on its own by part of the day. One card; long days scroll
/// inside it so the screen stays still.
class MedicineDoseList extends StatelessWidget {
  const MedicineDoseList({
    super.key,
    required this.logs,
    required this.byId,
    required this.updating,
    required this.onToggle,
    required this.onMore,
    this.careLine,
    this.courseOf,
    this.onTakeAll,
    this.fill = false,
  });
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final Set<int> updating;
  final ValueChanged<MedicineLog> onToggle;
  final void Function(MedicineLog, Medicine) onMore;
  final String? Function(Medicine)? careLine;

  /// The course a medicine belongs to ("Fever"), or null.
  final String? Function(Medicine)? courseOf;
  final ValueChanged<List<MedicineLog>>? onTakeAll;

  /// Fill the height given (inside an Expanded) and scroll inside.
  final bool fill;

  static const parts = ['Morning', 'Afternoon', 'Evening', 'Night'];

  static String partOf(String slot) {
    final h = int.tryParse(slot.split(':').first) ?? 0;
    if (h >= 5 && h < 12) return 'Morning';
    if (h >= 12 && h < 17) return 'Afternoon';
    if (h >= 17 && h < 21) return 'Evening';
    return 'Night';
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final now = DateTime.now();
    IconData icon(String p) => switch (p) {
      'Morning' => Icons.wb_twilight_rounded,
      'Afternoon' => Icons.wb_sunny_outlined,
      'Evening' => Icons.nightlight_outlined,
      'Night' => Icons.bedtime_outlined,
      _ => Icons.medication_liquid_outlined,
    };
    Color tint(String p) => switch (p) {
      'Morning' => g.amber,
      'Afternoon' => g.actionInk,
      'Evening' => BrandPalette.pillarTint('mind', dark: g.isDark),
      'Night' => BrandPalette.pillarTint('assistant', dark: g.isDark),
      _ => medicineTint(context),
    };
    // Courses first, then loose doses by part of the day.
    final courses = <String, List<MedicineLog>>{};
    final loose = <String, List<MedicineLog>>{};
    for (final l in logs) {
      final m = byId[l.medicineId];
      if (m == null) continue;
      final c = courseOf?.call(m);
      if (c != null) {
        (courses[c] ??= []).add(l);
      } else {
        (loose[partOf(l.timeSlot)] ??= []).add(l);
      }
    }
    final groups = <(String, List<MedicineLog>, bool)>[
      for (final e in courses.entries) (e.key, e.value, true),
      for (final p in parts)
        if (loose[p] case final l?) (p, l, false),
    ];
    final rows = <Widget>[];
    for (final (gi, (title, items, course)) in groups.indexed) {
      if (gi > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s8),
            child: Divider(height: 1, color: g.line),
          ),
        );
      }
      final due = dueDoses(items, now);
      final taken = items.where((l) => l.isTaken).length;
      // Care notes shared by every dose in the group ("After food") show
      // once under the heading, not under each row.
      final notes = {
        for (final l in items) byId[l.medicineId]?.instructions.trim() ?? '',
      };
      final shared = notes.length == 1 && notes.first.isNotEmpty
          ? notes.first
          : null;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpace.s4,
            bottom: AppSpace.s4,
            right: AppSpace.s8,
          ),
          child: Row(
            children: [
              Expanded(
                child: GroupHeader(
                  key: ValueKey('dose_group_$title'),
                  icon: icon(course ? '' : title),
                  tint: tint(course ? '' : title),
                  title: course ? '$title · $taken/${items.length}' : title,
                  count: course ? null : items.length,
                ),
              ),
              if (onTakeAll != null && due.length > 1)
                AscentButton.primary(
                  key: ValueKey('dose_take_all_$title'),
                  label: 'Take all ${due.length}',
                  compact: true,
                  onPressed: () => onTakeAll!(due),
                ),
            ],
          ),
        ),
      );
      if (shared != null && items.length > 1) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 42, bottom: AppSpace.s4),
            child: Text(
              shared,
              key: ValueKey('dose_group_note_$title'),
              style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
            ),
          ),
        );
      }
      for (final log in items) {
        if (byId[log.medicineId] case final m?) {
          rows.add(
            _DoseRow(
              key: ValueKey('medicine_dose_${log.id}'),
              log: log,
              medicine: m,
              busy: updating.contains(log.id),
              careLine: course ? null : careLine?.call(m),
              showNote: shared == null || items.length == 1,
              onToggle: () => onToggle(log),
              onMore: () => onMore(log, m),
            ),
          );
        }
      }
    }
    return GlassCard(
      key: const ValueKey('medicine_today_board'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s12,
        AppSpace.s8,
        AppSpace.s8,
      ),
      child: fill
          ? ScrollCard(
              bare: true,
              fill: true,
              divider: false,
              fadeColor: g.surface,
              itemCount: rows.length,
              itemBuilder: (_, i) => rows[i],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
    );
  }
}

class _DoseRow extends StatelessWidget {
  const _DoseRow({
    super.key,
    required this.log,
    required this.medicine,
    required this.busy,
    required this.onToggle,
    required this.onMore,
    this.careLine,
    this.showNote = true,
  });
  final MedicineLog log;
  final bool showNote;
  final Medicine medicine;
  final bool busy;
  final String? careLine;
  final VoidCallback onToggle, onMore;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final tint = medicineTint(context);
    final state = doseState(log, DateTime.now());
    final time = MedicineService.formatTimeSlot(log.timeSlot);
    final (String status, Color statusColor) = switch (state) {
      DoseState.taken => (
        log.takenAt == null
            ? 'Taken'
            : 'Taken ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(log.takenAt!))}',
        g.successInk,
      ),
      DoseState.late => ('Late', g.warningInk),
      DoseState.due => ('Due now', g.actionInk),
      DoseState.later => ('', g.inkSecondary),
    };
    final ring = switch (state) {
      DoseState.taken => tint,
      DoseState.late => g.warningInk,
      DoseState.due => g.actionInk,
      DoseState.later => g.inkMuted.withValues(alpha: .6),
    };
    return Padding(
      padding: const EdgeInsets.only(left: 42),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    medicine.name,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: state == DoseState.taken ? g.inkSecondary : g.ink,
                    ),
                  ),
                  if (careLine != null)
                    Text(
                      careLine!,
                      style: AscentTextStyles.caption.copyWith(
                        color: g.inkMuted,
                      ),
                    ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '$time · ${medicine.dosage}'),
                        if (status.isNotEmpty)
                          TextSpan(
                            text: ' · $status',
                            style: TextStyle(color: statusColor),
                          ),
                      ],
                    ),
                    style: AscentTextStyles.caption.copyWith(
                      color: g.inkSecondary,
                    ),
                  ),
                  if (showNote && medicine.instructions.isNotEmpty)
                    Text(
                      medicine.instructions,
                      style: AscentTextStyles.caption.copyWith(
                        color: g.inkMuted,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (state == DoseState.late || state == DoseState.due)
            IconButton(
              key: ValueKey('medicine_dose_more_${log.id}'),
              tooltip: 'Snooze or skip',
              icon: Icon(Icons.more_horiz_rounded, color: g.inkMuted),
              onPressed: onMore,
            ),
          Semantics(
            button: true,
            checked: state == DoseState.taken,
            label: state == DoseState.taken
                ? '${medicine.name} taken, undo'
                : 'Mark ${medicine.name} taken',
            child: InkResponse(
              key: ValueKey('medicine_dose_check_${log.id}'),
              radius: 24,
              onTap: busy
                  ? null
                  : state == DoseState.later
                  ? () {
                      HapticFeedback.selectionClick();
                      AscentSnackBar.show(
                        context,
                        message: 'Scheduled for $time. You can take it then.',
                        icon: Icons.schedule_rounded,
                      );
                    }
                  : onToggle,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: state == DoseState.taken
                          ? tint
                          : Colors.transparent,
                      border: Border.all(color: ring, width: 1.6),
                    ),
                    child: state == DoseState.taken
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          )
                        : state == DoseState.later
                        ? Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: g.inkMuted,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
