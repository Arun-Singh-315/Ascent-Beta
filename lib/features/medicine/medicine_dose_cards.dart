import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'medicine_today.dart';

/// Today's medicine as dose cards: one card per time with the medicines
/// due then as single quiet lines and one "Take all" button. The card to
/// act on is open; taken and later ones fold to one line. Built for
/// several medicines at once (a course of 5-6 stays calm).
class MedicineDoseCards extends StatefulWidget {
  const MedicineDoseCards({
    super.key,
    required this.logs,
    required this.byId,
    required this.updating,
    required this.onToggle,
    required this.onTakeAll,
    required this.onMenu,
    this.onLater,
    this.forWhom,
  });

  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final Set<int> updating;
  final ValueChanged<MedicineLog> onToggle;
  final ValueChanged<List<MedicineLog>> onTakeAll;
  final void Function(MedicineLog, Medicine) onMenu;

  /// "Remind me later" for a time's doses (10 min or 1 hour).
  final void Function(List<MedicineLog>, Duration)? onLater;

  /// "For Mom" when a medicine is someone else's; null for your own.
  final String? Function(Medicine)? forWhom;

  @override
  State<MedicineDoseCards> createState() => _MedicineDoseCardsState();
}

class _MedicineDoseCardsState extends State<MedicineDoseCards> {
  /// Slots the user opened or closed by hand (overrides the default).
  final Map<String, bool> _open = {};

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final slots = <String, List<MedicineLog>>{};
    for (final l in widget.logs) {
      if (widget.byId.containsKey(l.medicineId)) {
        (slots[l.timeSlot] ??= []).add(l);
      }
    }
    final ordered = slots.keys.toList()..sort();
    final taken = widget.logs.where((l) => l.isTaken).length;
    final total = widget.logs.length;
    // The card to act on: the first time that still has something to take.
    final current = ordered
        .where((s) => slots[s]!.any((l) => !l.isTaken))
        .firstOrNull;
    // The next time still ahead gets "in 45 min" instead of "Later".
    final nextLater = ordered
        .where(
          (s) => slots[s]!.every((l) => doseState(l, now) == DoseState.later),
        )
        .firstOrNull;

    return Column(
      key: const ValueKey('medicine_dose_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: taken == total ? 'All taken' : '$taken of $total',
                      style: AscentTextStyles.homeTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                    TextSpan(
                      text: taken == total ? ' today' : ' taken today',
                      style: AscentTextStyles.row.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
                key: const ValueKey('medicine_summary'),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : taken / total,
                  minHeight: 4,
                  backgroundColor: t.separator,
                  color: taken == total ? t.success : t.care,
                ),
              ),
            ],
          ),
        ),
        for (final s in ordered)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _DoseCard(
              slot: s,
              logs: slots[s]!,
              byId: widget.byId,
              updating: widget.updating,
              now: now,
              open: _open[s] ?? s == current,
              onOpen: (v) {
                HapticFeedback.selectionClick();
                setState(() => _open[s] = v);
              },
              onToggle: widget.onToggle,
              onTakeAll: widget.onTakeAll,
              onMenu: widget.onMenu,
              onLater: widget.onLater,
              forWhom: widget.forWhom,
              next: s == nextLater,
            ),
          ),
      ],
    );
  }
}

class _DoseCard extends StatelessWidget {
  const _DoseCard({
    required this.slot,
    required this.logs,
    required this.byId,
    required this.updating,
    required this.now,
    required this.open,
    required this.onOpen,
    required this.onToggle,
    required this.onTakeAll,
    required this.onMenu,
    required this.forWhom,
    this.onLater,
    this.next = false,
  });

  final String slot;
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final Set<int> updating;
  final DateTime now;
  final bool open;
  final ValueChanged<bool> onOpen;
  final ValueChanged<MedicineLog> onToggle;
  final ValueChanged<List<MedicineLog>> onTakeAll;
  final void Function(MedicineLog, Medicine) onMenu;
  final String? Function(Medicine)? forWhom;
  final void Function(List<MedicineLog>, Duration)? onLater;

  /// The next time still ahead today.
  final bool next;

  static String _span(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    return h == 0 ? '$m min' : (m == 0 ? '$h h' : '$h h $m min');
  }

  Future<void> _later(BuildContext context, List<MedicineLog> due) async {
    final pick = await showAscentActionMenu<Duration>(
      context: context,
      title: 'Remind me',
      actions: const [
        AscentAction(Duration(minutes: 10), 'In 10 minutes', AppIcons.snooze),
        AscentAction(Duration(minutes: 30), 'In 30 minutes', AppIcons.snooze),
        AscentAction(Duration(hours: 1), 'In 1 hour', AppIcons.snooze),
      ],
    );
    if (pick != null) onLater?.call(due, pick);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final time = MedicineService.formatTimeSlot(slot).toLowerCase();
    final slotAt = DateTime(
      now.year,
      now.month,
      now.day,
      int.parse(slot.split(':')[0]),
      int.parse(slot.split(':')[1]),
    );
    final states = [for (final l in logs) doseState(l, now)];
    final taken = states.where((s) => s == DoseState.taken).length;
    final allTaken = taken == logs.length;
    final due = [
      for (final l in logs)
        if (doseState(l, now) case DoseState.due || DoseState.late) l,
    ];
    // A "remind me later" on every dose still due shows when it comes back.
    final snoozedTo =
        due.isNotEmpty &&
            due.every((l) => l.snoozedUntil?.isAfter(now) ?? false)
        ? due.map((l) => l.snoozedUntil!).reduce((a, b) => a.isAfter(b) ? a : b)
        : null;
    final (String status, Color color) = allTaken
        ? ('Done', t.success)
        : snoozedTo != null
        ? (
            'Reminder at ${DateFormat('h:mm a').format(snoozedTo).toLowerCase()}',
            t.action,
          )
        : states.contains(DoseState.late)
        ? ('${_span(now.difference(slotAt).inMinutes)} late', t.warning)
        : states.contains(DoseState.due)
        ? ('Due now', t.action)
        : next
        ? (
            'in ${_span(slotAt.difference(now).inMinutes + 1)}',
            t.labelSecondary,
          )
        : ('Later', t.labelTertiary);
    final notes = {
      for (final l in logs) byId[l.medicineId]?.instructions.trim() ?? '',
    };
    final shared = notes.length == 1 && notes.first.isNotEmpty
        ? notes.first.toLowerCase()
        : null;
    final names = [for (final l in logs) byId[l.medicineId]?.name ?? ''];
    final count =
        '${logs.length} ${logs.length == 1 ? 'medicine' : 'medicines'}';
    final sub = open
        ? [count, ?shared].join(' · ')
        : allTaken
        ? '$taken taken · ${names.join(', ')}'
        : names.join(', ');

    return Material(
      key: ValueKey('medicine_slot_$slot'),
      color: t.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: t.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('medicine_slot_toggle_$slot'),
            onTap: () => onOpen(!open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: (allTaken ? t.success : t.care).withValues(
                        alpha: .12,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      allTaken ? AppIcons.check : AppIcons.medication,
                      size: 20,
                      color: allTaken ? t.success : t.care,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              time,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                              ),
                            ),
                            Text(
                              status,
                              key: ValueKey('medicine_slot_status_$slot'),
                              style: AscentTextStyles.meta.copyWith(
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Due now: one tap takes the whole time, without
                  // opening the card first.
                  if (!open && due.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    AscentSmallButton.filled(
                      key: ValueKey('medicine_slot_take_$slot'),
                      label: due.length > 1 ? 'Take all' : 'Take',
                      semanticLabel: due.length > 1
                          ? 'Take all ${due.length} medicines at $time'
                          : 'Take the $time medicine',
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        onTakeAll(due);
                      },
                    ),
                  ] else
                    Icon(
                      open
                          ? AppIcons.keyboardArrowUp
                          : AppIcons.keyboardArrowDown,
                      color: t.labelTertiary,
                    ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
            ),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(height: 1, color: t.separator, indent: 16),
                      for (final l in logs)
                        if (byId[l.medicineId] case final m?)
                          _PillRow(
                            log: l,
                            medicine: m,
                            state: doseState(l, now),
                            busy: updating.contains(l.id),
                            time: time,
                            forWhom: forWhom?.call(m),
                            onToggle: () => onToggle(l),
                            onMenu: () => onMenu(l, m),
                          ),
                      if (due.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                          child: Builder(
                            builder: (context) {
                              final take = AscentButton.primary(
                                key: ValueKey('medicine_take_all_$slot'),
                                label: due.length > 1
                                    ? 'Take all ${due.length}'
                                    : 'Take',
                                icon: AppIcons.check,
                                expanded: true,
                                onPressed: () => onTakeAll(due),
                              );
                              if (onLater == null) return take;
                              final later = AscentButton.secondary(
                                key: ValueKey('medicine_later_$slot'),
                                label: 'Later',
                                icon: AppIcons.snooze,
                                expanded: true,
                                onPressed: () => _later(context, due),
                              );
                              // Side by side; stacked when narrow or text
                              // is big.
                              final stacked =
                                  MediaQuery.sizeOf(context).width < 360 ||
                                  MediaQuery.textScalerOf(context).scale(1) >
                                      1.3;
                              return stacked
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: 10,
                                      children: [take, later],
                                    )
                                  : Row(
                                      spacing: 10,
                                      children: [
                                        Expanded(flex: 3, child: take),
                                        Expanded(flex: 2, child: later),
                                      ],
                                    );
                            },
                          ),
                        )
                      else
                        const SizedBox(height: 6),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// One medicine: pill · name · strength, and a tick. Tap for more.
class _PillRow extends StatelessWidget {
  const _PillRow({
    required this.log,
    required this.medicine,
    required this.state,
    required this.busy,
    required this.time,
    required this.onToggle,
    required this.onMenu,
    this.forWhom,
  });

  final MedicineLog log;
  final Medicine medicine;
  final DoseState state;
  final bool busy;
  final String time;
  final String? forWhom;
  final VoidCallback onToggle, onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final done = state == DoseState.taken;
    final strength = medicine.dosage.split('·').first.trim();
    final units = medicine.unitsPerDose > 1 ? ' ×${medicine.unitsPerDose}' : '';
    return InkWell(
      key: ValueKey('medicine_dose_${log.id}'),
      onTap: onMenu,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? t.success : t.care,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: medicine.name,
                            style: AscentTextStyles.row.copyWith(
                              color: done ? t.labelSecondary : t.label,
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: t.labelTertiary,
                            ),
                          ),
                          if (strength.isNotEmpty)
                            TextSpan(
                              text: '  $strength$units',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (forWhom != null)
                      Text(
                        forWhom!,
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                  ],
                ),
              ),
              Semantics(
                button: true,
                checked: done,
                label: done
                    ? '${medicine.name} taken, undo'
                    : 'Mark ${medicine.name} taken',
                excludeSemantics: true,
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
                            message:
                                'Scheduled for $time. You can take it then.',
                            icon: AppIcons.schedule,
                          );
                        }
                      : () {
                          HapticFeedback.lightImpact();
                          onToggle();
                        },
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done ? t.success : Colors.transparent,
                          border: Border.all(
                            color: done
                                ? t.success
                                : state == DoseState.later
                                ? t.separator
                                : t.labelSecondary,
                            width: 1.5,
                          ),
                        ),
                        child: done
                            ? Icon(AppIcons.check, size: 15, color: t.onAction)
                            : state == DoseState.later
                            ? Icon(
                                AppIcons.schedule,
                                size: 13,
                                color: t.labelTertiary,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
