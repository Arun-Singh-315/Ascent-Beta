import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../core/actions/thing_action.dart';
import '../../../core/providers/database_provider.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_throwable.dart';
import '../../today/call_flow.dart';
import 'activity_actions.dart';

/// Where a held thing can be thrown, the same on Home and in Things: at most
/// five, each running the action its menu runs (so each has the same Undo).
List<ThrowTarget> activityThrowTargets(
  BuildContext context,
  WidgetRef ref,
  TodayActivityItem a,
) {
  if (a.status == TodayActivityStatus.done) return const [];
  final t = context.tokens;
  ThrowTarget to(String id, String label, IconData icon, Color color) =>
      ThrowTarget(
        id: id,
        label: label,
        icon: icon,
        color: color,
        onThrow: () => unawaited(runActivityAction(context, ref, a, id)),
      );
  if (a.isDose) {
    return [
      if (!a.isLockedUntilScheduled)
        to('take', 'Taken', AppIcons.checkCircleOutline, t.success),
      to('snooze', 'In 30 min', AppIcons.schedule, t.action),
      to('skip', 'Skip', AppIcons.close, t.labelSecondary),
    ];
  }
  final task = a.linkedTaskId;
  if (task == null) return const [];
  return [
    if (!a.isLockedUntilScheduled)
      to('done', 'Done', AppIcons.checkCircleOutline, t.success),
    if (thingActionFor(a.title, notes: a.notes) case final act?)
      ThrowTarget(
        id: 'open',
        label: act.label,
        icon: thingActionIcon(act),
        color: t.action,
        onThrow: () => unawaited(
          runThingAction(
            context,
            ref,
            taskId: task,
            title: a.title,
            action: act,
          ),
        ),
      )
    else if (isTimedActivity(a))
      ThrowTarget(
        id: 'timer',
        label: a.status == TodayActivityStatus.inProgress ? 'Pause' : 'Start',
        icon: a.status == TodayActivityStatus.inProgress
            ? AppIcons.pauseCircleOutline
            : AppIcons.playCircleOutline,
        color: t.action,
        onThrow: () => unawaited(toggleActivityTimer(context, ref, a)),
      ),
    if (!a.isDailyStanding)
      to('tomorrow', 'Tomorrow', AppIcons.nextPlan, t.warning),
    to('to_thought', 'Mind', AppIcons.lightbulbOutline, t.think),
    to('delete', 'Delete', AppIcons.deleteOutline, t.danger),
  ];
}
