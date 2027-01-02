import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/planning/day_balance.dart';
import '../../../core/planning/day_planner_provider.dart';
import '../../../core/planning/planner_models.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';

/// Opens an interactive padded **7-Day Weekly Grid** sheet allowing quick
/// load scanning, jumping to any day, and 1-tap `Copy day to tomorrow`.
Future<void> showWeeklyGridSheet(
  BuildContext context, {
  required List<WeekDayLoadBar> bars,
  required DateTime selectedDay,
  required ValueChanged<DateTime> onSelectDay,
}) {
  return showAscentSheet<void>(
    context: context,
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    builder: (ctx) => _WeeklyGridSheetBody(
      bars: bars,
      selectedDay: selectedDay,
      onSelectDay: onSelectDay,
    ),
  );
}

class _WeeklyGridSheetBody extends ConsumerWidget {
  const _WeeklyGridSheetBody({
    required this.bars,
    required this.selectedDay,
    required this.onSelectDay,
  });

  final List<WeekDayLoadBar> bars;
  final DateTime selectedDay;
  final ValueChanged<DateTime> onSelectDay;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _copyDayToTomorrow(BuildContext context, WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    final dayStart = DateTime(
      selectedDay.year,
      selectedDay.month,
      selectedDay.day,
    );
    final dayEnd = dayStart.add(const Duration(days: 1));
    final rows =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.actualCompletedDate.isNull() &
                  t.plannedDate.isBiggerOrEqualValue(dayStart) &
                  t.plannedDate.isSmallerThanValue(dayEnd),
            ))
            .get();
    if (!context.mounted) return;
    if (rows.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'No open tasks on this day to copy.',
      );
      return;
    }
    final nextStart = dayEnd;
    final nextEnd = nextStart.add(const Duration(days: 1));
    final existingTomorrow =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.actualCompletedDate.isNull() &
                  t.plannedDate.isBiggerOrEqualValue(nextStart) &
                  t.plannedDate.isSmallerThanValue(nextEnd),
            ))
            .get();
    final tomorrowTitles = {
      for (final r in existingTomorrow) r.title.trim().toLowerCase(),
    };
    final createdIds = <int>[];
    var skipped = 0;
    for (final row in rows) {
      if (tomorrowTitles.contains(row.title.trim().toLowerCase())) {
        skipped++;
        continue;
      }
      final pd = row.plannedDate ?? dayStart.add(const Duration(hours: 9));
      final nextAt = DateTime(
        pd.year,
        pd.month,
        pd.day + 1,
        pd.hour,
        pd.minute,
      );
      final id = await db
          .into(db.taskTable)
          .insert(
            TaskTableCompanion.insert(
              title: row.title,
              plannedDate: Value(nextAt),
              estimatedMinutes: Value(row.estimatedMinutes),
            ),
          );
      createdIds.add(id);
    }
    AscentHaptics.lightImpact();
    if (!context.mounted) return;
    Navigator.of(context).pop();
    if (createdIds.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'All $skipped tasks already exist on tomorrow.',
      );
      return;
    }
    AscentSnackBar.undo(
      context,
      message: skipped > 0
          ? 'Copied ${createdIds.length} new · $skipped already there'
          : 'Copied ${createdIds.length} task${createdIds.length == 1 ? '' : 's'} to tomorrow',
      onUndo: () async {
        await (db.delete(
          db.taskTable,
        )..where((t) => t.id.isIn(createdIds))).go();
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final totalMins = bars.fold<int>(0, (s, b) => s + b.bookedMinutes);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Weekly rhythm',
                    style: AscentTextStyles.section.copyWith(color: t.label),
                  ),
                  Text(
                    '${formatDurationCompact(totalMins)} planned across 7 days',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(AppIcons.close, color: t.labelSecondary),
              tooltip: 'Close',
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final bar in bars) ...[
          Builder(
            builder: (_) {
              final selected = _sameDay(bar.day, selectedDay);
              final accent = switch (bar.loadState) {
                DayLoadState.overloaded => CalmBluePalette.glassStatusUrgent,
                DayLoadState.busy => CalmBluePalette.glassStatusPending,
                DayLoadState.balanced => CalmBluePalette.glassStatusReady,
                DayLoadState.light => t.action,
              };
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    AscentHaptics.selectionClick();
                    onSelectDay(bar.day);
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? t.action.withValues(alpha: dark ? 0.2 : 0.1)
                          : t.recessed.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? t.action : t.separator,
                        width: selected ? 1.4 : 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 68,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat('EEE').format(bar.day),
                                style: AscentTextStyles.label.copyWith(
                                  color: selected ? t.action : t.label,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                DateFormat('d MMM').format(bar.day),
                                style: AscentTextStyles.caption.copyWith(
                                  color: t.labelTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: bar.fraction.clamp(0.0, 1.0),
                              minHeight: 7,
                              backgroundColor: t.separator.withValues(
                                alpha: 0.6,
                              ),
                              color: bar.bookedMinutes == 0
                                  ? t.separator
                                  : accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 52,
                          child: Text(
                            bar.bookedMinutes == 0
                                ? 'Open'
                                : formatDurationCompact(bar.bookedMinutes),
                            textAlign: TextAlign.end,
                            style:
                                AscentTextStyles.tabular(
                                  AscentTextStyles.caption,
                                ).copyWith(
                                  color: selected ? t.action : t.labelSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('weekly_copy_tomorrow_btn'),
          onPressed: () => _copyDayToTomorrow(context, ref),
          icon: Icon(AppIcons.copy, size: 16, color: t.action),
          label: Text(
            'Copy ${DateFormat('EEE, d MMM').format(selectedDay)} to tomorrow',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.label.copyWith(color: t.action),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: t.action,
            side: BorderSide(color: t.action.withValues(alpha: 0.4)),
            minimumSize: const Size(44, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ],
    );
  }
}
