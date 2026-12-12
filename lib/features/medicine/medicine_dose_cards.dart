import '../../shared/widgets/ascent_tick.dart';
import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_provider.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_moments.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'medicine_today.dart';

String _clock(String slot) {
  final p = slot.split(':');
  final at = DateTime(
    2000,
    1,
    1,
    int.tryParse(p.first) ?? 0,
    p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0,
  );
  return DateFormat('h:mm a').format(at).toLowerCase();
}

/// Today's medicine, calm even with a long list: one line per moment
/// ("9:00 am · Heart · 3 · Vitamin D3"), counted by moments, not pills,
/// with one tick that takes everything due then. Tap a moment for each
/// dose on its own, and Later.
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
    this.planOf,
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

  /// The care plan a medicine belongs to ("Heart"), to fold it into one
  /// name and a count.
  final String? Function(Medicine)? planOf;

  @override
  State<MedicineDoseCards> createState() => _MedicineDoseCardsState();
}

class _MedicineDoseCardsState extends State<MedicineDoseCards> {
  /// The latest logs, so an open moment panel stays current.
  late final _live = ValueNotifier<List<MedicineLog>>(widget.logs);

  @override
  void didUpdateWidget(MedicineDoseCards old) {
    super.didUpdateWidget(old);
    _live.value = widget.logs;
  }

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }

  Map<String, List<MedicineLog>> _slots(List<MedicineLog> logs) {
    final slots = <String, List<MedicineLog>>{};
    for (final l in logs) {
      if (widget.byId.containsKey(l.medicineId)) {
        (slots[l.timeSlot] ??= []).add(l);
      }
    }
    return Map.fromEntries(
      slots.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  Future<void> _later(BuildContext context, List<MedicineLog> due) async {
    final pick = await showAscentActionMenu<Duration>(
      context: context,
      title: 'Remind me',
      actions: const [
        AscentAction(Duration(minutes: 10), 'In 10 minutes', AppIcons.snooze),
        AscentAction(Duration(hours: 1), 'In 1 hour', AppIcons.schedule),
      ],
    );
    if (pick != null) widget.onLater?.call(due, pick);
  }

  void _open(String slot) {
    AscentHaptics.selectionClick();
    showAscentSheet<void>(
      context: context,
      // Inside the app the panel reads today's doses itself, so it stays
      // current whatever happens to the list behind it.
      builder: (sheet) => _hasScope
          ? Consumer(
              builder: (_, ref, _) => _panel(
                sheet,
                slot,
                ref.watch(todayMedicineLogsStreamProvider).value ?? _live.value,
              ),
            )
          : ValueListenableBuilder<List<MedicineLog>>(
              valueListenable: _live,
              builder: (_, logs, _) => _panel(sheet, slot, logs),
            ),
    );
  }

  bool get _hasScope =>
      context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
      null;

  Widget _panel(BuildContext sheet, String slot, List<MedicineLog> logs) {
    final t = sheet.tokens;
    final now = DateTime.now();
    final here = _slots(logs)[slot] ?? const <MedicineLog>[];
    final due = dueDoses(here, now);
    return Padding(
      key: ValueKey('medicine_moment_panel_$slot'),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              _clock(slot),
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
          ),
          for (final l in here)
            if (widget.byId[l.medicineId] case final m?)
              _PillRow(
                log: l,
                medicine: m,
                state: doseState(l, now),
                busy: widget.updating.contains(l.id),
                time: _clock(slot),
                forWhom: widget.forWhom?.call(m),
                onToggle: () => widget.onToggle(l),
                onMenu: () => widget.onMenu(l, m),
              ),
          if (due.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: AscentButton.primary(
                      key: ValueKey('medicine_take_all_$slot'),
                      label: due.length > 1 ? 'Take all ${due.length}' : 'Take',
                      expanded: true,
                      onPressed: () {
                        widget.onTakeAll(due);
                        Navigator.of(sheet).pop();
                      },
                    ),
                  ),
                  if (widget.onLater != null)
                    Expanded(
                      child: AscentButton.secondary(
                        key: ValueKey('medicine_later_$slot'),
                        label: 'Later',
                        icon: AppIcons.snooze,
                        expanded: true,
                        onPressed: () async {
                          Navigator.of(sheet).pop();
                          await _later(context, due);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final slots = _slots(widget.logs);
    final done = slots.values.where((l) => l.every((x) => x.isTaken)).length;
    final total = slots.length;
    return Column(
      key: const ValueKey('medicine_dose_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: done == total ? 'All done' : '$done of $total',
                  style: AscentTextStyles.homeTitle.copyWith(color: t.label),
                ),
                TextSpan(
                  text: done == total
                      ? ' for today'
                      : total == 1
                      ? ' time done today'
                      : ' times done today',
                  style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
                ),
              ],
            ),
            key: const ValueKey('medicine_summary'),
          ),
        ),
        AscentCard.solid(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, e) in slots.entries.indexed)
                _Moment(
                  key: ValueKey('medicine_slot_${e.key}'),
                  slot: e.key,
                  logs: e.value,
                  byId: widget.byId,
                  now: now,
                  last: i == slots.length - 1,
                  summary: momentSummary([
                    for (final l in e.value) ?widget.byId[l.medicineId],
                  ], widget.planOf ?? (_) => null),
                  onOpen: () => _open(e.key),
                  onTake: (due) {
                    AscentHaptics.lightImpact();
                    widget.onTakeAll(due);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One moment: its time and how it stands, what is due in a few words,
/// and one tick for all of it.
class _Moment extends StatelessWidget {
  const _Moment({
    super.key,
    required this.slot,
    required this.logs,
    required this.byId,
    required this.now,
    required this.last,
    required this.summary,
    required this.onOpen,
    required this.onTake,
  });

  final String slot;
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final DateTime now;
  final bool last;
  final String summary;
  final VoidCallback onOpen;
  final ValueChanged<List<MedicineLog>> onTake;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = dueDoses(logs, now);
    final allTaken = logs.every((l) => l.isTaken);
    final late = logs.any((l) => doseState(l, now) == DoseState.late);
    final later = !allTaken && due.isEmpty;
    final (state, tint) = allTaken
        ? ('Done', t.success)
        : late
        ? ('Late', t.warning)
        : due.isNotEmpty
        ? ('Now', t.action)
        : ('Later', t.labelTertiary);
    final notes = {
      for (final l in logs) byId[l.medicineId]?.instructions.trim() ?? '',
    };
    final note = notes.length == 1 && notes.single.isNotEmpty
        ? notes.single.toLowerCase()
        : null;
    final n = logs.length;
    final detail = [n == 1 ? '1 medicine' : '$n medicines', ?note].join(' · ');
    return InkWell(
      onTap: onOpen,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: t.separator)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            SizedBox(
              width: 78,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _clock(slot),
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.label,
                    ).copyWith(color: allTaken ? t.labelSecondary : t.label),
                  ),
                  Text(
                    state,
                    style: AscentTextStyles.meta.copyWith(color: tint),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(
                      color: allTaken ? t.labelSecondary : t.label,
                      decoration: allTaken ? TextDecoration.lineThrough : null,
                      decorationColor: t.labelTertiary,
                    ),
                  ),
                  Text(
                    detail,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              checked: allTaken,
              label: allTaken
                  ? 'All taken at ${_clock(slot)}'
                  : later
                  ? 'Due at ${_clock(slot)}'
                  : 'Take all at ${_clock(slot)}',
              excludeSemantics: true,
              child: InkResponse(
                key: ValueKey('medicine_moment_take_$slot'),
                radius: 24,
                onTap: allTaken
                    ? onOpen
                    : later
                    ? () {
                        AscentHaptics.selectionClick();
                        AscentSnackBar.show(
                          context,
                          message:
                              'Due at ${_clock(slot)}. You can take it then.',
                          icon: AppIcons.schedule,
                        );
                      }
                    : () => onTake(due),
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: AscentTick(
                      done: allTaken,
                      size: 26,
                      idleColor: later ? t.separator : t.labelSecondary,
                      child: later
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
                          AscentHaptics.selectionClick();
                          AscentSnackBar.show(
                            context,
                            message:
                                'Scheduled for $time. You can take it then.',
                            icon: AppIcons.schedule,
                          );
                        }
                      : () {
                          AscentHaptics.lightImpact();
                          onToggle();
                        },
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: AscentTick(
                        done: done,
                        size: 24,
                        idleColor: state == DoseState.later
                            ? t.separator
                            : t.labelSecondary,
                        child: state == DoseState.later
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
