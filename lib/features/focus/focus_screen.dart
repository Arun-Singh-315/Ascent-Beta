import 'package:ascent/shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/history_action.dart';
import '../../shared/widgets/music_companion_card.dart';
import 'package:ascent/app/theme/text_styles.dart';
import 'package:ascent/app/theme/surface_tokens.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/color_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/live_session_bar.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/ascent_tokens.dart';
import 'focus_rounds.dart';

class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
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

    final hero = _FocusHero(
      trackingState: trackingState,
      formatDuration: _formatDuration,
      taskTarget: taskTarget,
      roundBase: _roundBase,
      round: _round,
      mode: mode,
      breakLeft: _breakEnds == null ? null : _breakLeft,
      todayTotal: _formatHoursAndMinutes(totalLoggedTodaySeconds),
      onStart: () => showStartSessionSheet(context, ref),
      onPause: () => ref.read(timeTrackingProvider.notifier).pauseSession(),
      onResume: () => ref.read(timeTrackingProvider.notifier).resumeSession(),
      onNextRound: _nextRound,
      onSwitchTask: () {
        final tasks = todayTasks.value ?? [];
        _showSwitchTaskSheet(context, tasks);
      },
      onComplete: () {
        final title = trackingState.activeSession?.label ?? 'Current session';
        final totalTime = _formatDuration(trackingState.elapsedSeconds);
        setState(_endBreak);
        _confirmCompleteSession(title, totalTime);
      },
    );
    final extras = <Widget>[
      // The next thing with a length, one tap to focus on it.
      if (upNext.isNotEmpty) ...[
        const SizedBox(height: 10),
        _UpNextRow(
          task: upNext.first,
          onStart: (task) => ref
              .read(timeTrackingProvider.notifier)
              .switchToTask(title: task.title, taskId: task.id),
        ),
      ],
      const SizedBox(height: 10),
      FocusWeekCard(onOpen: () => context.push('/history?module=focus')),
    ];

    return AscentScaffold(
      title: 'Focus',
      actions: [
        AscentButton.icon(
          key: const ValueKey('focus_music'),
          icon: AppIcons.headphones,
          tooltip: 'Music for focus',
          onPressed: () => showAscentFrostedDialog<void>(
            context: context,
            builder: (_) => const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Material(
                  type: MaterialType.transparency,
                  child: MusicCompanionCard(),
                ),
              ),
            ),
          ),
        ),
        const HistoryAction(module: 'focus'),
      ],
      // Everything on one screen, no scrolling: the ring takes whatever
      // room is left. Only a very short screen (huge text) scrolls.
      body: LayoutBuilder(
        builder: (context, box) {
          final roomy =
              box.maxHeight >= 520 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.3;
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (roomy) Expanded(child: hero) else hero,
              ...extras,
              const SizedBox(height: 12),
            ],
          );
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: roomy
                ? content
                : SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: content,
                  ),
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Fill the space given; the ring is whatever is left after the
      // label, chips and buttons (between 150 and 300 px).
      final bounded = box.hasBoundedHeight;
      final reserve = trackingState.activeSession == null ? 250.0 : 190.0;
      final ring = bounded
          ? (box.maxHeight - reserve).clamp(150.0, 300.0)
          : 200.0;
      return _build(context, math.min(ring, box.maxWidth - 40), fill: bounded);
    },
  );

  Widget _build(BuildContext context, double ringSize, {required bool fill}) {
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
            size: ringSize,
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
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
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 350,
            ),
            child: KeyedSubtree(key: ValueKey(onBreak), child: centre),
          ),
          const SizedBox(height: 8),
          if (session == null) ...[
            const FocusModePicker(),
            const SizedBox(height: 12),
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

/// The next thing with a length: one row, tap to start focusing on it.
class _UpNextRow extends StatelessWidget {
  const _UpNextRow({required this.task, required this.onStart});
  final Task task;
  final ValueChanged<Task> onStart;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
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
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(AppIcons.playCircleOutline, color: t.action),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Next: ${task.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(color: t.label),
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
