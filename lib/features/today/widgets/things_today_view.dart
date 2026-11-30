import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../home/widgets/activity_actions.dart';
import '../../home/widgets/activity_detail_sheet.dart';
import 'things_row.dart';

final _clock = DateFormat('h:mm a');

String _at(DateTime t) => _clock.format(t).toLowerCase();

bool isTimedThing(TodayActivityItem a) =>
    a.kind != ActivityKind.todo || (a.targetMinutes ?? 0) > 0;

DateTime? _when(TodayActivityItem a) =>
    a.scheduledTime ?? (a.sourceType == 'medicine' ? a.plannedDate : null);

// ---------------------------------------------------------------------------
// Filters
// ---------------------------------------------------------------------------

enum ThingsFilter {
  overdue('Overdue', AppIcons.schedule),
  timed('Timed', AppIcons.timer),
  starred('Starred', AppIcons.star),
  reminder('Reminder', AppIcons.notificationsNone);

  const ThingsFilter(this.label, this.icon);
  final String label;
  final IconData icon;

  bool matches(TodayActivityItem a) => switch (this) {
    ThingsFilter.overdue => a.isOverdue,
    ThingsFilter.timed => isTimedThing(a),
    ThingsFilter.starred => a.priority == 'high',
    ThingsFilter.reminder => a.hasReminder,
  };
}

/// Chips under the summary; tap one to show only those things, tap again
/// to show everything. A chip only appears when something matches it.
class ThingsFilterChips extends StatelessWidget {
  const ThingsFilterChips({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<TodayActivityItem> items;
  final ThingsFilter? selected;
  final ValueChanged<ThingsFilter?> onChanged;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final f in ThingsFilter.values)
        if (f == selected || items.any(f.matches)) f,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      key: const ValueKey('things_filters'),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          for (final f in shown) ...[
            AppChip(
              key: ValueKey('things_filter_${f.name}'),
              label: '${f.label} ${items.where(f.matches).length}',
              icon: f.icon,
              isSelected: f == selected,
              onTap: () {
                HapticFeedback.selectionClick();
                onChanged(f == selected ? null : f);
              },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Up next
// ---------------------------------------------------------------------------

/// What to do now: a running or paused session first, then the earliest
/// open thing with a time, then the first open thing at all.
TodayActivityItem? pickUpNext(List<TodayActivityItem> items) {
  final open = items.where((a) => a.status != TodayActivityStatus.done);
  final live = open.where(
    (a) =>
        a.status == TodayActivityStatus.inProgress ||
        a.status == TodayActivityStatus.paused,
  );
  if (live.isNotEmpty) return live.first;
  final timed = open.where((a) => _when(a) != null).toList()
    ..sort((a, b) => _when(a)!.compareTo(_when(b)!));
  if (timed.isNotEmpty) return timed.first;
  return open.firstOrNull;
}

/// One hero card: the current or next thing with its time, its length and
/// the one button that moves it forward (Start for timed, Done otherwise).
class ThingsUpNextCard extends ConsumerWidget {
  const ThingsUpNextCard({super.key, required this.item, this.then});
  final TodayActivityItem item;
  final TodayActivityItem? then;

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact();
    try {
      final tracker = ref.read(timeTrackingProvider.notifier);
      if (item.status == TodayActivityStatus.inProgress) {
        await tracker.pauseSession();
      } else {
        await tracker.switchToTask(
          title: item.title,
          taskId: item.linkedTaskId,
          sourceType: item.sourceType,
          autoStart: true,
        );
      }
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not start. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final when = _when(item);
    final now = DateTime.now();
    final running = item.status == TodayActivityStatus.inProgress;
    final paused = item.status == TodayActivityStatus.paused;
    final late = item.isOverdue || (when != null && when.isBefore(now));
    final kicker = running
        ? 'Now'
        : paused
        ? 'Paused'
        : late
        ? 'Due now'
        : 'Up next';
    final meta = [
      if (when != null) _at(when),
      if ((item.targetMinutes ?? 0) > 0) '${item.targetMinutes} min',
      if (item.sourceType == 'medicine') 'Medicine',
    ].join(' · ');
    final locked = item.isLockedUntilScheduled;
    final timed = isTimedThing(item);

    final Widget action;
    if (timed) {
      action = AscentButton.primary(
        key: const ValueKey('things_up_next_start'),
        label: running ? 'Pause' : (paused ? 'Resume' : 'Start'),
        icon: running ? AppIcons.pause : AppIcons.playArrow,
        compact: true,
        onPressed: locked ? null : () => _start(context, ref),
      );
    } else {
      action = AscentButton.primary(
        key: const ValueKey('things_up_next_done'),
        label: 'Done',
        icon: AppIcons.check,
        compact: true,
        onPressed: locked || item.linkedTaskId == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                completeActivityWithUndo(context, ref, item);
              },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Material(
        key: const ValueKey('things_up_next'),
        color: g.surface,
        elevation: 0,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(20),
          side: g.isDark ? BorderSide(color: g.line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showActivityDetailDialog(context, ref, item),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      running ? AppIcons.timer : AppIcons.arrowForward,
                      size: 16,
                      color: late && !running ? g.warningInk : g.actionInk,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        kicker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.caption.copyWith(
                          color: late && !running ? g.warningInk : g.actionInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
                ),
                const SizedBox(height: 10),
                // Meta on the left, the one button on the right; on a tight
                // screen the button drops under the meta instead of clipping.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        style: AscentTextStyles.supportingText.copyWith(
                          color: g.inkSecondary,
                        ),
                      ),
                    action,
                  ],
                ),
                if (then != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Then: ${then!.title}'
                    '${_when(then!) == null ? '' : ' · ${_at(_when(then!)!)}'}',
                    key: const ValueKey('things_up_next_then'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(
                      color: g.inkMuted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Timeline
// ---------------------------------------------------------------------------

/// Today on a time rail: each timed thing at its hour with its length drawn
/// as a bar, a Now line between past and coming, then things with no time.
class ThingsTimeline extends StatelessWidget {
  const ThingsTimeline({super.key, required this.items, this.now});
  final List<TodayActivityItem> items;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final at = now ?? DateTime.now();
    final timed = items.where((a) => _when(a) != null).toList()
      ..sort((a, b) => _when(a)!.compareTo(_when(b)!));
    final loose = items.where((a) => _when(a) == null).toList();
    final nowIndex = timed.indexWhere((a) => _when(a)!.isAfter(at));
    final children = <Widget>[];
    for (var i = 0; i < timed.length; i++) {
      if (i == nowIndex) children.add(_NowLine(at: at));
      children.add(_TimelineRow(item: timed[i], last: i == timed.length - 1));
    }
    if (timed.isNotEmpty && nowIndex == -1) children.add(_NowLine(at: at));
    if (loose.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 4),
          child: Text(
            'Any time today · ${loose.length}',
            style: AscentTextStyles.sectionHeading.copyWith(color: g.inkMuted),
          ),
        ),
      );
      for (final a in loose) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: ThingsRow(key: ValueKey('things_item_${a.id}'), item: a),
          ),
        );
      }
    }
    return Column(
      key: const ValueKey('things_timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.item, required this.last});
  final TodayActivityItem item;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final when = _when(item)!;
    final done = item.status == TodayActivityStatus.done;
    final minutes = item.targetMinutes ?? 0;
    // Length as a bar: an hour fills the width, longer things cap at it.
    final fill = minutes <= 0 ? 0.0 : (minutes / 60).clamp(.08, 1.0);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 72,
            child: Padding(
              padding: const EdgeInsets.only(top: 15, left: 12),
              child: Text(
                _at(when),
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: AscentTextStyles.caption.copyWith(
                  color: done ? g.inkMuted : g.inkSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          // The rail: a dot at the hour, a hairline down to the next one.
          SizedBox(
            width: 14,
            child: Column(
              children: [
                const SizedBox(height: 19),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? g.inkMuted : g.actionInk,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1,
                      color: g.line.withValues(alpha: .8),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ThingsRow(
                  key: ValueKey('things_item_${item.id}'),
                  item: item,
                  showTime: false,
                ),
                if (fill > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(52, 0, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        key: ValueKey('things_timeline_bar_${item.id}'),
                        widthFactor: fill,
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: (done ? g.inkMuted : g.actionInk).withValues(
                              alpha: .35,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NowLine extends StatelessWidget {
  const _NowLine({required this.at});
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return Padding(
      key: const ValueKey('things_timeline_now'),
      padding: const EdgeInsets.fromLTRB(12, 4, 16, 4),
      child: Row(
        children: [
          Text(
            'Now ${_at(at)}',
            style: AscentTextStyles.caption.copyWith(
              color: g.coral,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1.5, color: g.coral)),
        ],
      ),
    );
  }
}
