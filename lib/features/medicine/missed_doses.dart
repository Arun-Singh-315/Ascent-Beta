import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../buddy/buddy_pulse_card.dart';

/// Doses before this day (`yyyy-MM-dd`) were looked at and cleared.
const missedDosesClearedKey = 'medicine_missed_cleared_before_v1';

/// How far back a missed dose is still worth a look.
const missedDosesWindowDays = 14;

final _day = DateFormat('yyyy-MM-dd');

/// Doses from earlier days that were never taken (today's live doses stay
/// in Medicine's Today list). One group, never a to-do each.
final missedDosesProvider = StreamProvider.autoDispose<List<MedicineLog>>((
  ref,
) {
  final now = DateTime.now();
  final today = _day.format(now);
  final window = _day.format(
    DateTime(now.year, now.month, now.day - missedDosesWindowDays),
  );
  final cleared =
      ref.watch(sharedPreferencesProvider).getString(missedDosesClearedKey) ??
      '';
  final from = cleared.compareTo(window) > 0 ? cleared : window;
  return ref.watch(medicineDaoProvider).watchMissedLogs(from, today);
});

/// One dose time on one day: "Tue 1 Dec · 4:00 pm", and its pills.
typedef MissedSlot = ({String date, String time, List<MedicineLog> doses});

List<MissedSlot> groupMissed(List<MedicineLog> logs) {
  final by = <String, List<MedicineLog>>{};
  for (final l in logs) {
    (by['${l.dateStr} ${l.timeSlot}'] ??= []).add(l);
  }
  return [
    for (final e in by.entries)
      (
        date: e.value.first.dateStr,
        time: e.value.first.timeSlot,
        doses: e.value,
      ),
  ];
}

String _when(String date, String slot) {
  final d = DateTime.tryParse(date);
  final day = d == null ? date : DateFormat('EEE d MMM').format(d);
  return '$day · ${MedicineService.formatTimeSlot(slot).toLowerCase()}';
}

/// Things' and Medicine's single "Missed doses" line. Nothing when there
/// are none.
class MissedDosesRow extends ConsumerWidget {
  const MissedDosesRow({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(missedDosesProvider).value ?? const [];
    if (logs.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final first = DateTime.tryParse(logs.first.dateStr);
    final n = logs.length;
    return Padding(
      padding: padding,
      child: GroupedList(
        rows: [
          GroupedRow(
            key: const ValueKey('missed_doses_row'),
            leading: GroupedRow.tile(
              context,
              AppIcons.medication,
              // Calm, not alarming: a nudge to tidy up, never a scolding.
              color: t.warning,
            ),
            title: 'Earlier doses',
            subtitle: [
              '$n ${n == 1 ? 'dose' : 'doses'} not marked',
              if (first != null) 'since ${DateFormat('d MMM').format(first)}',
            ].join(' '),
            trailing: Icon(
              AppIcons.chevronRight,
              size: 20,
              color: t.labelTertiary,
            ),
            onTap: () => showMissedDosesSheet(context),
          ),
        ],
      ),
    );
  }
}

Future<void> showMissedDosesSheet(BuildContext context) =>
    showAscentSheet(context: context, builder: (_) => const _MissedSheet());

class _MissedSheet extends ConsumerWidget {
  const _MissedSheet();

  Future<void> _took(
    BuildContext context,
    WidgetRef ref,
    List<MedicineLog> doses,
  ) async {
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    final ids = [for (final d in doses) d.id];
    try {
      await service.setDoses(ids, true);
      ref.invalidate(buddyPulseProvider);
      if (!context.mounted) return;
      showUndoSnackbar(
        context,
        message: doses.length == 1
            ? 'Marked as taken'
            : '${doses.length} doses marked as taken',
        onUndo: () => service.setDoses(ids, false),
      );
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not update these doses.');
      }
    }
  }

  /// Hides what's listed now (nothing is deleted; Medicine's history keeps
  /// every dose as not taken).
  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    AscentHaptics.selectionClick();
    final prefs = ref.read(sharedPreferencesProvider);
    final before = prefs.getString(missedDosesClearedKey);
    await prefs.setString(missedDosesClearedKey, _day.format(DateTime.now()));
    ref.invalidate(missedDosesProvider);
    if (!context.mounted) return;
    showUndoSnackbar(
      context,
      message: 'Fresh start. Earlier doses are still in history.',
      onUndo: () async {
        if (before == null) {
          await prefs.remove(missedDosesClearedKey);
        } else {
          await prefs.setString(missedDosesClearedKey, before);
        }
        ref.invalidate(missedDosesProvider);
      },
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final allLogs = ref.watch(missedDosesProvider).value ?? const [];
    final slots = groupMissed(allLogs);
    final byDate = <String, List<MissedSlot>>{};
    for (final s in slots) {
      (byDate[s.date] ??= []).add(s);
    }
    final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    final names = {
      for (final m
          in ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[])
        m.id: m.name,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Earlier doses',
            style: AscentTextStyles.cardTitle.copyWith(color: t.label),
          ),
          const SizedBox(height: 4),
          Text(
            'Took everything already? Mark the whole day or all missed doses in one tap.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          if (allLogs.isNotEmpty) ...[
            const SizedBox(height: 12),
            AscentButton.primary(
              key: const ValueKey('missed_doses_take_all'),
              label: allLogs.length == 1
                  ? 'Mark 1 missed dose taken'
                  : 'Take all ${allLogs.length} missed doses',
              expanded: true,
              onPressed: () async {
                await _took(context, ref, allLogs);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
          const SizedBox(height: 12),
          if (slots.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Nothing missed.',
                style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
              ),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final d in dates) ...[
                      if (dates.length > 1)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _when(
                                    d,
                                    byDate[d]!.first.time,
                                  ).split(' · ').first,
                                  style: AscentTextStyles.eyebrow.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ),
                              AscentSmallButton(
                                key: ValueKey('missed_day_take_all_$d'),
                                label: 'Mark day taken',
                                onPressed: () => _took(context, ref, [
                                  for (final s in byDate[d]!) ...s.doses,
                                ]),
                              ),
                            ],
                          ),
                        ),
                      GroupedList(
                        rows: [
                          for (final s in byDate[d]!)
                            GroupedRow(
                              key: ValueKey('missed_${s.date}_${s.time}'),
                              title: _when(s.date, s.time),
                              subtitle: [
                                for (final d in s.doses)
                                  names[d.medicineId] ?? 'Medicine',
                              ].join(', '),
                              trailing: AscentSmallButton(
                                label: 'Took it',
                                semanticLabel:
                                    'Mark ${_when(s.date, s.time)} as taken',
                                onPressed: () => _took(context, ref, s.doses),
                              ),
                            ),
                        ],
                      ),
                      if (dates.length > 1) const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AscentButton.secondary(
                  key: const ValueKey('missed_doses_clear'),
                  label: 'Start fresh',
                  onPressed: slots.isEmpty ? null : () => _clear(context, ref),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AscentButton.primary(
                  label: 'Done',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
