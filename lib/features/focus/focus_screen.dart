import 'dart:convert';
import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/motion/ascent_motion.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/music_companion_card.dart';
import 'focus_rounds.dart';

const _lengthKey = 'focus_length_v1';
const _notesKey = 'focus_notes_v1';
const _autoMarkDoneKey = 'focus_auto_mark_done_v1';
const _ringBreatheKey = 'focus_ring_breathe_v1';

/// Focus — structured two-step flow (23 Dec 2026):
/// 1. Setup card: collect what & how long (clean input + dropdown, zero chip
///    wall), filled below with this week's bars, recent sessions and a clear
///    History link.
/// 2. Practical workspace: hero timer ring with integrated Music pill, labeled
///    Pause / +5m / Done buttons, Today's task queue with instant Switch, and
///    a quick note field.
/// Header holds only Settings.
class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
  final _what = TextEditingController();
  final _note = TextEditingController();
  final _quickNote = TextEditingController();
  int? _taskId;
  late int _minutes =
      ref.read(sharedPreferencesProvider).getInt(_lengthKey) ?? 25;
  late bool _autoMarkDone =
      ref.read(sharedPreferencesProvider).getBool(_autoMarkDoneKey) ?? true;
  late bool _ringBreathe =
      ref.read(sharedPreferencesProvider).getBool(_ringBreatheKey) ?? true;
  String? _error;

  bool _finishing = false;
  bool _markDone = true;
  bool _toMind = false;
  bool _saving = false;
  bool _timeUp = false;

  /// Extra minutes added with `+5m` during the current session.
  int _extraSeconds = 0;

  /// Kept going after Time's up: this session now has no limit.
  int? _limitOffFor;

  int _goalFor(TimeSession? session) {
    if (session == null || session.id == _limitOffFor) return 0;
    final base = _minutes * 60;
    if (base <= 0) return _extraSeconds;
    return base + _extraSeconds;
  }

  @override
  void dispose() {
    _what.dispose();
    _note.dispose();
    _quickNote.dispose();
    super.dispose();
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  String _durationLabel(int m) => m <= 0 ? 'No limit' : '$m min';

  Future<void> _start({String? titleOverride, int? taskIdOverride}) async {
    final title = (titleOverride ?? _what.text).trim();
    final taskId = titleOverride != null ? taskIdOverride : _taskId;
    if (title.isEmpty) {
      setState(() => _error = 'Enter a task or tap Pick to choose one');
      return;
    }
    AscentHaptics.lightImpact();
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _timeUp = false;
      _extraSeconds = 0;
      _limitOffFor = null;
      if (titleOverride != null) {
        _what.text = title;
        _taskId = taskIdOverride;
      }
    });
    try {
      await ref
          .read(timeTrackingProvider.notifier)
          .switchToTask(title: title, taskId: taskId, autoStart: true);
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not start. Try again.');
      }
    }
  }

  Future<void> _switchTo(Task task) async {
    AscentHaptics.selectionClick();
    await _start(titleOverride: task.title, taskIdOverride: task.id);
    if (!mounted) return;
    AscentSnackBar.show(context, message: 'Switched to ${task.title}');
  }

  Future<void> _done() async {
    AscentHaptics.mediumImpact();
    final tracker = ref.read(timeTrackingProvider.notifier);
    if (ref.read(timeTrackingProvider).isRunning) await tracker.pauseSession();
    if (mounted) {
      setState(() {
        _finishing = true;
        _markDone = _autoMarkDone;
        _toMind = false;
        _note.clear();
      });
    }
  }

  void _addFiveMinutes() {
    AscentHaptics.selectionClick();
    setState(() {
      final session = ref.read(timeTrackingProvider).activeSession;
      if (session != null && session.id == _limitOffFor) {
        _limitOffFor = null;
        final elapsed = ref.read(timeTrackingProvider).elapsedSeconds;
        _extraSeconds = elapsed + 5 * 60 - (_minutes * 60);
      } else {
        _extraSeconds += 5 * 60;
      }
    });
    AscentSnackBar.show(context, message: '+5 min added');
  }

  Future<void> _keepGoing() async {
    AscentHaptics.selectionClick();
    final session = ref.read(timeTrackingProvider).activeSession;
    setState(() {
      if (_timeUp) _limitOffFor = session?.id;
      _finishing = false;
      _timeUp = false;
    });
    await ref.read(timeTrackingProvider.notifier).resumeSession();
  }

  Future<void> _saveQuickNote(TimeSession session) async {
    final text = _quickNote.text.trim();
    if (text.isEmpty) return;
    AscentHaptics.lightImpact();
    FocusScope.of(context).unfocus();
    _quickNote.clear();
    final dao = ref.read(databaseProvider).thoughtDao;
    await dao.insertThought(
      ThoughtTableCompanion.insert(
        content: '${session.label}: $text',
        createdAt: Value(DateTime.now()),
      ),
    );
    if (!mounted) return;
    AscentSnackBar.show(context, message: 'Note saved to Mind');
  }

  Future<void> _save(TimeSession session, int seconds) async {
    if (_saving) return;
    setState(() => _saving = true);
    final prefs = ref.read(sharedPreferencesProvider);
    final note = _note.text.trim();
    try {
      if (note.isNotEmpty) {
        final notes = Map<String, dynamic>.from(
          jsonDecode(prefs.getString(_notesKey) ?? '{}') as Map,
        );
        notes['${session.id}'] = note;
        await prefs.setString(_notesKey, jsonEncode(notes));
        if (_toMind) {
          await ref
              .read(databaseProvider)
              .thoughtDao
              .insertThought(
                ThoughtTableCompanion.insert(
                  content: '${session.label} (${_duration(seconds)}): $note',
                  createdAt: Value(DateTime.now()),
                ),
              );
        }
      }
      await ref
          .read(timeTrackingProvider.notifier)
          .finishSession(markDone: _markDone && session.linkedTaskId != null);
      if (!mounted) return;
      AscentSnackBar.applaud(
        context,
        message: '${_duration(seconds)} on ${session.label} · logged',
      );
      setState(() {
        _finishing = false;
        _saving = false;
        _timeUp = false;
        _extraSeconds = 0;
        _what.clear();
        _taskId = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AscentSnackBar.error(context, message: 'Could not save. Try again.');
      }
    }
  }

  Future<void> _discard() async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Discard this session?',
      content: 'The time won’t be logged.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep it',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    await ref.read(timeTrackingProvider.notifier).abandonSession();
    if (mounted) {
      setState(() {
        _finishing = false;
        _extraSeconds = 0;
      });
    }
  }

  void _setLength(int m) {
    AscentHaptics.selectionClick();
    setState(() => _minutes = m);
    ref.read(sharedPreferencesProvider).setInt(_lengthKey, m);
  }

  Future<void> _pickDuration() async {
    final choice = await showAscentActionMenu<int>(
      context: context,
      title: 'Session duration',
      actions: const [
        AscentAction(15, '15 min', AppIcons.timer),
        AscentAction(25, '25 min', AppIcons.timer),
        AscentAction(45, '45 min', AppIcons.timer),
        AscentAction(60, '60 min', AppIcons.timer),
        AscentAction(-1, 'Custom minutes…', AppIcons.edit),
        AscentAction(0, 'No limit', AppIcons.allInclusive),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == -1) {
      await _promptCustomDuration();
    } else {
      _setLength(choice);
    }
  }

  Future<void> _promptCustomDuration() async {
    final ctrl = TextEditingController(text: _minutes > 0 ? '$_minutes' : '30');
    final picked = await showAscentFrostedDialog<int>(
      context: context,
      builder: (ctx) => AscentDialog(
        title: 'Custom duration',
        contentWidget: AppTextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          hintText: 'Minutes (e.g. 35)',
        ),
        actions: [
          AscentButton.secondary(
            label: 'Cancel',
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          AscentButton.primary(
            label: 'Set',
            compact: true,
            onPressed: () {
              final v = int.tryParse(ctrl.text.trim());
              Navigator.of(
                ctx,
              ).pop(v != null && v > 0 ? v.clamp(1, 240) : null);
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (picked != null && mounted) _setLength(picked);
  }

  Future<void> _pickTask(List<Task> tasks) async {
    if (tasks.isEmpty) {
      AscentSnackBar.show(context, message: 'No open tasks left for today');
      return;
    }
    final t = context.tokens;
    final picked = await showAscentSheet<Task>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s12,
          AppSpace.s16,
          AppSpace.s20,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pick from today',
                      style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                    ),
                  ),
                  AscentButton.icon(
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: tasks.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: t.separator),
                  itemBuilder: (_, i) {
                    final task = tasks[i];
                    return ListTile(
                      key: ValueKey('focus_pick_${task.id}'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      title: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                      trailing: task.estimatedMinutes != null
                          ? Text(
                              '${task.estimatedMinutes}m',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            )
                          : Icon(
                              AppIcons.chevronRight,
                              size: 18,
                              color: t.labelTertiary,
                            ),
                      onTap: () => Navigator.of(ctx).pop(task),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    AscentHaptics.selectionClick();
    setState(() {
      _what.text = picked.title;
      _taskId = picked.id;
      _error = null;
      final m = picked.estimatedMinutes ?? 0;
      if (m > 0) _minutes = m;
    });
  }

  void _openSettings() {
    showAscentSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final t = ctx.tokens;
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s12,
              AppSpace.s16,
              AppSpace.s20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Focus settings',
                        style: AscentTextStyles.nowTitle.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    AscentButton.icon(
                      icon: AppIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Default duration',
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  trailing: AscentButton.secondary(
                    label: _durationLabel(_minutes),
                    compact: true,
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await _pickDuration();
                    },
                  ),
                ),
                Divider(height: 1, color: t.separator),
                _CheckOptionRow(
                  title: 'Mark linked task done by default',
                  checked: _autoMarkDone,
                  onTap: () {
                    final next = !_autoMarkDone;
                    setSheet(() {});
                    setState(() => _autoMarkDone = next);
                    ref
                        .read(sharedPreferencesProvider)
                        .setBool(_autoMarkDoneKey, next);
                  },
                ),
                Divider(height: 1, color: t.separator),
                _CheckOptionRow(
                  title: 'Gentle breathing glow on timer ring',
                  checked: _ringBreathe,
                  onTap: () {
                    final next = !_ringBreathe;
                    setSheet(() {});
                    setState(() => _ringBreathe = next);
                    ref
                        .read(sharedPreferencesProvider)
                        .setBool(_ringBreatheKey, next);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openMusic() => showAscentFrostedDialog<void>(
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
  );

  List<Task> _openTodayTasks() =>
      (ref.watch(_todayTasksProvider(_today)).value ?? const <Task>[])
          .where(
            (x) =>
                x.actualCompletedDate == null &&
                !MedicineService.isDoseTask(x.title, x.notes),
          )
          .toList();

  @override
  Widget build(BuildContext context) {
    final tracking = ref.watch(timeTrackingProvider);
    final session = tracking.activeSession;
    final elapsed = tracking.elapsedSeconds;

    if (session != null &&
        tracking.isRunning &&
        !_finishing &&
        _goalFor(session) > 0 &&
        elapsed >= _goalFor(session)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || _finishing) return;
        setState(() => _timeUp = true);
        await _done();
      });
    }

    final Widget body;
    if (session != null && _finishing) {
      body = _finishPanel(session, elapsed);
    } else if (session != null) {
      body = _running(tracking);
    } else {
      body = _idle();
    }

    return AscentScaffold(
      title: 'Focus',
      subtitle: 'Ascent Focus · calm deep work',
      showFeatureHelp: false,
      actions: [
        AscentButton.icon(
          key: const ValueKey('focus_settings'),
          icon: AppIcons.tune,
          tooltip: 'Focus settings',
          onPressed: _openSettings,
        ),
      ],
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: body,
      ),
    );
  }

  // -- Step 1: Setup (no chip wall, fills screen usefully) -------------------

  Widget _idle() {
    final t = context.tokens;
    final tasks = _openTodayTasks();
    return Column(
      key: const ValueKey('focus_idle'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AscentEntrance(
          index: 0,
          child: AscentTonalCard(
            radius: 22,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Plan this session',
                  style: AscentTextStyles.nowTitle.copyWith(color: t.label),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: AppTextField(
                        key: const ValueKey('focus_what'),
                        controller: _what,
                        hintText: 'What are you working on?',
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.go,
                        onChanged: (_) => setState(() {
                          _taskId = null;
                          _error = null;
                        }),
                        onSubmitted: (_) => _start(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AscentButton.secondary(
                      key: const ValueKey('focus_pick_task'),
                      label: 'Pick',
                      compact: true,
                      onPressed: () => _pickTask(tasks),
                    ),
                  ],
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      _error!,
                      style: AscentTextStyles.meta.copyWith(color: t.danger),
                    ),
                  ),
                const SizedBox(height: 12),
                Divider(height: 1, color: t.separator.withValues(alpha: 0.6)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Duration',
                        style: AscentTextStyles.row.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ),
                    AscentButton.secondary(
                      key: const ValueKey('focus_length_picker'),
                      label: '${_durationLabel(_minutes)} ▾',
                      compact: true,
                      onPressed: _pickDuration,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                AscentButton.primary(
                  key: const ValueKey('focus_start'),
                  label: 'Start focus',
                  icon: AppIcons.playArrow,
                  expanded: true,
                  onPressed: _start,
                ),
              ],
            ),
          ),
        ),
        if (tasks.isNotEmpty) ...[
          const SizedBox(height: 16),
          AscentEntrance(
            index: 1,
            child: AscentTonalCard(
              radius: 20,
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'UP NEXT TODAY',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < tasks.take(3).length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        color: t.separator.withValues(alpha: 0.6),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tasks[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.row.copyWith(
                                color: t.label,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AscentButton.ghost(
                            key: ValueKey('focus_start_task_${tasks[i].id}'),
                            label: 'Start',
                            compact: true,
                            onPressed: () => _start(
                              titleOverride: tasks[i].title,
                              taskIdOverride: tasks[i].id,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FocusWeekCard(onOpen: () => context.push('/history?module=focus')),
        const SizedBox(height: 12),
        _TodayLog(day: _today),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: AscentButton.ghost(
            key: const ValueKey('focus_open_history'),
            label: 'View full history ›',
            compact: true,
            onPressed: () => context.push('/history?module=focus'),
          ),
        ),
      ],
    );
  }

  // -- Step 2: Practical Workspace -------------------------------------------

  Widget _running(TimeTrackingState tracking) {
    final t = context.tokens;
    final s = tracking.activeSession!;
    final elapsed = tracking.elapsedSeconds;
    final goal = _goalFor(s);
    final left = goal > 0 ? (goal - elapsed).clamp(0, goal) : 0;
    final paused = tracking.isPaused;
    final queue = _openTodayTasks()
        .where((task) => task.id != s.linkedTaskId && task.title != s.label)
        .take(4)
        .toList();

    return Column(
      key: const ValueKey('focus_running'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: (paused ? t.warning : t.action).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AscentLivePulse(
                  color: paused ? t.warning : t.action,
                  size: 6,
                  active: !paused,
                ),
                const SizedBox(width: 4),
                Text(
                  paused ? 'Paused' : 'Focusing on',
                  style: AscentTextStyles.meta.copyWith(
                    color: paused ? t.warning : t.action,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          s.label,
          key: const ValueKey('focus_label'),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.homeTitle.copyWith(color: t.label),
        ),
        const SizedBox(height: 12),
        Center(
          child: FocusRing(
            size: 196,
            progress: goal > 0 ? elapsed / goal : 0,
            color: paused ? t.warning : t.action,
            breathing: _ringBreathe && !paused,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _clock(goal > 0 ? left : elapsed),
                    key: const ValueKey('focus_clock'),
                    style: AscentTextStyles.focusTimer.copyWith(
                      color: paused ? t.labelSecondary : t.label,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  goal > 0 ? 'left' : 'elapsed',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                _IntegratedMusicPill(
                  key: const ValueKey('focus_music'),
                  active: !paused,
                  onTap: _openMusic,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: AscentButton.secondary(
                key: const ValueKey('focus_pause'),
                expanded: true,
                label: paused ? 'Resume' : 'Pause',
                onPressed: () => paused
                    ? ref.read(timeTrackingProvider.notifier).resumeSession()
                    : ref.read(timeTrackingProvider.notifier).pauseSession(),
              ),
            ),
            const SizedBox(width: 8),
            AscentButton.secondary(
              key: const ValueKey('focus_plus_five'),
              label: '+5m',
              onPressed: _addFiveMinutes,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AscentButton.primary(
                key: const ValueKey('focus_done'),
                expanded: true,
                label: 'Done',
                onPressed: _done,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        // Practical workspace: switchable Today queue + quick note to Mind.
        AscentTonalCard(
          radius: 20,
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (queue.isNotEmpty) ...[
                Text(
                  'SWITCH TO',
                  style: AscentTextStyles.eyebrow.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < queue.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: t.separator),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            queue[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AscentButton.ghost(
                          label: 'Switch',
                          compact: true,
                          onPressed: () => _switchTo(queue[i]),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Divider(height: 1, color: t.separator),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      key: const ValueKey('focus_quick_note'),
                      controller: _quickNote,
                      hintText: 'Jot a quick note to Mind…',
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveQuickNote(s),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AscentButton.secondary(
                    label: 'Add',
                    compact: true,
                    onPressed: () => _saveQuickNote(s),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // -- Step 3: Finish (clear check buttons, not switches) --------------------

  Widget _finishPanel(TimeSession s, int seconds) {
    final t = context.tokens;
    return Column(
      key: const ValueKey('focus_finish'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AscentTonalCard(
          radius: 22,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _timeUp ? 'Time’s up. Nice work.' : 'Session finished',
                style: AscentTextStyles.greeting.copyWith(color: t.label),
              ),
              const SizedBox(height: 4),
              Text(
                '${_duration(seconds)} on ${s.label}',
                key: const ValueKey('focus_finish_summary'),
                style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
              ),
              const SizedBox(height: 16),
              AppTextField(
                key: const ValueKey('focus_note'),
                controller: _note,
                hintText: 'What did you get done? (optional)',
                minLines: 3,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 12),
              if (s.linkedTaskId != null) ...[
                _CheckOptionRow(
                  key: const ValueKey('focus_mark_done'),
                  title: 'Mark “${s.label}” done',
                  checked: _markDone,
                  onTap: () => setState(() => _markDone = !_markDone),
                ),
                Divider(height: 1, color: t.separator),
              ],
              _CheckOptionRow(
                key: const ValueKey('focus_to_mind'),
                title: 'Also save note to Mind',
                checked: _toMind,
                onTap: () => setState(() => _toMind = !_toMind),
              ),
              const SizedBox(height: 16),
              AscentButton.primary(
                key: const ValueKey('focus_save'),
                label: 'Save session',
                expanded: true,
                loading: _saving,
                onPressed: () => _save(s, seconds),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: AscentButton.secondary(
                      key: const ValueKey('focus_keep_going'),
                      expanded: true,
                      label: 'Keep going',
                      onPressed: _keepGoing,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AscentButton.destructive(
                      key: const ValueKey('focus_discard'),
                      expanded: true,
                      label: 'Discard',
                      onPressed: _discard,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Subtle animated music control integrated directly inside the timer ring.
class _IntegratedMusicPill extends StatefulWidget {
  const _IntegratedMusicPill({
    super.key,
    required this.active,
    required this.onTap,
  });

  final bool active;
  final VoidCallback onTap;

  @override
  State<_IntegratedMusicPill> createState() => _IntegratedMusicPillState();
}

class _IntegratedMusicPillState extends State<_IntegratedMusicPill>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  bool get _isTesting =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  void _sync() {
    final animate =
        widget.active &&
        !_isTesting &&
        !MediaQuery.disableAnimationsOf(context);
    if (animate && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!animate && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_IntegratedMusicPill old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: widget.onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: t.separator),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _ctrl,
              builder: (_, _) => Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      width: 2.5,
                      height: widget.active
                          ? 4.0 +
                                6.0 *
                                    (0.5 +
                                        0.5 *
                                            math.sin(
                                              _ctrl.value * 2 * math.pi +
                                                  i * 1.3,
                                            ))
                          : 5.0,
                      margin: const EdgeInsets.only(right: 2),
                      decoration: BoxDecoration(
                        color: widget.active ? t.action : t.labelTertiary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              'Music',
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CheckOptionRow extends StatelessWidget {
  const _CheckOptionRow({
    super.key,
    required this.title,
    required this.checked,
    required this.onTap,
  });

  final String title;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            AscentTick(done: checked, size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: AscentTextStyles.row.copyWith(color: t.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _clock(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

String _duration(int seconds) {
  final m = (seconds / 60).round();
  if (m < 1) return 'Under a minute';
  if (m < 60) return '$m min';
  return '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
}

/// Today's finished sessions, newest first, with the note you wrote.
class _TodayLog extends ConsumerWidget {
  const _TodayLog({required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final sessions =
        (ref.watch(todayTimeSessionsProvider(day)).value ??
                const <TimeSession>[])
            .where((s) => s.status == 'completed')
            .toList()
          ..sort(
            (a, b) =>
                (b.endedAt ?? b.startedAt).compareTo(a.endedAt ?? a.startedAt),
          );
    if (sessions.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.separator),
        ),
        child: Text(
          'No sessions logged yet today.',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      );
    }
    Map<String, dynamic> notes = const {};
    try {
      notes = Map<String, dynamic>.from(
        jsonDecode(
              ref.watch(sharedPreferencesProvider).getString(_notesKey) ?? '{}',
            )
            as Map,
      );
    } catch (_) {}
    int secs(TimeSession s) => TimeSessionDao.computeActiveDurationSeconds(
      s.startedAt,
      s.endedAt ?? s.startedAt,
      s.pausedIntervals,
    );
    final total = sessions.fold<int>(0, (a, s) => a + secs(s));
    final shown = sessions.take(3).toList();
    return Column(
      key: const ValueKey('focus_log'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Today · ${_duration(total)}',
                style: AscentTextStyles.label.copyWith(color: t.label),
              ),
            ),
            ShareAction(
              key: const ValueKey('focus_share'),
              title: 'Share today’s focus',
              tooltip: 'Share today’s focus',
              text: () => [
                'Focus today · ${_duration(total)}',
                '',
                for (final s in sessions)
                  '• ${s.label} · ${_duration(secs(s))}'
                      '${notes['${s.id}'] is String ? ': ${notes['${s.id}']}' : ''}',
                '',
                '— shared from Ascent',
              ].join('\n'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final s in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              key: ValueKey('focus_log_${s.id}'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.separator),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(AppIcons.checkCircle, size: 18, color: t.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.row.copyWith(color: t.label),
                        ),
                        if (notes['${s.id}'] case final String note)
                          Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    [
                      _duration(secs(s)),
                      if (s.endedAt != null)
                        DateFormat('h:mm a').format(s.endedAt!).toLowerCase(),
                    ].join(' · '),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

final _todayTasksProvider = StreamProvider.autoDispose
    .family<List<Task>, DateTime>((ref, date) {
      final dao = ref.watch(taskDaoProvider);
      return dao.watchTasksByDate(date);
    });
