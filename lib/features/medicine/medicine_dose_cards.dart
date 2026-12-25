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

  /// The day in one line: "All done for today", "Time for Iron",
  /// "Iron is late. Take it when you can", or "Next: Iron at 9:30 pm,
  /// in 3 h".
  String todayLine(Map<String, List<MedicineLog>> slots, DateTime now) {
    String names(List<MedicineLog> logs) => momentSummary([
      for (final l in logs) ?widget.byId[l.medicineId],
    ], widget.planOf ?? (_) => null);
    final open = [
      for (final e in slots.entries)
        if (!e.value.every((l) => resolveDoseStatus(l, now) == DoseStatus.taken))
          e,
    ];
    if (open.isEmpty) return 'All done for today';
    final late = [
      for (final e in open)
        if (e.value.any((l) => doseState(l, now) == DoseState.late)) e,
    ];
    if (late.isNotEmpty) {
      return late.first.value.length == 1
          ? '${names(late.first.value)} is late. Take it when you can'
          : '${names(late.first.value)} are late. Take them when you can';
    }
    final due = dueDoses([for (final e in open) ...e.value], now);
    if (due.isNotEmpty) return 'Time for ${names(due)}';
    final next = open.first;
    return 'Next: ${names(next.value)} at ${_clock(next.key)}, ${doseIn(next.key, now)}';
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

  String _dayPart(String slot) {
    final h = int.tryParse(slot.split(':').first) ?? 0;
    if (h >= 5 && h < 12) return 'Morning';
    if (h >= 12 && h < 17) return 'Afternoon';
    if (h >= 17 && h < 21) return 'Evening';
    return 'Night';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    final slots = _slots(widget.logs);
    final totalCount = widget.logs.length;
    final takenCount = widget.logs
        .where((l) => resolveDoseStatus(l, now) == DoseStatus.taken)
        .length;
    final pct = totalCount == 0
        ? 0.0
        : (takenCount / totalCount).clamp(0.0, 1.0);
    final allDue = dueDoses(widget.logs, now);
    final nextOpen = slots.entries
        .where(
          (e) => e.value.any((l) {
            final st = resolveDoseStatus(l, now);
            return st == DoseStatus.upcoming || st == DoseStatus.due;
          }),
        )
        .firstOrNull;

    return Column(
      key: const ValueKey('medicine_dose_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Progress Summary Card (approved Medicine Today v2 design).
        AscentCard.solid(
          key: const ValueKey('medicine_summary'),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      totalCount == 0
                          ? 'No doses scheduled'
                          : '$takenCount of $totalCount taken today',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: pct >= 1
                          ? t.success.withValues(alpha: 0.14)
                          : t.care.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${(pct * 100).round()}%',
                      style: AscentTextStyles.meta.copyWith(
                        color: pct >= 1 ? t.success : t.care,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 6,
                  backgroundColor: t.recessed,
                  valueColor: AlwaysStoppedAnimation(
                    pct >= 1 ? t.success : t.care,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      nextOpen == null
                          ? 'All done for today'
                          : 'Next: ${_dayPart(nextOpen.key)} · ${_clock(nextOpen.key)} · ${nextOpen.value.where((l) => !l.isTaken).length} items (${doseIn(nextOpen.key, now)})',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  if (allDue.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    AscentButton.primary(
                      key: const ValueKey('medicine_hero_take_all'),
                      label: allDue.length > 1
                          ? 'Take all ${allDue.length}'
                          : 'Take',
                      onPressed: () {
                        AscentHaptics.lightImpact();
                        widget.onTakeAll(allDue);
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Only truly taken slots collapse to "Done ✓"; skipped/missed stay visible.
        for (final e in slots.entries) ...[
          if (e.value.every(
            (l) => resolveDoseStatus(l, now) == DoseStatus.taken,
          ))
            _CollapsedDoneSlot(
              key: ValueKey('medicine_slot_${e.key}'),
              slot: e.key,
              part: _dayPart(e.key),
              count: e.value.length,
              onOpen: () => _open(e.key),
            )
          else
            _ExpandedActiveSlot(
              key: ValueKey('medicine_slot_${e.key}'),
              slot: e.key,
              part: _dayPart(e.key),
              logs: e.value,
              byId: widget.byId,
              now: now,
              updating: widget.updating,
              forWhom: widget.forWhom,
              onOpen: () => _open(e.key),
              onToggle: widget.onToggle,
              onTakeAll: (doses) {
                AscentHaptics.lightImpact();
                widget.onTakeAll(doses);
              },
              onMenu: widget.onMenu,
            ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Collapsed 1-line card for a completed time slot — zero ugly multi-line strikethrough.
class _CollapsedDoneSlot extends StatelessWidget {
  const _CollapsedDoneSlot({
    super.key,
    required this.slot,
    required this.part,
    required this.count,
    required this.onOpen,
  });
  final String slot;
  final String part;
  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              AscentTick(done: true, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$part · ${_clock(slot)}',
                      style: AscentTextStyles.label.copyWith(
                        color: t.label,
                        fontSize: 14.5,
                      ),
                    ),
                    Text(
                      count == 1 ? '1 item taken' : '$count items taken',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'Done ✓',
                style: AscentTextStyles.meta.copyWith(
                  color: t.success,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expanded card showing every medicine in this slot with its exact dosage right-aligned.
class _ExpandedActiveSlot extends StatelessWidget {
  const _ExpandedActiveSlot({
    super.key,
    required this.slot,
    required this.part,
    required this.logs,
    required this.byId,
    required this.now,
    required this.updating,
    required this.onOpen,
    required this.onToggle,
    required this.onTakeAll,
    required this.onMenu,
    this.forWhom,
  });
  final String slot;
  final String part;
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final DateTime now;
  final Set<int> updating;
  final String? Function(Medicine)? forWhom;
  final VoidCallback onOpen;
  final ValueChanged<MedicineLog> onToggle;
  final ValueChanged<List<MedicineLog>> onTakeAll;
  final void Function(MedicineLog, Medicine) onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = dueDoses(logs, now);
    final statuses = [for (final l in logs) resolveDoseStatus(l, now)];
    final hasMissed = statuses.any((s) => s == DoseStatus.missed);
    final firstDue = logs
        .where((l) => resolveDoseStatus(l, now) == DoseStatus.due)
        .firstOrNull;
    final winLeft = firstDue != null ? doseWindowLeft(firstDue, now) : null;
    final badge = due.isNotEmpty
        ? (winLeft != null ? 'Due · $winLeft' : 'Due now')
        : hasMissed
        ? 'Missed'
        : doseIn(slot, now);
    final badgeColor = due.isNotEmpty
        ? t.action
        : hasMissed
        ? t.danger
        : t.labelSecondary;
    final notes = {
      for (final l in logs) byId[l.medicineId]?.instructions.trim() ?? '',
    };
    final foodNote = notes.length == 1 && notes.single.isNotEmpty
        ? notes.single
        : null;

    return AscentCard.solid(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          '$part · ${_clock(slot)}',
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: hasMissed && due.isEmpty
                                ? t.danger
                                : t.label,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge,
                            style: AscentTextStyles.meta.copyWith(
                              color: badgeColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (due.isNotEmpty)
                    InkWell(
                      key: ValueKey('medicine_moment_take_$slot'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => onTakeAll(due),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: t.action,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          due.length > 1 ? 'Take all' : 'Take',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.onAction,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else if (hasMissed)
                    InkWell(
                      key: ValueKey('medicine_moment_take_$slot'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: onOpen,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: t.danger.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          'Update',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: t.separator),
          for (final (i, l) in logs.indexed)
            if (byId[l.medicineId] case final m?) ...[
              if (i > 0) Divider(height: 1, indent: 16, color: t.separator),
              Builder(
                builder: (context) {
                  final st = resolveDoseStatus(l, now);
                  final isTaken = st == DoseStatus.taken;
                  final isMissed = st == DoseStatus.missed;
                  final isSkipped = st == DoseStatus.skipped;
                  final isUpcoming = st == DoseStatus.upcoming;
                  final crossed = isTaken || isMissed || isSkipped;
                  final nameColor = isMissed
                      ? t.danger
                      : isTaken
                      ? t.label
                      : isSkipped
                      ? t.labelTertiary
                      : t.label;
                  final strikeColor = isMissed
                      ? t.danger
                      : isTaken
                      ? t.label
                      : t.labelTertiary;
                  return InkWell(
                    onTap: () {
                      if (isUpcoming) {
                        AscentSnackBar.show(
                          context,
                          message:
                              'Scheduled for ${_clock(slot)}. You can take it then.',
                        );
                        return;
                      }
                      onMenu(l, m);
                    },
                    onLongPress: () => onMenu(l, m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.row.copyWith(
                                color: nameColor,
                                fontWeight: FontWeight.w500,
                                decoration: crossed
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: crossed ? strikeColor : null,
                                decorationThickness: crossed ? 1.8 : null,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (isMissed) ...[
                            Text(
                              'Missed',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.danger,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ] else if (isSkipped) ...[
                            Text(
                              'Skipped',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ] else if (isTaken) ...[
                            Icon(
                              AppIcons.check,
                              size: 14,
                              color: t.label,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              m.dosage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: AscentTextStyles.meta.copyWith(
                                color: isMissed
                                    ? t.danger.withValues(alpha: 0.85)
                                    : isTaken
                                    ? t.labelSecondary
                                    : t.labelSecondary,
                                fontWeight: FontWeight.w600,
                                decoration: crossed
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: crossed ? strikeColor : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          if (foodNote != null) ...[
            Divider(height: 1, color: t.separator),
            InkWell(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(20),
              ),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 11),
                child: Text(
                  foodNote,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelTertiary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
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
    final status = resolveDoseStatus(log, DateTime.now());
    final isSkipped = status == DoseStatus.skipped;
    final isMissed = status == DoseStatus.missed;
    final isTaken = status == DoseStatus.taken;
    final done = isTaken;
    final crossed = isTaken || isSkipped || isMissed;
    final dotColor = isMissed
        ? t.danger
        : isSkipped
        ? t.labelTertiary
        : isTaken
        ? t.label
        : t.care;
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
                  color: dotColor,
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
                              color: isMissed
                                  ? t.danger
                                  : isSkipped
                                  ? t.labelTertiary
                                  : t.label,
                              decoration: crossed
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: isMissed
                                  ? t.danger
                                  : isTaken
                                  ? t.label
                                  : t.labelTertiary,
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
