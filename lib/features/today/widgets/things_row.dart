import '../../../shared/widgets/ascent_tick.dart';
import '../../../shared/widgets/panel_origin.dart';
import '../../../shared/widgets/ascent_dismissible.dart';
import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/swipe_hint.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/glass_theme.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/providers/database_provider.dart';
import '../../../shared/widgets/ascent_star_button.dart';
import 'package:drift/drift.dart' show Value;
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../call_flow.dart';
import '../../../shared/widgets/ascent_throwable.dart';
import '../../home/widgets/activity_actions.dart';
import '../../home/widgets/activity_throw.dart';
import '../../home/widgets/activity_detail_sheet.dart';

final _time = DateFormat('h:mm a');

/// A light Things list row (docs/PRODUCT.md §5.2): circle · title · one meta line
/// · star · play for timed items. More actions: long-press or swipe left.
///
/// Stateless and cheap to build, so lists of thousands scroll smoothly.
/// Every action reuses the shared ones: complete with Undo, the action menu
/// (reschedule, edit, delete) and the details sheet. Swipe right completes,
/// swipe left opens the action menu. Hold to throw it ([AscentThrowable]).
class ThingsRow extends ConsumerWidget {
  const ThingsRow({super.key, required this.item, this.showTime = true});
  final TodayActivityItem item;

  /// False on the timeline, where the rail already shows the time.
  final bool showTime;

  String _meta() {
    final done = item.status == TodayActivityStatus.done;
    final running = item.status == TodayActivityStatus.inProgress;
    final paused = item.status == TodayActivityStatus.paused;
    final at =
        item.scheduledTime ??
        (item.sourceType == 'medicine' ? item.plannedDate : null);
    return [
      if (done) 'Completed',
      if (running) 'Running',
      if (paused) 'Paused',
      if (item.sourceType == 'medicine') 'Care Plan',
      if (at != null && showTime) _time.format(at).toLowerCase(),
      if ((item.targetMinutes ?? 0) > 0) '${item.targetMinutes} min',
    ].join(' · ');
  }

  Future<void> _setStar(BuildContext context, WidgetRef ref, bool on) async {
    final id = item.linkedTaskId;
    if (id == null) return;
    final saved = await ref
        .read(taskDaoProvider)
        .updateTask(
          TaskTableCompanion(
            id: Value(id),
            priority: Value(on ? 'high' : 'low'),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (!context.mounted) return;
    if (saved) {
      AscentSnackBar.show(
        context,
        message: on
            ? 'Marked important · Pinned to top of Today'
            : 'Removed from important',
      );
    } else {
      AscentSnackBar.error(context, message: 'Could not save. Try again.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final done = item.status == TodayActivityStatus.done;
    final locked = item.isLockedUntilScheduled;
    final running = item.status == TodayActivityStatus.inProgress;
    final starred = item.priority == 'high';
    final meta = _meta();

    final circle = Semantics(
      button: true,
      label: done ? 'Completed' : 'Mark complete',
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('activity_action_${item.id}'),
        radius: 22,
        onTap: done || locked || !item.canComplete
            ? null
            : () {
                AscentHaptics.lightImpact();
                completeActivityWithUndo(context, ref, item);
              },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: locked && !done
                ? Icon(AppIcons.schedule, size: 20, color: g.inkMuted)
                : AscentTick(done: done),
          ),
        ),
      ),
    );

    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('things_row_${item.id}'),
        onTap: () => showActivityDetailDialog(
          context,
          ref,
          item,
          origin: panelOriginOf(context),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              circle,
              const SizedBox(width: AppSpace.s4),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.s8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.body.copyWith(
                          color: done ? g.inkSecondary : g.ink,
                          decoration: done ? TextDecoration.lineThrough : null,
                          decorationColor: g.inkSecondary,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: running ? g.actionInk : g.inkMuted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Only starred things show a star; Mark important lives in
              // the long-press menu, so rows stay quiet.
              if (starred && !done && item.linkedTaskId != null)
                AscentStarButton(
                  key: ValueKey('activity_priority_${item.id}'),
                  selected: starred,
                  onChanged: (v) => _setStar(context, ref, v),
                )
              else if (starred)
                Icon(
                  AppIcons.star,
                  size: 18,
                  color: g.amber,
                  semanticLabel: 'Important',
                ),
              if (!done)
                ThingActionButton(
                  key: ValueKey('activity_open_${item.id}'),
                  taskId: item.linkedTaskId,
                  title: item.title,
                  notes: item.notes,
                ),
              if (isTimedActivity(item) && !done)
                Semantics(
                  button: true,
                  label: '${running ? 'Pause' : 'Start'} ${item.title}',
                  onTap: () => toggleActivityTimer(context, ref, item),
                  excludeSemantics: true,
                  child: IconButton(
                    key: ValueKey('activity_play_${item.id}'),
                    tooltip: running
                        ? 'Pause ${item.title}'
                        : 'Start ${item.title}',
                    icon: Icon(
                      running
                          ? AppIcons.pauseCircleOutline
                          : AppIcons.playCircleOutline,
                      color: g.actionInk,
                    ),
                    onPressed: () => toggleActivityTimer(context, ref, item),
                  ),
                ),
              const SizedBox(width: AppSpace.s4),
            ],
          ),
        ),
      ),
    );

    // Hold: it lifts off and can be thrown; letting go opens the menu.
    Widget throwable(Widget child) => AscentThrowable(
      title: item.title,
      targets: activityThrowTargets(context, ref, item),
      onHold: () => showActivityActions(context, ref, item),
      holdHint: 'for more',
      child: child,
    );

    if (done) return throwable(row);
    return throwable(
      AscentDismissible(
        key: ValueKey('activity_dismiss_${item.id}'),
        direction: !item.canComplete || locked
            ? DismissDirection.endToStart
            : DismissDirection.horizontal,
        dismissThresholds: const {
          DismissDirection.startToEnd: 0.35,
          DismissDirection.endToStart: 0.35,
        },
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.startToEnd) {
            AscentHaptics.lightImpact();
            await completeActivityWithUndo(context, ref, item);
          } else {
            await showActivityActions(context, ref, item);
          }
          return false; // The row updates from the data stream.
        },
        background: SwipeHint(
          leading: true,
          radius: 0,
          color: g.successInk,
          icon: AppIcons.checkCircleOutline,
          label: 'Complete',
        ),
        secondaryBackground: SwipeHint(
          leading: false,
          radius: 0,
          color: g.actionInk,
          icon: AppIcons.moreHoriz,
          label: 'More',
        ),
        child: row,
      ),
    );
  }
}
