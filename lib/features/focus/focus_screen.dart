import 'package:ascent/shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/history_action.dart';
import '../../shared/widgets/music_companion_card.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' as drift;
import 'package:intl/intl.dart';

import '../../app/theme/color_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/live_session_bar.dart';
import '../today/add_activity_sheet.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/ascent_tokens.dart';
import 'focus_rounds.dart';

class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
  final _addTaskController = TextEditingController();

  // Rounds: the session's elapsed seconds when this round began, which
  // round it is, and the break between rounds.
  int? _sessionId;
  int _roundBase = 0;
  int _round = 1;
  DateTime? _breakEnds;
  Timer? _breakTick;
  bool _ending = false;

  @override
  void dispose() {
    _addTaskController.dispose();
    _breakTick?.cancel();
    super.dispose();
  }

  /// A new session starts at round 1; a different one resets the rounds.
  void _trackSession(TimeTrackingState s) {
    final id = s.activeSession?.id;
    if (id == _sessionId) return;
    _sessionId = id;
    _roundBase = s.elapsedSeconds;
    _round = 1;
    _endBreak();
  }

  /// The round's length is up: pause, cheer, and start the breather.
  Future<void> _roundDone(FocusMode mode) async {
    if (_ending) return;
    _ending = true;
    HapticFeedback.heavyImpact();
    await ref.read(timeTrackingProvider.notifier).pauseSession();
    if (!mounted) return;
    setState(() {
      _ending = false;
      _breakEnds = DateTime.now().add(Duration(minutes: mode.breakMinutes));
    });
    _breakTick?.cancel();
    _breakTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_breakLeft <= 0) {
        HapticFeedback.mediumImpact();
        _breakTick?.cancel();
      }
      setState(() {});
    });
    AscentSnackBar.applaud(
      context,
      message: 'Round $_round done. Breathe for ${mode.breakMinutes} min.',
    );
  }

  int get _breakLeft => _breakEnds == null
      ? 0
      : _breakEnds!.difference(DateTime.now()).inSeconds.clamp(0, 1 << 20);

  void _endBreak() {
    _breakTick?.cancel();
    _breakEnds = null;
  }

  Future<void> _nextRound() async {
    HapticFeedback.lightImpact();
    final elapsed = ref.read(timeTrackingProvider).elapsedSeconds;
    setState(() {
      _endBreak();
      _round++;
      _roundBase = elapsed;
    });
    await ref.read(timeTrackingProvider.notifier).resumeSession();
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _formatMinutes(int seconds) {
    final m = seconds ~/ 60;
    if (m >= 60) return '${(m / 60).toStringAsFixed(1)}h';
    return '${m}m';
  }

  String _formatHoursAndMinutes(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) {
      return '${h}h ${m}m';
    }
    return '${m}m';
  }

  int? _targetSeconds(int? taskId, List<Task> tasks) {
    if (taskId == null) return null;
    for (final t in tasks) {
      if (t.id == taskId) {
        final m = t.estimatedMinutes;
        return (m == null || m <= 0) ? null : m * 60;
      }
    }
    return null;
  }

  Future<void> _addTaskForToday(String title) async {
    if (title.trim().isEmpty) return;
    final taskDao = ref.read(taskDaoProvider);
    final today = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    await taskDao.insertTask(
      TaskTableCompanion.insert(
        title: title.trim(),
        plannedDate: drift.Value(today),
        priority: const drift.Value('normal'),
      ),
    );
    _addTaskController.clear();
    ref.invalidate(todayFocusTaskProvider);
  }

  Future<void> _confirmCompleteSession(
    String taskTitle,
    String totalTime,
  ) async {
    final active = ref.read(timeTrackingProvider).activeSession;
    if (active == null) return;
    final remaining = await ref
        .read(timeSessionDaoProvider)
        .focusSecondsRemaining(active.id);
    if (!mounted) return;
    if (remaining > 0) {
      AscentSnackBar.show(
        context,
        message:
            'Keep focusing: ${_formatDuration(remaining)} remaining before this activity can be completed.',
      );
      return;
    }
    final confirm = await AscentDialog.confirm(
      context: context,
      title: 'Complete session?',
      content: 'Complete session for "$taskTitle"?\nTotal duration: $totalTime',
      confirmLabel: 'Complete',
      cancelLabel: 'Keep focusing',
      icon: AppIcons.checkCircleOutline,
    );

    if (confirm == true && mounted) {
      final tracking = ref.read(timeTrackingProvider);
      final linkedTask = tracking.activeSession?.linkedTaskId == null
          ? null
          : await ref
                .read(taskDaoProvider)
                .getTaskById(tracking.activeSession!.linkedTaskId!);
      final taskCompleted = await ref
          .read(timeTrackingProvider.notifier)
          .completeSession();
      if (tracking.activeSession != null &&
          await ref
                  .read(timeSessionDaoProvider)
                  .focusSecondsRemaining(tracking.activeSession!.id) >
              0) {
        if (mounted) {
          AscentSnackBar.show(
            context,
            message:
                'The activity target has changed. Keep focusing to complete it.',
          );
        }
        return;
      }
      ref.invalidate(todayFocusTaskProvider);
      if (mounted) {
        AscentSnackBar.show(
          context,
          message:
              linkedTask != null &&
                  linkedTask.estimatedMinutes != null &&
                  linkedTask.estimatedMinutes! > 0 &&
                  !taskCompleted
              ? 'Session saved ($totalTime). Keep focusing until "$taskTitle" reaches its ${linkedTask.estimatedMinutes}-minute target.'
              : 'Session completed for "$taskTitle" ($totalTime)',
          duration: const Duration(seconds: 2),
        );
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      }
    }
  }

  Future<void> _showSwitchTaskSheet(
    BuildContext context,
    List<Task> tasks,
  ) async {
    await showAscentFrostedDialog<void>(
      context: context,
      builder: (sheetCtx) {
        final activeTaskId = ref
            .watch(timeTrackingProvider)
            .activeSession
            ?.linkedTaskId;
        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440,
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.7,
              ),
              child: Material(
                color: sheetCtx.glass.bg,
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(32),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s20,
                    AppSpace.s20,
                    AppSpace.s20,
                    AppSpace.s20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Switch Task',
                        style: AscentTextStyles.displaySmall.copyWith(
                          color: sheetCtx.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Current session will pause and your new task will start tracking immediately.',
                        style: AscentTextStyles.bodySmall.copyWith(
                          color: sheetCtx.textMuted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            ...tasks
                                .where((t) => t.actualCompletedDate == null)
                                .map((task) {
                                  final isCurrent = task.id == activeTaskId;
                                  return ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: AppGeometry.roundedr12,
                                    ),
                                    tileColor: isCurrent
                                        ? sheetCtx.accentPrimary.withValues(
                                            alpha: 0.1,
                                          )
                                        : null,
                                    leading: Icon(
                                      isCurrent
                                          ? AppIcons.radioButtonChecked
                                          : AppIcons.radioButtonUnchecked,
                                      color: isCurrent
                                          ? sheetCtx.accentPrimary
                                          : sheetCtx.textMuted,
                                    ),
                                    title: Text(
                                      task.title,
                                      style: AscentTextStyles.bodyMedium
                                          .copyWith(color: sheetCtx.textPrimary)
                                          .merge(
                                            AppStateTypography.stateType6(
                                              state0: isCurrent,
                                            ),
                                          ),
                                    ),
                                    trailing: isCurrent
                                        ? Text(
                                            'Active',
                                            style: AppTypeRoles.typeRole27
                                                .copyWith(
                                                  color: sheetCtx.accentPrimary,
                                                ),
                                          )
                                        : null,
                                    onTap: () {
                                      Navigator.of(sheetCtx).pop();
                                      if (!isCurrent) {
                                        ref
                                            .read(timeTrackingProvider.notifier)
                                            .switchToTask(
                                              title: task.title,
                                              taskId: task.id,
                                            );
                                      }
                                    },
                                  );
                                }),
                            ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: AppGeometry.roundedr12,
                              ),
                              leading: Icon(
                                AppIcons.add,
                                color: sheetCtx.accentPrimary,
                              ),
                              title: Text(
                                'Start untracked or custom activity...',
                                style: AscentTextStyles.bodyMedium.copyWith(
                                  color: sheetCtx.accentPrimary,
                                ),
                              ),
                              onTap: () {
                                Navigator.of(sheetCtx).pop();
                                showStartSessionSheet(context, ref);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final trackingState = ref.watch(timeTrackingProvider);
    final today = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    final todayTasksAsync = ref.watch(todayTimeSessionsProvider(today));
    final todayTasks = ref.watch(_todayTasksProvider(today));

    // Calculate total logged today across all tasks (completed + active)
    final todaySessions = todayTasksAsync.value ?? [];
    int totalLoggedTodaySeconds = 0;
    bool activeIncluded = false;
    for (final s in todaySessions) {
      if (s.id == trackingState.activeSession?.id) {
        totalLoggedTodaySeconds += trackingState.elapsedSeconds;
        activeIncluded = true;
      } else {
        totalLoggedTodaySeconds += TimeSessionDao.computeActiveDurationSeconds(
          s.startedAt,
          s.endedAt ?? (s.status == 'running' ? DateTime.now() : s.startedAt),
          s.pausedIntervals,
        );
      }
    }
    if (!activeIncluded && trackingState.activeSession != null) {
      totalLoggedTodaySeconds += trackingState.elapsedSeconds;
    }

    _trackSession(trackingState);
    final mode = ref.watch(focusModeProvider);
    final taskTarget = _targetSeconds(
      trackingState.activeSession?.linkedTaskId,
      todayTasks.value ?? const <Task>[],
    );
    // A task with its own length keeps that target; otherwise the mode's
    // rounds pace the session.
    final roundTarget = taskTarget == null && mode.rounds
        ? _roundBase + mode.minutes * 60
        : null;
    if (roundTarget != null &&
        trackingState.isRunning &&
        _breakEnds == null &&
        trackingState.elapsedSeconds >= roundTarget) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _roundDone(mode));
    }
    final upNext = (todayTasks.value ?? const <Task>[])
        .where(
          (t) =>
              t.actualCompletedDate == null &&
              (t.estimatedMinutes ?? 0) > 0 &&
              t.id != trackingState.activeSession?.linkedTaskId,
        )
        .take(3)
        .toList();

    return AscentScaffold(
      title: 'Focus',
      actions: const [HistoryAction(module: 'focus')],
      body: LayoutBuilder(
        builder: (context, box) {
          // One view on a normal phone: the clock stays put and today's
          // tasks scroll inside their own card. Short screens and large
          // text scroll the page instead.
          final top = <Widget>[
            _FocusHero(
              trackingState: trackingState,
              formatDuration: _formatDuration,
              taskTarget: taskTarget,
              roundBase: _roundBase,
              round: _round,
              mode: mode,
              breakLeft: _breakEnds == null ? null : _breakLeft,
              todayTotal: _formatHoursAndMinutes(totalLoggedTodaySeconds),
              onStart: () => showStartSessionSheet(context, ref),
              onPause: () =>
                  ref.read(timeTrackingProvider.notifier).pauseSession(),
              onResume: () =>
                  ref.read(timeTrackingProvider.notifier).resumeSession(),
              onNextRound: _nextRound,
              onSwitchTask: () {
                final tasks = todayTasks.value ?? [];
                _showSwitchTaskSheet(context, tasks);
              },
              onComplete: () {
                final title =
                    trackingState.activeSession?.label ?? 'Current session';
                final totalTime = _formatDuration(trackingState.elapsedSeconds);
                setState(_endBreak);
                _confirmCompleteSession(title, totalTime);
              },
            ),
            const SizedBox(height: 12),
            // Things with a length, one tap to focus on them.
            if (upNext.isNotEmpty) ...[
              _UpNextStrip(
                tasks: upNext,
                onStart: (task) => ref
                    .read(timeTrackingProvider.notifier)
                    .switchToTask(title: task.title, taskId: task.id),
              ),
              const SizedBox(height: 12),
            ],
            FocusWeekCard(onOpen: () => context.push('/history?module=focus')),
            const SizedBox(height: 12),
            const MusicCompanionCard(),
            const SizedBox(height: 16),

            // ── Today's Tasks ────────────────────────────────────────
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Today's tasks",
                  style: AscentTextStyles.labelLarge.copyWith(
                    color: context.textPrimary,
                  ),
                ),
                Text(
                  DateFormat('EEEE, MMM d').format(DateTime.now()),
                  style: AscentTextStyles.bodySmall.copyWith(
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ];
          // Task List
          final tasks = todayTasks.when(
            loading: () => const ListSkeleton(),
            error: (_, _) => const SizedBox.shrink(),
            data: (tasks) {
              if (tasks.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.s16),
                  child: Text(
                    'No tasks planned for today.\nAdd one below to get started!',
                    style: AscentTextStyles.bodyMedium.copyWith(
                      color: context.textMuted,
                    ),
                    textAlign: TextAlign.center,
                  ),
                );
              }

              final rows = tasks.map((task) {
                final isActive =
                    trackingState.activeSession?.linkedTaskId == task.id;
                final isDone = task.actualCompletedDate != null;

                // Find time spent on this task today
                final taskSeconds =
                    todayTasksAsync.value
                        ?.where((s) => s.linkedTaskId == task.id)
                        .fold<int>(0, (acc, s) {
                          return acc +
                              TimeSessionDao.computeActiveDurationSeconds(
                                s.startedAt,
                                s.endedAt ??
                                    (s.status == 'running'
                                        ? DateTime.now()
                                        : s.startedAt),
                                s.pausedIntervals,
                              );
                        }) ??
                    0;

                final isTodoOnly =
                    task.estimatedMinutes == null || task.estimatedMinutes == 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.s8),
                  child: _TaskRow(
                    task: task,
                    isActive: isActive,
                    isDone: isDone,
                    timeSpent: _formatMinutes(taskSeconds),
                    onEdit: () {
                      AddActivitySheet.show(context, existingTask: task);
                    },
                    onTap: isDone
                        ? null
                        : (isTodoOnly
                              ? () => AddActivitySheet.show(
                                  context,
                                  existingTask: task,
                                )
                              : () {
                                  ref
                                      .read(timeTrackingProvider.notifier)
                                      .switchToTask(
                                        title: task.title,
                                        taskId: task.id,
                                      );
                                }),
                    onToggleDone: () async {
                      final taskDao = ref.read(taskDaoProvider);
                      if (isDone) {
                        AscentSnackBar.show(
                          context,
                          message: 'Completed tasks cannot be reopened.',
                        );
                        return;
                      }
                      if (!isTodoOnly) {
                        AscentSnackBar.show(
                          context,
                          message:
                              'Timed activities complete after their focus target is reached.',
                        );
                        return;
                      }
                      await taskDao.markComplete(task.id);
                      ref.invalidate(todayFocusTaskProvider);
                    },
                  ),
                );
              }).toList();
              return Column(children: rows);
            },
          );
          final add = _AddTaskRow(
            controller: _addTaskController,
            onAdd: _addTaskForToday,
          );
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.s20),
            children: [
              ...top,
              tasks,
              const SizedBox(height: 12),
              add,
              const SizedBox(height: 32),
            ],
          );
        },
      ),
    );
  }
}

// ── Provider for today's tasks ─────────────────────────────────────────────────

final _todayTasksProvider = StreamProvider.family<List<Task>, DateTime>((
  ref,
  date,
) {
  final dao = ref.watch(taskDaoProvider);
  return dao.watchTasksByDate(date);
});

// ── Big Clock Card ─────────────────────────────────────────────────────────────

class _FocusHero extends StatelessWidget {
  const _FocusHero({
    required this.trackingState,
    required this.formatDuration,
    required this.taskTarget,
    required this.roundBase,
    required this.round,
    required this.mode,
    required this.breakLeft,
    required this.todayTotal,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onNextRound,
    required this.onSwitchTask,
    required this.onComplete,
  });

  final TimeTrackingState trackingState;
  final String Function(int) formatDuration;
  final int? taskTarget;
  final int roundBase, round;
  final FocusMode mode;
  final int? breakLeft;
  final String todayTotal;
  final VoidCallback onStart,
      onPause,
      onResume,
      onNextRound,
      onSwitchTask,
      onComplete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final session = trackingState.activeSession;
    final running = trackingState.isRunning;
    final paused = trackingState.isPaused;
    final elapsed = trackingState.elapsedSeconds;
    final onBreak = breakLeft != null;
    final rounds = session != null && taskTarget == null && mode.rounds;
    // What the ring measures: the task's target, this round, or a minute.
    final (int? goal, int done) = taskTarget != null
        ? (taskTarget, elapsed)
        : rounds
        ? (mode.minutes * 60, elapsed - roundBase)
        : (null, elapsed);
    final progress = session == null
        ? 0.0
        : goal != null
        ? done / goal
        : (elapsed % 60) / 60;
    final left = goal == null ? 0 : (goal - done).clamp(0, goal);
    final big = session == null
        ? (mode.rounds ? formatDuration(mode.minutes * 60) : '00:00')
        : goal != null
        ? formatDuration(left)
        : formatDuration(elapsed);
    final caption = session == null
        ? (todayTotal == '0m' ? 'Ready when you are' : 'Today $todayTotal')
        : paused && !onBreak
        ? 'Paused'
        : goal != null
        ? (left > 0 ? 'left · ${formatDuration(elapsed)} total' : 'Done')
        : 'Focusing';

    final Widget centre = onBreak
        ? BreathingBreak(secondsLeft: breakLeft!)
        : FocusRing(
            progress: progress,
            color: paused ? t.warning : t.action,
            breathing: running,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: goal != null ? 'Time left' : 'Focus time',
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      big,
                      key: const ValueKey('focus_clock'),
                      style: AscentTextStyles.focusTimer.copyWith(
                        color: paused ? t.labelSecondary : t.label,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(
                    color: paused ? t.warning : t.labelSecondary,
                  ),
                ),
              ],
            ),
          );

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            session?.label ?? 'What will you focus on?',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AscentTextStyles.label.copyWith(
              color: session == null ? t.labelSecondary : t.label,
            ),
          ),
          if (rounds) ...[
            const SizedBox(height: 8),
            FocusRoundDots(round: round),
          ],
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 350,
            ),
            child: KeyedSubtree(key: ValueKey(onBreak), child: centre),
          ),
          const SizedBox(height: 18),
          if (session == null) ...[
            const FocusModePicker(),
            const SizedBox(height: 16),
            AscentButton.primary(
              key: const ValueKey('focus_start'),
              label: 'Start focus',
              icon: AppIcons.playArrow,
              expanded: true,
              onPressed: () {
                HapticFeedback.selectionClick();
                onStart();
              },
            ),
          ] else if (onBreak)
            Row(
              children: [
                Expanded(
                  child: AscentButton.secondary(
                    key: const ValueKey('focus_finish'),
                    label: 'Finish',
                    icon: AppIcons.check,
                    onPressed: onComplete,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AscentButton.primary(
                    key: const ValueKey('focus_next_round'),
                    label: breakLeft! > 0 ? 'Skip break' : 'Next round',
                    icon: AppIcons.playArrow,
                    onPressed: onNextRound,
                  ),
                ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _RoundControl(
                  icon: AppIcons.swapHoriz,
                  tooltip: 'Switch task',
                  onTap: onSwitchTask,
                ),
                const SizedBox(width: AppSpace.s24),
                _RoundControl(
                  icon: running ? AppIcons.pause : AppIcons.playArrow,
                  tooltip: running ? 'Pause' : 'Resume',
                  primary: true,
                  onTap: running ? onPause : onResume,
                ),
                const SizedBox(width: AppSpace.s24),
                _RoundControl(
                  icon: AppIcons.check,
                  tooltip: 'Finish session',
                  onTap: onComplete,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Today's things that have a length: tap one to start focusing on it.
class _UpNextStrip extends StatelessWidget {
  const _UpNextStrip({required this.tasks, required this.onStart});
  final List<Task> tasks;
  final ValueChanged<Task> onStart;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Focus on next',
            style: AscentTextStyles.label.copyWith(color: t.label),
          ),
        ),
        for (final task in tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: t.surface,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: t.separator),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('focus_next_${task.id}'),
                onTap: () {
                  HapticFeedback.lightImpact();
                  onStart(task);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        Icon(AppIcons.playCircleOutline, color: t.action),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                        Text(
                          '${task.estimatedMinutes} min',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RoundControl extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool primary;

  const _RoundControl({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.primary = false,
  });

  @override
  State<_RoundControl> createState() => _RoundControlState();
}

class _RoundControlState extends State<_RoundControl> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final size = widget.primary ? 72.0 : 52.0;
    return Tooltip(
      message: widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.primary
                  ? context.tokens.actionFill
                  : context.tokens.actionTint,
              border: widget.primary
                  ? null
                  : Border.all(
                      color: g.line.withValues(alpha: 0.5),
                      width: 1.0,
                    ),
            ),
            child: Icon(
              widget.icon,
              size: widget.primary ? 34 : 24,
              color: widget.primary
                  ? context.tokens.onAction
                  : context.tokens.action,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Task Row ───────────────────────────────────────────────────────────────────

class _TaskRow extends StatelessWidget {
  final Task task;
  final bool isActive;
  final bool isDone;
  final String timeSpent;
  final VoidCallback? onTap;
  final VoidCallback onToggleDone;
  final VoidCallback? onEdit;

  const _TaskRow({
    required this.task,
    required this.isActive,
    required this.isDone,
    required this.timeSpent,
    this.onTap,
    required this.onToggleDone,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final isTodoOnly =
        task.estimatedMinutes == null || task.estimatedMinutes == 0;

    // One quiet meta line: only what matters (a timer length, high
    // priority, time spent), never shouty capital tags.
    final meta = [
      if (!isTodoOnly)
        task.estimatedMinutes == -1
            ? 'Flexible'
            : '${task.estimatedMinutes} min',
      if (isTodoOnly && task.priority.toLowerCase() == 'high') 'High priority',
      if (timeSpent != '0m') timeSpent,
    ].join(' · ');
    return AppTapArea(
      onTap: onTap,
      onLongPress: onEdit,
      borderRadius: AppGeometry.roundedr14,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s14,
          vertical: AppSpace.s11,
        ),
        decoration: AppCard.decoration(
          context,
          selected: isActive,
          night: BoxDecoration(
            color: isActive
                ? context.accentPrimary.withValues(alpha: 0.12)
                : context.bgSurface,
            borderRadius: AppGeometry.roundedr14,
            border: Border.all(
              color: isActive
                  ? context.accentPrimary.withValues(alpha: 0.4)
                  : context.divider,
              width: isActive ? 1.5 : 1.0,
            ),
          ),
        ),
        child: Row(
          children: [
            // Done checkbox
            AppGestureTap(
              onTap: onToggleDone,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 24,
                height: 24,
                decoration: AppTag.decoration(
                  context,
                  night: BoxDecoration(
                    color: isDone
                        ? context.accentPrimary.withValues(alpha: 0.15)
                        : AppPalette.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDone ? context.accentPrimary : context.divider,
                      width: AppBorderScale.w2,
                    ),
                  ),
                ),
                child: isDone
                    ? Icon(
                        AppIcons.check,
                        size: 14,
                        color: context.accentPrimary,
                      )
                    : null,
              ),
            ),
            const SizedBox(width: 12),

            // Task title + chips
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: AscentTextStyles.bodyMedium
                        .copyWith(
                          color: isDone
                              ? context.textMuted
                              : context.textPrimary,
                          decoration: isDone
                              ? TextDecoration.lineThrough
                              : null,
                        )
                        .merge(AppStateTypography.stateType6(state0: isActive)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.caption.copyWith(
                        color: isActive
                            ? context.accentPrimary
                            : context.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Active indicator / Finish chip (for To-Do) / Start timer button (for Timed)
            if (isActive)
              AppTag(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s8,
                  vertical: AppSpace.s4,
                ),
                nightDecoration: BoxDecoration(
                  color: context.accentPrimary,
                  borderRadius: AppGeometry.roundedr8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      AppIcons.radioButtonOn,
                      size: 10,
                      color: context.textOnPrimary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Active',
                      style: AppTypeRoles.typeRole3.copyWith(
                        color: context.textOnPrimary,
                      ),
                    ),
                  ],
                ),
              )
            else if (!isDone && !isTodoOnly) ...[
              Icon(
                AppIcons.playCircleOutline,
                size: 22,
                color: context.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Add Task Row ──────────────────────────────────────────────────────────────

class _AddTaskRow extends StatelessWidget {
  final TextEditingController controller;
  final Future<void> Function(String) onAdd;

  const _AddTaskRow({required this.controller, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Add a task for today...',
              prefixIcon: Icon(
                AppIcons.addCircleOutline,
                color: context.accentPrimary,
                size: 20,
              ),
            ),
            onSubmitted: onAdd,
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          style: context.surfaces.buttonStyle(
            IconButton.styleFrom(
              backgroundColor: context.accentPrimary,
              foregroundColor: context.textOnPrimary,
            ),
            filled: true,
            icon: true,
          ),
          icon: const Icon(AppIcons.add),
          onPressed: () => onAdd(controller.text),
        ),
      ],
    );
  }
}
