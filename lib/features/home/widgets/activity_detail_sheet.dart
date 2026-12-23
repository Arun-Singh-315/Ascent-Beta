import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/core/services/haptics.dart';
import 'package:ascent/features/home/widgets/activity_actions.dart';
import 'package:ascent/features/today/add_activity_sheet.dart';
import 'package:ascent/app/theme/ascent_tokens.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_action_menu.dart';
import 'package:ascent/shared/widgets/ascent_button.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// Calm, zero-clutter detail popup for tapping a to-do or timed activity.
/// Upfront: Title, one quiet meta line, primary action (Mark done / Start
/// focus / Reopen), and equal-weight CRUD row (Edit · Move · Delete).
/// Power-user extras live cleanly inside the top-right `⋯` menu.
void showActivityDetailDialog(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem activity, {
  Rect? origin,
}) {
  // A dose's details are its menu: take, skip, snooze, open Your care.
  if (activity.isDose) {
    showActivityActions(context, ref, activity);
    return;
  }
  final isDone = activity.status == TodayActivityStatus.done;
  final isTimed =
      activity.kind == ActivityKind.duration ||
      (activity.targetMinutes != null && activity.targetMinutes! > 0);
  final locked = activity.isLockedUntilScheduled;
  final meta = _compactMeta(activity);

  Future<void> openEdit(BuildContext ctx) async {
    Navigator.of(ctx).pop();
    Task? task;
    if (activity.linkedTaskId != null) {
      task = await ref
          .read(taskDaoProvider)
          .getTaskById(activity.linkedTaskId!);
    }
    if (context.mounted) {
      AddActivitySheet.show(
        context,
        existingTask: task,
        initialTitle: activity.title,
        initialKind: activity.kind,
        initialDurationMinutes: activity.targetMinutes,
      );
    }
  }

  Future<void> openMove(BuildContext ctx) async {
    final choice = await showAscentActionMenu<String>(
      context: ctx,
      title: 'Move to',
      actions: const [
        AscentAction('today', 'Today', AppIcons.today),
        AscentAction('tomorrow', 'Tomorrow', AppIcons.event),
        AscentAction('weekend', 'This weekend', AppIcons.dateRange),
        AscentAction('pick', 'Pick a date', AppIcons.calendarToday),
        AscentAction('anytime', 'Someday', AppIcons.inbox),
      ],
    );
    if (choice == null || !ctx.mounted) return;
    Navigator.of(ctx).pop();
    await runActivityAction(context, ref, activity, choice);
  }

  Future<void> openMore(BuildContext ctx) async {
    final canSwitch = !isDone && activity.linkedTaskId != null;
    final choice = await showAscentActionMenu<String>(
      context: ctx,
      title: activity.title,
      actions: [
        if (canSwitch && activity.kind == ActivityKind.todo)
          const AscentAction('to_timer', 'Switch to 25m focus', AppIcons.timer),
        if (canSwitch && activity.kind == ActivityKind.duration)
          const AscentAction(
            'to_todo',
            'Switch to checklist to-do',
            AppIcons.checkCircleOutline,
          ),
        if (activity.linkedTaskId != null)
          AscentAction(
            'star',
            activity.priority == 'high' ? 'Remove star' : 'Mark important',
            AppIcons.star,
          ),
        const AscentAction('to_reminder', 'Make a reminder', AppIcons.alarm),
        const AscentAction('history', 'History', AppIcons.history),
      ],
    );
    if (choice == null || !ctx.mounted) return;
    Navigator.of(ctx).pop();
    if (choice == 'to_timer' || choice == 'to_todo') {
      await ref
          .read(taskDaoProvider)
          .updateTask(
            TaskTableCompanion(
              id: Value(activity.linkedTaskId!),
              estimatedMinutes: Value(choice == 'to_timer' ? 25 : null),
              updatedAt: Value(DateTime.now()),
            ),
          );
      if (context.mounted) {
        AscentSnackBar.show(
          context,
          message: choice == 'to_timer'
              ? 'Switched to 25m focus timer'
              : 'Switched to to-do',
        );
      }
    } else if (choice == 'history') {
      context.push(
        Uri(
          path: '/history',
          queryParameters: {
            'module': activity.linkedTaskId != null ? 'tasks' : 'focus',
            'entity': '${activity.linkedTaskId ?? activity.linkedSessionId}',
          },
        ).toString(),
      );
    } else {
      await runActivityAction(context, ref, activity, choice);
    }
  }

  Future<void> runPrimary(BuildContext ctx) async {
    AscentHaptics.mediumImpact();
    Navigator.of(ctx).pop();
    if (isDone) {
      if (activity.linkedTaskId != null) {
        await ref
            .read(taskDaoProvider)
            .updateTask(
              TaskTableCompanion(
                id: Value(activity.linkedTaskId!),
                actualCompletedDate: const Value(null),
                updatedAt: Value(DateTime.now()),
              ),
            );
        if (context.mounted) {
          AscentSnackBar.show(context, message: 'Reopened');
        }
      }
      return;
    }
    if (locked) {
      final timeStr = activity.scheduledTime != null
          ? DateFormat('h:mm a').format(activity.scheduledTime!)
          : 'later';
      AscentSnackBar.show(
        context,
        message: 'Scheduled for $timeStr. Complete once that time arrives.',
      );
      return;
    }
    if (isTimed) {
      await ref
          .read(timeTrackingProvider.notifier)
          .switchToTask(
            title: activity.title,
            taskId: activity.linkedTaskId,
            sourceType: activity.sourceType,
            autoStart: true,
          );
      return;
    }
    if (activity.linkedTaskId != null) {
      await completeActivityWithUndo(context, ref, activity);
    }
  }

  showAscentSheet<void>(
    context: context,
    origin: origin,
    builder: (ctx) {
      final t = ctx.tokens;
      final canEdit =
          (!isDone || activity.isDailyStanding) &&
          activity.linkedTaskId != null;
      final canMove =
          !isDone && !activity.isDailyStanding && activity.linkedTaskId != null;
      final deleteLabel = removesActivityFromTodayOnly(activity)
          ? 'Remove'
          : 'Delete';
      final primaryLabel = isDone
          ? 'Reopen'
          : locked
          ? 'Scheduled · ${activity.scheduledTime != null ? DateFormat('h:mm a').format(activity.scheduledTime!) : 'Later'}'
          : isTimed
          ? 'Start focus'
          : 'Mark done';

      return Padding(
        key: const ValueKey('activity_detail_sheet'),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s20,
          AppSpace.s12,
          AppSpace.s20,
          AppSpace.s20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activity.title,
                        style: AscentTextStyles.nowTitle.copyWith(
                          color: t.label,
                          decoration: isDone
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: t.labelTertiary,
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          meta,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.s8),
                AscentButton.icon(
                  key: const ValueKey('activity_detail_more'),
                  icon: AppIcons.moreHoriz,
                  tooltip: 'More options',
                  onPressed: () => openMore(ctx),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s20),
            if (locked && !isDone)
              AscentButton.secondary(
                key: const ValueKey('activity_detail_primary'),
                label: primaryLabel,
                icon: AppIcons.schedule,
                expanded: true,
                onPressed: () => runPrimary(ctx),
              )
            else if (isDone)
              AscentButton.secondary(
                key: const ValueKey('activity_detail_primary'),
                label: primaryLabel,
                expanded: true,
                onPressed: activity.linkedTaskId != null
                    ? () => runPrimary(ctx)
                    : () => Navigator.of(ctx).pop(),
              )
            else
              AscentButton.primary(
                key: const ValueKey('activity_detail_primary'),
                label: primaryLabel,
                expanded: true,
                onPressed: () => runPrimary(ctx),
              ),
            const SizedBox(height: AppSpace.s10),
            Row(
              children: [
                if (canEdit) ...[
                  Expanded(
                    child: AscentButton.tonal(
                      key: const ValueKey('activity_detail_edit'),
                      label: 'Edit',
                      expanded: true,
                      onPressed: () => openEdit(ctx),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                ],
                if (canMove) ...[
                  Expanded(
                    child: AscentButton.tonal(
                      key: const ValueKey('activity_detail_move'),
                      label: 'Move',
                      expanded: true,
                      onPressed: () => openMove(ctx),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                ],
                Expanded(
                  child: AscentButton.destructive(
                    key: const ValueKey('activity_detail_delete'),
                    label: deleteLabel,
                    expanded: true,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      runActivityAction(context, ref, activity, 'delete');
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

String _compactMeta(TodayActivityItem a) {
  final parts = <String>[];
  if (a.isDailyStanding) parts.add('Daily');
  if (a.scheduledTime != null) {
    parts.add(DateFormat('h:mm a').format(a.scheduledTime!).toLowerCase());
  } else if (a.plannedDate != null) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(
      a.plannedDate!.year,
      a.plannedDate!.month,
      a.plannedDate!.day,
    );
    if (d == today) {
      parts.add('Today');
    } else if (d == today.add(const Duration(days: 1))) {
      parts.add('Tomorrow');
    } else {
      parts.add(DateFormat('EEE d MMM').format(d));
    }
  }
  if ((a.targetMinutes ?? 0) > 0) parts.add('${a.targetMinutes} min');
  if (a.status == TodayActivityStatus.done) parts.add('Done');
  return parts.join(' · ');
}
