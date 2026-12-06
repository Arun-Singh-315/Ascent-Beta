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
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/history_action.dart';
import '../../shared/widgets/music_companion_card.dart';
import 'focus_rounds.dart';
import '../../shared/share/share_out.dart';

const _lengthKey = 'focus_length_v1';
const _notesKey = 'focus_notes_v1';

/// Focus, kept simple: say what you'll focus on (or tap one of today's
/// things), Start, a big timer, Done. On Done you can mark the thing done
/// and write what you got done; it goes into today's focus log (and Mind
/// if you like).
class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
  final _what = TextEditingController();
  final _note = TextEditingController();
  int? _taskId;
  late int _minutes =
      ref.read(sharedPreferencesProvider).getInt(_lengthKey) ?? 0;
  String? _error;

  // Finishing: the session is paused and the "nice work" panel shows.
  bool _finishing = false;
  bool _markDone = true;
  bool _toMind = false;
  bool _saving = false;
  bool _timeUp = false;

  /// Kept going after Time's up: this session now has no limit.
  int? _limitOffFor;

  int _goalFor(TimeSession? session) =>
      session == null || session.id == _limitOffFor ? 0 : _minutes * 60;

  @override
  void dispose() {
    _what.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  Future<void> _start() async {
    final title = _what.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Say what you’ll focus on, or tap one below');
      return;
    }
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _timeUp = false;
    });
    try {
      await ref
          .read(timeTrackingProvider.notifier)
          .switchToTask(title: title, taskId: _taskId, autoStart: true);
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not start. Try again.');
      }
    }
  }

  Future<void> _done() async {
    HapticFeedback.mediumImpact();
    final tracker = ref.read(timeTrackingProvider.notifier);
    if (ref.read(timeTrackingProvider).isRunning) await tracker.pauseSession();
    if (mounted) {
      setState(() {
        _finishing = true;
        _markDone = true;
        _toMind = false;
        _note.clear();
      });
    }
  }

  Future<void> _keepGoing() async {
    HapticFeedback.selectionClick();
    final session = ref.read(timeTrackingProvider).activeSession;
    setState(() {
      if (_timeUp) _limitOffFor = session?.id;
      _finishing = false;
      _timeUp = false;
    });
    await ref.read(timeTrackingProvider.notifier).resumeSession();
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
    if (mounted) setState(() => _finishing = false);
  }

  void _setLength(int m) {
    HapticFeedback.selectionClick();
    setState(() => _minutes = m);
    ref.read(sharedPreferencesProvider).setInt(_lengthKey, m);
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

  @override
  Widget build(BuildContext context) {
    final tracking = ref.watch(timeTrackingProvider);
    final session = tracking.activeSession;
    final elapsed = tracking.elapsedSeconds;
    // A length was chosen: when it is reached, pause and offer Done.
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
      actions: [
        AscentButton.icon(
          key: const ValueKey('focus_music'),
          icon: AppIcons.headphones,
          tooltip: 'Music for focus',
          onPressed: _openMusic,
        ),
        const HistoryAction(module: 'focus'),
      ],
      body: LayoutBuilder(
        builder: (context, box) {
          final roomy =
              box.maxHeight >= 520 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.3;
          final content = Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: body,
          );
          return roomy
              ? content
              : SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: content,
                );
        },
      ),
    );
  }

  // -- Idle ------------------------------------------------------------------

  Widget _idle() {
    final t = context.tokens;
    final things =
        (ref.watch(_todayTasksProvider(_today)).value ?? const <Task>[])
            // Doses are taken, not focused on (CLAUDE.md §2.11).
            .where(
              (x) =>
                  x.actualCompletedDate == null &&
                  !MedicineService.isDoseTask(x.title, x.notes),
            )
            .take(4)
            .toList();
    return Column(
      key: const ValueKey('focus_idle'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'What will you focus on?',
          style: AscentTextStyles.greeting.copyWith(color: t.label),
        ),
        const SizedBox(height: 12),
        AppTextField(
          key: const ValueKey('focus_what'),
          controller: _what,
          hintText: 'e.g. Write the report',
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.go,
          onChanged: (_) => setState(() {
            _taskId = null;
            _error = null;
          }),
          onSubmitted: (_) => _start(),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              _error!,
              style: AscentTextStyles.meta.copyWith(color: t.danger),
            ),
          ),
        if (things.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'From today',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final x in things)
                AppChip(
                  key: ValueKey('focus_pick_${x.id}'),
                  label: x.title.length > 28
                      ? '${x.title.substring(0, 27)}…'
                      : x.title,
                  isSelected: _taskId == x.id,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _what.text = x.title;
                      _taskId = x.id;
                      _error = null;
                      final m = x.estimatedMinutes ?? 0;
                      if (m == 25 || m == 50) _minutes = m;
                    });
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Text(
          'How long',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final (m, label) in const [
              (0, 'No limit'),
              (25, '25 min'),
              (50, '50 min'),
            ])
              AppChip(
                key: ValueKey('focus_length_$m'),
                label: label,
                isSelected: _minutes == m,
                onTap: () => _setLength(m),
              ),
          ],
        ),
        const SizedBox(height: 20),
        AscentButton.primary(
          key: const ValueKey('focus_start'),
          label: 'Start focus',
          icon: AppIcons.playArrow,
          expanded: true,
          onPressed: _start,
        ),
        const SizedBox(height: 20),
        _TodayLog(day: _today),
        const SizedBox(height: 10),
        FocusWeekCard(onOpen: () => context.push('/history?module=focus')),
      ],
    );
  }

  // -- Running ---------------------------------------------------------------

  Widget _running(TimeTrackingState tracking) {
    final t = context.tokens;
    final s = tracking.activeSession!;
    final elapsed = tracking.elapsedSeconds;
    final goal = _goalFor(s);
    final left = goal > 0 ? (goal - elapsed).clamp(0, goal) : 0;
    final paused = tracking.isPaused;
    return LayoutBuilder(
      key: const ValueKey('focus_running'),
      builder: (context, box) {
        final ring = box.hasBoundedHeight
            ? math
                  .min(box.maxWidth - 32, box.maxHeight - 230)
                  .clamp(160.0, 320.0)
            : 240.0;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              paused ? 'Paused' : 'Focusing on',
              style: AscentTextStyles.meta.copyWith(
                color: paused ? t.warning : t.labelSecondary,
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
            const SizedBox(height: 20),
            FocusRing(
              size: ring,
              progress: goal > 0 ? elapsed / goal : 0,
              color: paused ? t.warning : t.action,
              breathing: !paused,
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
                    goal > 0 ? 'left' : 'so far',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: AscentButton.secondary(
                    key: const ValueKey('focus_pause'),
                    expanded: true,
                    label: paused ? 'Resume' : 'Pause',
                    icon: paused ? AppIcons.playArrow : AppIcons.pause,
                    onPressed: () => paused
                        ? ref
                              .read(timeTrackingProvider.notifier)
                              .resumeSession()
                        : ref
                              .read(timeTrackingProvider.notifier)
                              .pauseSession(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AscentButton.primary(
                    key: const ValueKey('focus_done'),
                    expanded: true,
                    label: 'Done',
                    icon: AppIcons.check,
                    onPressed: _done,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  // -- Finish ----------------------------------------------------------------

  Widget _finishPanel(TimeSession s, int seconds) {
    final t = context.tokens;
    return Column(
      key: const ValueKey('focus_finish'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _timeUp ? 'Time’s up. Nice work.' : 'Nice work.',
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
        const SizedBox(height: 8),
        if (s.linkedTaskId != null)
          AscentSwitchRow(
            key: const ValueKey('focus_mark_done'),
            title: 'Mark “${s.label}” done',
            value: _markDone,
            onChanged: (v) => setState(() => _markDone = v),
          ),
        AscentSwitchRow(
          key: const ValueKey('focus_to_mind'),
          title: 'Also save the note in Mind',
          value: _toMind,
          onChanged: (v) => setState(() => _toMind = v),
        ),
        const SizedBox(height: 16),
        AscentButton.primary(
          key: const ValueKey('focus_save'),
          label: 'Save to log',
          icon: AppIcons.check,
          expanded: true,
          loading: _saving,
          onPressed: () => _save(s, seconds),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AscentButton.secondary(
                key: const ValueKey('focus_keep_going'),
                expanded: true,
                label: 'Keep going',
                icon: AppIcons.playArrow,
                onPressed: _keepGoing,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AscentButton.ghost(
                key: const ValueKey('focus_discard'),
                expanded: true,
                label: 'Discard',
                onPressed: _discard,
              ),
            ),
          ],
        ),
      ],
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
    if (sessions.isEmpty) return const SizedBox.shrink();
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
                '🎯 Focus today · ${_duration(total)}',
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
        if (sessions.length > shown.length)
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.ghost(
              label: 'See all ${sessions.length}',
              compact: true,
              onPressed: () => context.push('/history?module=focus'),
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
