import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/widgets/activity_detail_sheet.dart';
import 'package:ascent/features/plans/widgets/plan_protection_dialog.dart';
import 'package:ascent/features/today/add_activity_sheet.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:ascent/features/reminders/widgets/ios_reminder_dialog.dart';
import 'package:ascent/features/promises/promise_composer_screen.dart';
import 'package:ascent/shared/widgets/ascent_action_menu.dart';
import 'package:ascent/shared/widgets/ascent_dialog.dart';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/shared/widgets/undo_snackbar.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

bool removesActivityFromTodayOnly(TodayActivityItem activity) =>
    activity.linkedTaskId == null;

/// Timed activities have a timer; plain to-dos never do.
bool isTimedActivity(TodayActivityItem a) =>
    a.kind != ActivityKind.todo || (a.targetMinutes ?? 0) > 0;

/// Starts a timed activity, or pauses it when it is running.
Future<void> toggleActivityTimer(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem item,
) async {
  AscentHaptics.selectionClick();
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
      AscentSnackBar.error(
        context,
        message: 'Could not update this timer. Please retry.',
      );
    }
  }
}

/// Completes a Home activity with an Undo snackbar. Shared with the Now card.
Future<void> completeActivityWithUndo(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem activity,
) async {
  if (activity.isDose) return takeDoseWithUndo(context, ref, activity);
  if (activity.linkedTaskId == null) return;

  if (activity.isLockedUntilScheduled) {
    AscentSnackBar.show(
      context,
      message:
          'You can complete this activity once its scheduled time arrives.',
    );
    return;
  }
  try {
    final dao = ref.read(taskDaoProvider);
    final undo = await dao.completeWithUndo(activity.linkedTaskId!);
    if (!context.mounted) return;
    if (undo == null) {
      AscentSnackBar.show(
        context,
        message:
            'This activity could not be completed. Check its steps and completion requirements.',
      );
    } else {
      AscentSnackBar.applaud(
        context,
        message: 'Activity completed',
        onUndo: () async {
          try {
            final restored = await dao.undoCompletion(undo);
            if (!restored && context.mounted) {
              AscentSnackBar.show(
                context,
                message:
                    'This activity has changed. Undo is no longer available.',
              );
            }
          } catch (_) {
            if (context.mounted) {
              AscentSnackBar.error(
                context,
                message: 'Could not undo. Please retry.',
              );
            }
          }
        },
      );
    }
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(
        context,
        message: 'Could not complete the activity. Please retry.',
      );
    }
  }
  return;
}

/// Marks a dose taken through its log (the dose's only record), with Undo.
Future<void> takeDoseWithUndo(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem dose,
) async {
  final id = dose.doseLogId;
  if (id == null) return;
  if (dose.isLockedUntilScheduled) {
    AscentSnackBar.show(context, message: 'You can take it once it is time.');
    return;
  }
  final service = ref.read(medicineServiceProvider);
  try {
    await service.setDoses([id], true);
    if (!context.mounted) return;
    AscentHaptics.lightImpact();
    showUndoSnackbar(
      context,
      message: '${dose.title} taken',
      onUndo: () => service.setDoses([id], false),
    );
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(context, message: 'Could not update this dose.');
    }
  }
}

/// A dose's own menu: take, skip, snooze or open Your care. Doses have no
/// to-do behind them, so to-do actions (move, star, edit) don't apply.
Future<void> _showDoseActions(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem dose,
) async {
  final done = dose.status == TodayActivityStatus.done;
  final action = await showAscentActionMenu<String>(
    context: context,
    title: dose.title,
    actions: [
      if (!done) ...const [
        AscentAction('take', 'Taken', AppIcons.checkCircleOutline, quick: true),
        AscentAction('snooze', 'In 30 min', AppIcons.schedule, quick: true),
        AscentAction('skip', 'Skip this dose', AppIcons.close),
      ] else
        const AscentAction('untake', 'Not taken', AppIcons.replay),
      const AscentAction('open', 'Open your care', AppIcons.medication),
    ],
  );
  if (action == null || !context.mounted) return;
  await _runDoseAction(context, ref, dose, action);
}

Future<void> _runDoseAction(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem dose,
  String action,
) async {
  final id = dose.doseLogId!;
  final service = ref.read(medicineServiceProvider);
  try {
    switch (action) {
      case 'take':
        await takeDoseWithUndo(context, ref, dose);
      case 'untake':
        // A skipped dose reopens without touching stock; a taken one gives
        // its stock back.
        await service.unskipDose(id);
        await service.setDoses([id], false);
      case 'snooze':
        await service.snoozeDose(id);
        if (context.mounted) {
          AscentSnackBar.show(context, message: 'We\'ll remind you in 30 min');
        }
      case 'skip':
        await service.skipDose(id);
        if (context.mounted) {
          showUndoSnackbar(
            context,
            message: 'Skipped ${dose.title}',
            onUndo: () => service.unskipDose(id),
          );
        }
      case 'open':
        await context.push('/medicine');
    }
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(context, message: 'Could not update this dose.');
    }
  }
}

Future<void> showActivityActions(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem activity,
) async {
  if (activity.isDose) return _showDoseActions(context, ref, activity);
  final isDone = activity.status == TodayActivityStatus.done;
  final linked = activity.linkedTaskId != null;
  final movable = linked && !isDone && !activity.isDailyStanding;
  final timed = (activity.targetMinutes ?? 0) > 0;
  final now = DateTime.now();
  final planned = activity.plannedDate;
  final plannedToday =
      planned != null &&
      planned.year == now.year &&
      planned.month == now.month &&
      planned.day == now.day;
  final action = await showAscentActionMenu<String>(
    context: context,
    title: activity.title,
    actions: [
      const AscentAction('view', 'View details', AppIcons.openInNew),
      if (!isDone && linked && activity.kind == ActivityKind.todo && !timed)
        const AscentAction(
          'done',
          'Done',
          AppIcons.checkCircleOutline,
          quick: true,
        ),
      if (movable && !plannedToday)
        const AscentAction('today', 'Today', AppIcons.today, quick: true),
      if (movable) ...const [
        AscentAction('tomorrow', 'Tomorrow', AppIcons.nextPlan, quick: true),
        AscentAction(
          'weekend',
          'This weekend',
          AppIcons.event,
          group: 'Move to',
        ),
        AscentAction(
          'pick',
          'Pick a date',
          AppIcons.calendarMonth,
          group: 'Move to',
        ),
        AscentAction(
          'anytime',
          'Anytime (no date)',
          AppIcons.allInclusive,
          group: 'Move to',
        ),
      ],
      if (!isDone && linked)
        AscentAction(
          'star',
          activity.priority == 'high' ? 'Remove star' : 'Mark important',
          activity.priority == 'high' ? AppIcons.star : AppIcons.starBorder,
          group: 'Change',
        ),
      if (linked && !isDone) ...[
        const AscentAction('edit', 'Edit', AppIcons.edit, quick: true),
        AscentAction(
          'timed',
          timed ? 'Make it a to-do' : 'Make it timed (25 min)',
          timed ? AppIcons.checkCircleOutline : AppIcons.timer,
          group: 'Change',
        ),
      ],
      if (linked)
        const AscentAction(
          'duplicate',
          'Duplicate',
          AppIcons.copy,
          group: 'Change',
        ),
      const AscentAction(
        'to_reminder',
        'Reminder',
        AppIcons.notificationsActive,
        group: 'Turn into',
      ),
      const AscentAction(
        'to_thought',
        'Thought',
        AppIcons.lightbulbOutline,
        group: 'Turn into',
      ),
      const AscentAction(
        'to_promise',
        'Promise (every day)',
        AppIcons.verifiedUser,
        group: 'Turn into',
      ),
      AscentAction(
        'delete',
        removesActivityFromTodayOnly(activity) ? 'Remove from today' : 'Delete',
        AppIcons.deleteOutline,
        destructive: true,
      ),
    ],
  );
  if (!context.mounted || action == null) return;
  await runActivityAction(context, ref, activity, action);
}

/// Runs one action of [showActivityActions] by its id. The menu and a throw
/// ([activityThrowTargets]) both come through here, so they act alike.
Future<void> runActivityAction(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem activity,
  String action,
) async {
  if (activity.isDose) return _runDoseAction(context, ref, activity, action);
  if (action == 'view') {
    showActivityDetailDialog(context, ref, activity);
    return;
  }
  if (action == 'done') {
    await completeActivityWithUndo(context, ref, activity);
    return;
  }
  if (action == 'to_reminder') {
    await showIOSReminderDialog(context, initialTitle: activity.title);
    return;
  }
  if (action == 'to_promise') {
    await showPromiseComposer(context, initial: activity.title);
    return;
  }
  if (action == 'to_thought') {
    final dao = ref.read(thoughtDaoProvider);
    final id = await dao.insertThought(
      ThoughtTableCompanion.insert(content: activity.title),
    );
    if (context.mounted) {
      AscentSnackBar.show(
        context,
        message: 'Saved to Mind',
        actionLabel: 'Undo',
        onAction: () => dao.deleteThought(id),
      );
    }
    return;
  }
  if (action == 'star') {
    try {
      final saved = await ref
          .read(taskDaoProvider)
          .updateTask(
            TaskTableCompanion(
              id: Value(activity.linkedTaskId!),
              priority: Value(activity.priority == 'high' ? 'low' : 'high'),
              updatedAt: Value(DateTime.now()),
            ),
          );
      if (!saved) throw StateError('Could not save star');
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not save the star. Please retry.',
        );
      }
    }
    return;
  }
  try {
    final dao = ref.read(taskDaoProvider);
    if (activity.linkedTaskId != null) {
      final protection = await dao.getTaskProtection(activity.linkedTaskId!);
      if (!context.mounted) return;
      if (protection != null) {
        await showPlanProtectionDialog(
          context,
          ref,
          protection,
          manageOnly: action != 'delete',
        );
        return;
      }
    }
    if (!context.mounted) return;
    if (const {'today', 'tomorrow', 'weekend', 'pick'}.contains(action)) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      DateTime? day = switch (action) {
        'today' => today,
        'tomorrow' => today.add(const Duration(days: 1)),
        'weekend' => today.add(
          Duration(days: (DateTime.saturday - today.weekday) % 7),
        ),
        _ => null,
      };
      day ??= await showAscentDatePicker(
        context: context,
        initialDate: activity.plannedDate ?? today,
        firstDate: today,
        lastDate: DateTime(now.year + 3, 12, 31),
        helpText: 'Move to',
      );
      if (day == null) return;
      final before = (await dao.getTaskById(
        activity.linkedTaskId!,
      ))?.plannedDate;
      final moved = await dao.moveToDay(activity.linkedTaskId!, day);
      if (!moved) throw StateError('This activity could not be moved');
      if (context.mounted) {
        showUndoSnackbar(
          context,
          message: 'Moved to ${DateFormat('EEE d MMM').format(day)}',
          onUndo: () async {
            if (before != null) {
              await dao.moveToDay(activity.linkedTaskId!, before);
            } else {
              // It had no date (Someday): put it back undated.
              await dao.updateTask(
                TaskTableCompanion(
                  id: Value(activity.linkedTaskId!),
                  plannedDate: const Value(null),
                  updatedAt: Value(DateTime.now()),
                ),
              );
            }
          },
        );
      }
    } else if (action == 'anytime') {
      final before = (await dao.getTaskById(
        activity.linkedTaskId!,
      ))?.plannedDate;
      await dao.updateTask(
        TaskTableCompanion(
          id: Value(activity.linkedTaskId!),
          plannedDate: const Value(null),
          updatedAt: Value(DateTime.now()),
        ),
      );
      if (context.mounted) {
        showUndoSnackbar(
          context,
          message: 'Moved to Anytime',
          onUndo: () => dao.updateTask(
            TaskTableCompanion(
              id: Value(activity.linkedTaskId!),
              plannedDate: Value(before),
              updatedAt: Value(DateTime.now()),
            ),
          ),
        );
      }
    } else if (action == 'timed') {
      final timed = (activity.targetMinutes ?? 0) > 0;
      await dao.updateTask(
        TaskTableCompanion(
          id: Value(activity.linkedTaskId!),
          estimatedMinutes: Value(timed ? 0 : 25),
          updatedAt: Value(DateTime.now()),
        ),
      );
      if (context.mounted) {
        AscentSnackBar.show(
          context,
          message: timed ? 'Now a to-do' : 'Now a 25-minute activity',
        );
      }
    } else if (action == 'duplicate') {
      final task = await dao.getTaskById(activity.linkedTaskId!);
      if (task == null) return;
      final copy = await dao.insertTask(
        TaskTableCompanion.insert(
          title: task.title,
          notes: Value(task.notes),
          plannedDate: Value(task.plannedDate),
          priority: Value(task.priority),
          estimatedMinutes: Value(task.estimatedMinutes),
          isDailyStanding: Value(task.isDailyStanding),
        ),
      );
      if (context.mounted) {
        showUndoSnackbar(
          context,
          message: 'Duplicated “${task.title}”',
          onUndo: () => dao.deleteTask(copy, bypassProtection: true),
        );
      }
    } else if (action == 'edit') {
      final confirmed = await AscentDialog.confirm(
        context: context,
        title: 'Edit this activity?',
        content:
            'Open “${activity.title}” to make changes. Nothing changes until you save.',
        confirmLabel: 'Continue editing',
        cancelLabel: 'Keep as is',
        icon: AppIcons.edit,
      );
      if (confirmed != true || !context.mounted) return;
      final task = await dao.getTaskById(activity.linkedTaskId!);
      if (!context.mounted) return;
      if (task == null) {
        AscentSnackBar.error(
          context,
          message: 'This activity is no longer available.',
        );
        return;
      }
      await AddActivitySheet.show(context, existingTask: task);
    } else if (action == 'delete') {
      // Undo-first (docs/PRODUCT.md §1.8): no confirmation, Undo in the snackbar.
      AscentHaptics.mediumImpact();
      final container = ProviderScope.containerOf(context, listen: false);
      final removed = activity;
      await deleteTodayActivity(container, removed);
      if (!context.mounted) return;
      showUndoSnackbar(
        context,
        message: removesActivityFromTodayOnly(removed)
            ? 'Removed “${removed.title}” from today'
            : 'Deleted “${removed.title}”',
        onUndo: () async {
          try {
            if (removed.linkedTaskId != null) {
              if (!await dao.restoreDeletedTask(removed.linkedTaskId!)) {
                throw StateError('Restore unavailable');
              }
            }
            await container
                .read(dismissedTodayActivityIdsProvider.notifier)
                .unDismissActivityId(removed.id);
          } catch (_) {
            if (context.mounted) {
              AscentSnackBar.error(
                context,
                message: 'Could not restore this activity.',
              );
            }
          }
        },
      );
    }
  } catch (_) {
    if (context.mounted) {
      AscentSnackBar.error(
        context,
        message: 'Could not delete this activity. Try again.',
      );
    }
  }
}

String formatActivityTimestamp(DateTime dt) {
  final now = DateTime.now();
  final isToday =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  final timeStr = DateFormat('h:mm a').format(dt);
  if (isToday) {
    return timeStr;
  }
  final yesterday = now.subtract(const Duration(days: 1));
  final isYesterday =
      dt.year == yesterday.year &&
      dt.month == yesterday.month &&
      dt.day == yesterday.day;
  if (isYesterday) {
    return 'yesterday, $timeStr';
  }
  if (dt.year == now.year) {
    return '${DateFormat('MMM d').format(dt)}, $timeStr';
  }
  return '${DateFormat('MMM d, y').format(dt)}, $timeStr';
}

String formatActivitySubtitleText(TodayActivityItem act) {
  final createdStr = act.createdAt != null
      ? ' · Created ${formatActivityTimestamp(act.createdAt!)}'
      : '';

  if (act.sourceType == 'medicine' || act.categoryTag == 'Medicine') {
    final at = act.plannedDate;
    return 'Care Plan${at == null ? '' : ' · ${DateFormat.jm().format(at)}'}$createdStr';
  }
  if (act.sourceType == 'study' || act.categoryTag == 'Study') {
    final at = act.plannedDate;
    return 'Study${at == null ? '' : ' · ${DateFormat.jm().format(at)}'}$createdStr';
  }
  if (act.sourceType == 'meal' || act.categoryTag == 'Meal') {
    final at = act.plannedDate;
    return 'Meal${at == null ? '' : ' · ${DateFormat.jm().format(at)}'}$createdStr';
  }

  if (act.status == TodayActivityStatus.done) {
    if (act.isDailyStanding) {
      if (act.completedAt != null) {
        return '✓ Done for today at ${formatActivityTimestamp(act.completedAt!)} • Resets tomorrow$createdStr';
      }
      return '✓ Done for today • Resets tomorrow$createdStr';
    }
    if (act.completedAt != null) {
      return '✓ Done at ${formatActivityTimestamp(act.completedAt!)}$createdStr';
    }
    return '✓ Completed$createdStr';
  }
  if (act.kind == ActivityKind.todo && (act.targetMinutes ?? 0) <= 0) {
    final p = (act.priority != null && act.priority!.isNotEmpty)
        ? act.priority![0].toUpperCase() + act.priority!.substring(1)
        : 'Medium';
    if (act.isDailyStanding) {
      return 'Daily • $p to-do$createdStr';
    }
    return '$p • To-do$createdStr';
  }
  if (act.kind == ActivityKind.duration || (act.targetMinutes ?? 0) > 0) {
    final targetMins = act.targetMinutes ?? 30;
    if (act.elapsedSecondsToday > 0) {
      final m = act.elapsedSecondsToday ~/ 60;
      final s = act.elapsedSecondsToday % 60;
      final timeStr = '$m:${s.toString().padLeft(2, '0')}';
      return '$timeStr tracked / ${targetMins}m$createdStr';
    }
    return '${targetMins}m target$createdStr';
  }
  return 'Flexible focus$createdStr';
}
