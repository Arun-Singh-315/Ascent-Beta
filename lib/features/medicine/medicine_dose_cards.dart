import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_catalog.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_tick.dart';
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

IconData _dayPartIcon(String slot) {
  final h = int.tryParse(slot.split(':').first) ?? 0;
  if (h >= 5 && h < 12) return AppIcons.wbSunny;
  if (h >= 12 && h < 17) return AppIcons.wbSunny;
  if (h >= 17 && h < 21) return AppIcons.wbTwilight;
  return AppIcons.nightsStay;
}

/// Subtle, form- and system-aware glyph for a medicine row.
IconData medicineGlyph(Medicine m) {
  switch (m.type.toLowerCase()) {
    case 'drops':
    case 'syrup':
    case 'kadha':
    case 'dilution':
    case 'mother tincture':
      return AppIcons.waterDrop;
    case 'injection':
      return AppIcons.vaccines;
  }
  return switch (MedicineSystem.from(m.system)) {
    MedicineSystem.homeopathy => AppIcons.grain,
    MedicineSystem.ayurveda => AppIcons.spa,
    MedicineSystem.supplement => AppIcons.eco,
    MedicineSystem.allopathy => AppIcons.medication,
  };
}

/// Today's medicine experience: warm personal hero ring, clean category
/// jump-pills, and strictly separated sections for **Due now**, **Next up**,
/// **Missed earlier**, and **Completed** — so a missed dose never disguises
/// itself inside "Due now" and there are zero harsh strikethrough walls.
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
    this.onTakeMissedSlot,
    this.onSkipMissedSlot,
    this.forWhom,
    this.planOf,
    this.userFirstName,
  });

  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final Set<int> updating;
  final ValueChanged<MedicineLog> onToggle;
  final ValueChanged<List<MedicineLog>> onTakeAll;
  final void Function(MedicineLog, Medicine) onMenu;

  /// "Remind me later" for a due time's doses (10 min or 1 hour).
  final void Function(List<MedicineLog>, Duration)? onLater;

  /// Optional 1-tap "I took these" for a missed slot from earlier today.
  final ValueChanged<List<MedicineLog>>? onTakeMissedSlot;

  /// Optional 1-tap "Skip" for a missed slot from earlier today.
  final ValueChanged<List<MedicineLog>>? onSkipMissedSlot;

  /// "For Mom" when a medicine is someone else's; null for your own.
  final String? Function(Medicine)? forWhom;

  /// The care plan a medicine belongs to ("Heart"), for concise summaries.
  final String? Function(Medicine)? planOf;

  /// Optional first name for warm personal copy (read from profile).
  final String? userFirstName;

  @override
  State<MedicineDoseCards> createState() => _MedicineDoseCardsState();
}

class _MedicineDoseCardsState extends State<MedicineDoseCards> {
  late final _live = ValueNotifier<List<MedicineLog>>(widget.logs);

  /// Optional focused category filter toggled from the hero status pills.
  DoseSlotCategory? _focus;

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
    final missed = missedDosesToday(here, now);
    final category = categorizeSlot(here, now);
    final notes = {
      for (final l in here)
        widget.byId[l.medicineId]?.instructions.trim() ?? '',
    };
    final sharedNote = notes.length == 1 && notes.single.isNotEmpty
        ? notes.single
        : null;

    final badge = switch (category) {
      DoseSlotCategory.due =>
        due.isNotEmpty && doseWindowLeft(due.first, now) != null
            ? 'Due · ${doseWindowLeft(due.first, now)}'
            : 'Due now',
      DoseSlotCategory.missed => 'Missed earlier',
      DoseSlotCategory.upcoming => doseIn(slot, now),
      DoseSlotCategory.done =>
        here.every((l) => resolveDoseStatus(l, now) == DoseStatus.skipped)
            ? 'Skipped'
            : 'Completed',
    };
    final badgeColor = switch (category) {
      DoseSlotCategory.due => t.care,
      DoseSlotCategory.missed => t.warning,
      DoseSlotCategory.upcoming => t.labelSecondary,
      DoseSlotCategory.done => t.success,
    };

    return Padding(
      key: ValueKey('medicine_moment_panel_$slot'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(_dayPartIcon(slot), size: 18, color: badgeColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${dayPartOf(slot)} · ${_clock(slot)}',
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: t.label,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sharedNote == null ? badge : '$badge · $sharedNote',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: badgeColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (category == DoseSlotCategory.missed)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Text(
                'No stress — tap anything you already took, or skip what you missed.',
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  height: 1.35,
                ),
              ),
            )
          else
            const SizedBox(height: 6),
          Divider(height: 1, color: t.separator),
          const SizedBox(height: 4),
          for (final l in here)
            if (widget.byId[l.medicineId] case final m?)
              _PillRow(
                log: l,
                medicine: m,
                state: doseState(l, now),
                busy: widget.updating.contains(l.id),
                time: _clock(slot),
                forWhom: widget.forWhom?.call(m),
                showNote:
                    sharedNote == null && m.instructions.trim().isNotEmpty,
                onToggle: () => widget.onToggle(l),
                onMenu: () => widget.onMenu(l, m),
              ),
          if (due.isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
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
          ] else if (missed.isNotEmpty &&
              (widget.onTakeMissedSlot != null ||
                  widget.onSkipMissedSlot != null)) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                spacing: 10,
                children: [
                  if (widget.onTakeMissedSlot != null)
                    Expanded(
                      child: AscentButton.primary(
                        key: ValueKey('medicine_take_missed_$slot'),
                        label: missed.length > 1
                            ? 'Took all ${missed.length}'
                            : 'I took it',
                        expanded: true,
                        onPressed: () {
                          widget.onTakeMissedSlot!(missed);
                          Navigator.of(sheet).pop();
                        },
                      ),
                    ),
                  if (widget.onSkipMissedSlot != null)
                    Expanded(
                      child: AscentButton.secondary(
                        key: ValueKey('medicine_skip_missed_$slot'),
                        label: 'Skip',
                        icon: AppIcons.skipNext,
                        expanded: true,
                        onPressed: () {
                          Navigator.of(sheet).pop();
                          widget.onSkipMissedSlot!(missed);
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

  void _toggleFocus(DoseSlotCategory category) {
    AscentHaptics.selectionClick();
    setState(() => _focus = _focus == category ? null : category);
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
    final skippedCount = widget.logs
        .where((l) => resolveDoseStatus(l, now) == DoseStatus.skipped)
        .length;
    final dueLogs = dueDoses(widget.logs, now);
    final missedLogs = missedDosesToday(widget.logs, now);
    final upcomingLogs = upcomingDosesToday(widget.logs, now);

    // Split slots into four clean, non-overlapping categories.
    final dueSlots = <MapEntry<String, List<MedicineLog>>>[];
    final missedSlots = <MapEntry<String, List<MedicineLog>>>[];
    final upcomingSlots = <MapEntry<String, List<MedicineLog>>>[];
    final doneSlots = <MapEntry<String, List<MedicineLog>>>[];

    for (final e in slots.entries) {
      switch (categorizeSlot(e.value, now)) {
        case DoseSlotCategory.due:
          dueSlots.add(e);
        case DoseSlotCategory.missed:
          missedSlots.add(e);
        case DoseSlotCategory.upcoming:
          upcomingSlots.add(e);
        case DoseSlotCategory.done:
          doneSlots.add(e);
      }
    }

    final effectiveTotal = math.max(0, totalCount - skippedCount);
    final pct = totalCount == 0
        ? 0.0
        : effectiveTotal == 0
        ? 1.0
        : (takenCount / effectiveTotal).clamp(0.0, 1.0);
    final allDone =
        totalCount > 0 &&
        dueLogs.isEmpty &&
        missedLogs.isEmpty &&
        upcomingLogs.isEmpty;

    final nextSlot = upcomingSlots.firstOrNull;
    final greeting = personalMedicineGreeting(
      now,
      firstName: widget.userFirstName,
      allDone: allDone,
      hasDue: dueLogs.isNotEmpty,
      hasMissed: missedLogs.isNotEmpty,
    );
    final subline = personalMedicineSubline(
      allDone: allDone,
      dueCount: dueLogs.length,
      missedCount: missedLogs.length,
      skippedCount: skippedCount,
      totalCount: totalCount,
      nextTimeLabel: nextSlot == null ? null : _clock(nextSlot.key),
    );

    final activeFocus = switch (_focus) {
      DoseSlotCategory.due when dueSlots.isEmpty => null,
      DoseSlotCategory.missed when missedSlots.isEmpty => null,
      DoseSlotCategory.upcoming when upcomingSlots.isEmpty => null,
      DoseSlotCategory.done when doneSlots.isEmpty => null,
      final f => f,
    };

    bool show(DoseSlotCategory c) => activeFocus == null || activeFocus == c;

    return Column(
      key: const ValueKey('medicine_dose_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Personal Hero Care Card ───────────────────────────────────────
        AscentCard.solid(
          key: const ValueKey('medicine_summary'),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AscentIcon(
                    AscentGlyph.medicine,
                    size: 14,
                    color: allDone ? t.success : t.care,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'CARE PLAN',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: allDone ? t.success : t.care,
                      letterSpacing: 1.0,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _AdherenceRing(
                    value: pct,
                    taken: takenCount,
                    total: totalCount,
                    color: allDone ? t.success : t.care,
                    track: t.recessed,
                    labelColor: t.label,
                    subColor: t.labelSecondary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greeting,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.35,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subline,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                        if (totalCount > 0) ...[
                          const SizedBox(height: 5),
                          Text(
                            '$takenCount of $totalCount taken today',
                            style: AscentTextStyles.caption.copyWith(
                              color: allDone ? t.success : t.labelTertiary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              // Status breakdown / instant jump pills.
              if (totalCount > 0) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    if (dueSlots.isNotEmpty)
                      _StatusChip(
                        key: const ValueKey('medicine_cat_due'),
                        label: 'Due · ${dueLogs.length}',
                        color: t.care,
                        selected: activeFocus == DoseSlotCategory.due,
                        onTap: () => _toggleFocus(DoseSlotCategory.due),
                      ),
                    if (upcomingSlots.isNotEmpty)
                      _StatusChip(
                        key: const ValueKey('medicine_cat_upcoming'),
                        label: nextSlot != null
                            ? 'Next · ${_clock(nextSlot.key)}'
                            : 'Later · ${upcomingLogs.length}',
                        color: t.action,
                        selected: activeFocus == DoseSlotCategory.upcoming,
                        onTap: () => _toggleFocus(DoseSlotCategory.upcoming),
                      ),
                    if (missedSlots.isNotEmpty)
                      _StatusChip(
                        key: const ValueKey('medicine_cat_missed'),
                        label: 'Missed · ${missedLogs.length}',
                        color: t.warning,
                        selected: activeFocus == DoseSlotCategory.missed,
                        onTap: () => _toggleFocus(DoseSlotCategory.missed),
                      ),
                    if (doneSlots.isNotEmpty)
                      _StatusChip(
                        key: const ValueKey('medicine_cat_done'),
                        label: 'Done · ${takenCount + skippedCount}',
                        color: t.success,
                        selected: activeFocus == DoseSlotCategory.done,
                        onTap: () => _toggleFocus(DoseSlotCategory.done),
                      ),
                  ],
                ),
              ],
              if (dueLogs.isNotEmpty) ...[
                const SizedBox(height: 14),
                AscentButton.primary(
                  key: const ValueKey('medicine_hero_take_all'),
                  label: dueLogs.length > 1
                      ? 'Take all ${dueLogs.length} due now'
                      : 'Take due dose',
                  expanded: true,
                  onPressed: () {
                    AscentHaptics.lightImpact();
                    widget.onTakeAll(dueLogs);
                  },
                ),
              ],
            ],
          ),
        ),

        // ── 1. DUE NOW ────────────────────────────────────────────────────
        if (dueSlots.isNotEmpty && show(DoseSlotCategory.due)) ...[
          const SizedBox(height: 18),
          _SectionLabel(
            title: 'Due now',
            count: dueSlots.length,
            tint: t.care,
            icon: AppIcons.alarmOn,
          ),
          const SizedBox(height: 8),
          for (final e in dueSlots) ...[
            _SlotCard(
              headerKey: ValueKey('medicine_slot_${e.key}'),
              category: DoseSlotCategory.due,
              slot: e.key,
              logs: e.value,
              byId: widget.byId,
              now: now,
              onOpen: () => _open(e.key),
              onTakeAll: (doses) {
                AscentHaptics.lightImpact();
                widget.onTakeAll(doses);
              },
              onLater: widget.onLater == null
                  ? null
                  : (doses) => _later(context, doses),
              onMenu: widget.onMenu,
            ),
            const SizedBox(height: 10),
          ],
        ],

        // ── 2. NEXT UP (Scheduled later today) ────────────────────────────
        if (upcomingSlots.isNotEmpty && show(DoseSlotCategory.upcoming)) ...[
          const SizedBox(height: 14),
          _SectionLabel(
            title: 'Next up today',
            count: upcomingSlots.length,
            tint: t.labelSecondary,
            icon: AppIcons.schedule,
          ),
          const SizedBox(height: 8),
          for (final e in upcomingSlots) ...[
            _SlotCard(
              headerKey: ValueKey('medicine_slot_${e.key}'),
              category: DoseSlotCategory.upcoming,
              slot: e.key,
              logs: e.value,
              byId: widget.byId,
              now: now,
              onOpen: () => _open(e.key),
              onTakeAll: widget.onTakeAll,
              onMenu: widget.onMenu,
            ),
            const SizedBox(height: 10),
          ],
        ],

        // ── 3. MISSED EARLIER (Calmly separated — never inside Due now) ──
        if (missedSlots.isNotEmpty && show(DoseSlotCategory.missed)) ...[
          const SizedBox(height: 14),
          _SectionLabel(
            title: 'Missed earlier',
            subtitle: 'No stress — mark what you took',
            count: missedSlots.length,
            tint: t.warning,
            icon: AppIcons.historyToggleOff,
          ),
          const SizedBox(height: 8),
          for (final e in missedSlots) ...[
            _SlotCard(
              headerKey: ValueKey('medicine_slot_${e.key}'),
              category: DoseSlotCategory.missed,
              slot: e.key,
              logs: e.value,
              byId: widget.byId,
              now: now,
              onOpen: () => _open(e.key),
              onTakeAll: widget.onTakeMissedSlot ?? widget.onTakeAll,
              onSkipMissed: widget.onSkipMissedSlot,
              onMenu: widget.onMenu,
            ),
            const SizedBox(height: 10),
          ],
        ],

        // ── 4. COMPLETED TODAY ────────────────────────────────────────────
        if (doneSlots.isNotEmpty && show(DoseSlotCategory.done)) ...[
          const SizedBox(height: 14),
          _SectionLabel(
            title: 'Completed today',
            count: doneSlots.length,
            tint: t.success,
            icon: AppIcons.checkCircleOutline,
          ),
          const SizedBox(height: 8),
          for (final e in doneSlots) ...[
            _CollapsedDoneSlot(
              key: ValueKey('medicine_slot_${e.key}'),
              slot: e.key,
              logs: e.value,
              now: now,
              onOpen: () => _open(e.key),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

/// Soft animated circular adherence ring for the personal Hero card.
class _AdherenceRing extends StatelessWidget {
  const _AdherenceRing({
    required this.value,
    required this.taken,
    required this.total,
    required this.color,
    required this.track,
    required this.labelColor,
    required this.subColor,
  });

  final double value;
  final int taken;
  final int total;
  final Color color;
  final Color track;
  final Color labelColor;
  final Color subColor;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: 68,
      height: 68,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: Duration(milliseconds: reduce ? 0 : 480),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => CustomPaint(
          painter: _RingPainter(value: v, color: color, track: track),
          child: child,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    total == 0 ? '–' : '${(value * 100).round()}%',
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.label.copyWith(
                        color: labelColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (total > 0)
                    Text(
                      '$taken/$total',
                      style: AscentTextStyles.tabular(
                        AscentTextStyles.caption.copyWith(
                          color: subColor,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.color,
    required this.track,
  });
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = Offset.zero & size;
    final inset = rect.deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(inset, 0, math.pi * 2, false, trackPaint);
    if (value > 0) {
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        inset,
        -math.pi / 2,
        math.pi * 2 * value.clamp(0.0, 1.0),
        false,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.16)
                : t.recessed.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? color.withValues(alpha: 0.5) : t.separator,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AscentTextStyles.meta.copyWith(
                  color: selected ? color : t.label,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.title,
    required this.count,
    required this.tint,
    required this.icon,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final int count;
  final Color tint;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 15, color: tint),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.eyebrow.copyWith(
                color: tint,
                letterSpacing: 0.9,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: AscentTextStyles.caption.copyWith(
                color: tint,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: AscentTextStyles.caption.copyWith(
                  color: t.labelTertiary,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Serene 1-line collapsed card for a completed (taken or skipped) slot.
class _CollapsedDoneSlot extends StatelessWidget {
  const _CollapsedDoneSlot({
    super.key,
    required this.slot,
    required this.logs,
    required this.now,
    required this.onOpen,
  });
  final String slot;
  final List<MedicineLog> logs;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final taken = logs
        .where((l) => resolveDoseStatus(l, now) == DoseStatus.taken)
        .toList();
    final skippedCount = logs
        .where((l) => resolveDoseStatus(l, now) == DoseStatus.skipped)
        .length;
    final allSkipped = taken.isEmpty && skippedCount > 0;
    final latestTakenAt = taken
        .map((l) => l.takenAt)
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (best, d) => best == null || d.isAfter(best) ? d : best,
        );
    final summary = allSkipped
        ? (skippedCount == 1 ? '1 skipped' : '$skippedCount skipped')
        : skippedCount > 0
        ? '${taken.length} taken · $skippedCount skipped'
        : (taken.length == 1 ? '1 dose taken' : '${taken.length} doses taken');
    final trailing = allSkipped
        ? 'Skipped'
        : latestTakenAt != null
        ? DateFormat('h:mm a').format(latestTakenAt).toLowerCase()
        : 'Done';

    return AscentCard.solid(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              allSkipped
                  ? Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: t.recessed,
                        shape: BoxShape.circle,
                        border: Border.all(color: t.separator),
                      ),
                      child: Icon(
                        AppIcons.skipNext,
                        size: 13,
                        color: t.labelTertiary,
                      ),
                    )
                  : const AscentTick(done: true, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${dayPartOf(slot)} · ${_clock(slot)}',
                      style: AscentTextStyles.label.copyWith(
                        color: allSkipped ? t.labelSecondary : t.label,
                        fontSize: 14.5,
                      ),
                    ),
                    Text(
                      summary,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: allSkipped
                      ? t.recessed
                      : t.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  trailing,
                  style: AscentTextStyles.caption.copyWith(
                    color: allSkipped ? t.labelTertiary : t.success,
                    fontWeight: FontWeight.w600,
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

/// Categorized time-slot card styled specifically for Due, Upcoming, or Missed.
/// Zero harsh red or black strikethroughs — status reads through soft tints,
/// clean icons, and concise pills.
class _SlotCard extends StatelessWidget {
  const _SlotCard({
    this.headerKey,
    required this.category,
    required this.slot,
    required this.logs,
    required this.byId,
    required this.now,
    required this.onOpen,
    required this.onTakeAll,
    required this.onMenu,
    this.onLater,
    this.onSkipMissed,
  });

  final Key? headerKey;
  final DoseSlotCategory category;
  final String slot;
  final List<MedicineLog> logs;
  final Map<int, Medicine> byId;
  final DateTime now;
  final VoidCallback onOpen;
  final ValueChanged<List<MedicineLog>> onTakeAll;
  final ValueChanged<List<MedicineLog>>? onLater;
  final ValueChanged<List<MedicineLog>>? onSkipMissed;
  final void Function(MedicineLog, Medicine) onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = dueDoses(logs, now);
    final missed = missedDosesToday(logs, now);
    final accent = switch (category) {
      DoseSlotCategory.due => t.care,
      DoseSlotCategory.missed => t.warning,
      DoseSlotCategory.upcoming => t.action,
      DoseSlotCategory.done => t.success,
    };
    final firstDue = due.firstOrNull;
    final winLeft = firstDue != null ? doseWindowLeft(firstDue, now) : null;
    final badge = switch (category) {
      DoseSlotCategory.due =>
        winLeft != null ? 'Due · $winLeft' : 'Due right now',
      DoseSlotCategory.missed =>
        missed.length == logs.length
            ? 'Missed'
            : '${missed.length} missed · ${logs.length - missed.length} done',
      DoseSlotCategory.upcoming => doseIn(slot, now),
      DoseSlotCategory.done => 'Done',
    };
    final notes = {
      for (final l in logs) byId[l.medicineId]?.instructions.trim() ?? '',
    };
    final sharedNote = notes.length == 1 && notes.single.isNotEmpty
        ? notes.single
        : null;

    final borderColor = switch (category) {
      DoseSlotCategory.due => t.care.withValues(alpha: 0.34),
      DoseSlotCategory.missed => t.warning.withValues(alpha: 0.28),
      _ => t.separator,
    };

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          InkWell(
            key: headerKey,
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 12, 11),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(_dayPartIcon(slot), size: 17, color: accent),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${dayPartOf(slot)} · ${_clock(slot)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: category == DoseSlotCategory.upcoming
                                ? t.labelSecondary
                                : accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (category == DoseSlotCategory.due && due.isNotEmpty) ...[
                    if (onLater != null) ...[
                      IconButton(
                        tooltip: 'Remind me later',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        icon: Icon(
                          AppIcons.snooze,
                          size: 18,
                          color: t.labelSecondary,
                        ),
                        onPressed: () => onLater!(due),
                      ),
                      const SizedBox(width: 2),
                    ],
                    Material(
                      color: t.action,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        key: ValueKey('medicine_moment_take_$slot'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onTakeAll(due),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7,
                          ),
                          child: Text(
                            due.length > 1 ? 'Take all' : 'Take',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.onAction,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else if (category == DoseSlotCategory.missed &&
                      missed.isNotEmpty)
                    Material(
                      color: t.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        key: ValueKey('medicine_moment_take_$slot'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: onOpen,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6.5,
                          ),
                          child: Text(
                            'Update',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Icon(
                      AppIcons.chevronRight,
                      size: 19,
                      color: t.labelTertiary,
                    ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: t.separator.withValues(alpha: 0.85)),
          // Medicine rows inside this slot (clean, calm, zero strikethroughs).
          for (final (i, l) in logs.indexed)
            if (byId[l.medicineId] case final m?) ...[
              if (i > 0) Divider(height: 1, indent: 52, color: t.separator),
              _SlotMedicineRow(
                log: l,
                medicine: m,
                slot: slot,
                now: now,
                showNote:
                    sharedNote == null && m.instructions.trim().isNotEmpty,
                onTap: () {
                  final st = resolveDoseStatus(l, now);
                  if (st == DoseStatus.upcoming) {
                    AscentSnackBar.show(
                      context,
                      message:
                          'Scheduled for ${_clock(slot)}. You can mark it then.',
                      icon: AppIcons.schedule,
                    );
                    return;
                  }
                  onMenu(l, m);
                },
                onLongPress: () => onMenu(l, m),
              ),
            ],
          if (sharedNote != null) ...[
            Divider(height: 1, color: t.separator.withValues(alpha: 0.7)),
            InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: Row(
                  children: [
                    Icon(AppIcons.restaurant, size: 13, color: t.labelTertiary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        sharedNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (category == DoseSlotCategory.missed &&
              missed.isNotEmpty &&
              onSkipMissed != null) ...[
            Divider(height: 1, color: t.separator.withValues(alpha: 0.7)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: AscentButton.tonal(
                      compact: true,
                      label: missed.length > 1
                          ? 'Took all ${missed.length}'
                          : 'I took it',
                      onPressed: () {
                        AscentHaptics.lightImpact();
                        onTakeAll(missed);
                      },
                    ),
                  ),
                  AscentButton.secondary(
                    compact: true,
                    label: 'Skip',
                    onPressed: () => onSkipMissed!(missed),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SlotMedicineRow extends StatelessWidget {
  const _SlotMedicineRow({
    required this.log,
    required this.medicine,
    required this.slot,
    required this.now,
    required this.showNote,
    required this.onTap,
    required this.onLongPress,
  });
  final MedicineLog log;
  final Medicine medicine;
  final String slot;
  final DateTime now;
  final bool showNote;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final st = resolveDoseStatus(log, now);
    final isTaken = st == DoseStatus.taken;
    final isMissed = st == DoseStatus.missed;
    final isSkipped = st == DoseStatus.skipped;
    final isDue = st == DoseStatus.due;

    final iconTint = isTaken
        ? t.success
        : isMissed
        ? t.warning
        : isDue
        ? t.care
        : isSkipped
        ? t.labelTertiary
        : t.labelSecondary;

    final statusPill = isTaken
        ? ('Taken', t.success)
        : isMissed
        ? ('Missed', t.warning)
        : isSkipped
        ? ('Skipped', t.labelTertiary)
        : null;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: iconTint.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                isTaken ? AppIcons.check : medicineGlyph(medicine),
                size: 15,
                color: iconTint,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    medicine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(
                      color: isTaken || isSkipped ? t.labelSecondary : t.label,
                      fontWeight: FontWeight.w500,
                      fontSize: 15,
                    ),
                  ),
                  if (showNote)
                    Text(
                      medicine.instructions.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.caption.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  medicine.dosage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: isTaken || isSkipped
                        ? t.labelTertiary
                        : t.labelSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
                if (statusPill case (final label, final color)) ...[
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: AscentTextStyles.caption.copyWith(
                      color: color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One medicine row inside the tapped Moment panel.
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
    this.showNote = false,
  });

  final MedicineLog log;
  final Medicine medicine;
  final DoseState state;
  final bool busy;
  final String time;
  final String? forWhom;
  final bool showNote;
  final VoidCallback onToggle, onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final status = resolveDoseStatus(log, DateTime.now());
    final isSkipped = status == DoseStatus.skipped;
    final isMissed = status == DoseStatus.missed;
    final isTaken = status == DoseStatus.taken;
    final done = isTaken;
    final iconColor = isMissed
        ? t.warning
        : isSkipped
        ? t.labelTertiary
        : isTaken
        ? t.success
        : t.care;
    final strength = medicine.dosage.split('·').first.trim();
    final units = medicine.unitsPerDose > 1 ? ' ×${medicine.unitsPerDose}' : '';
    final statusLabel = isMissed
        ? 'Missed'
        : isSkipped
        ? (log.skipReason ?? 'Skipped')
        : isTaken
        ? 'Taken'
        : null;

    return InkWell(
      key: ValueKey('medicine_dose_${log.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onMenu,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppSpace.s10),
                ),
                child: Icon(
                  medicineGlyph(medicine),
                  size: 16,
                  color: iconColor,
                ),
              ),
              const SizedBox(width: 12),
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
                              color: isSkipped
                                  ? t.labelTertiary
                                  : isTaken
                                  ? t.labelSecondary
                                  : t.label,
                              fontWeight: FontWeight.w500,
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
                    if (statusLabel != null || forWhom != null || showNote)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          [
                            ?statusLabel,
                            if (showNote) medicine.instructions.trim(),
                            ?forWhom,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: isMissed
                                ? t.warning
                                : isTaken
                                ? t.success
                                : t.labelTertiary,
                          ),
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
                        idleColor: isMissed
                            ? t.warning
                            : state == DoseState.later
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
