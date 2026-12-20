import 'dart:async';

import '../../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/buddy/buddy_plans.dart';
import '../../../core/buddy/plan_days.dart';
import '../../buddy/plan_pad_screen.dart';
import '../../../core/buddy/day_state.dart';
import '../../buddy/day_check.dart';
import '../v7/home_buddy_v7.dart';
import '../../../core/providers/database_provider.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../model/home_day_provider.dart';
import '../v7/home_region.dart';
import '../../buddy/your_plans_screen.dart';
import '../../../core/actions/thing_action.dart';
import '../../today/add_activity_sheet.dart';
import '../../today/call_flow.dart';
import 'activity_row_item.dart';
export '../model/now_focus.dart';

/// Home's "what should I do now?" card. One focus, one primary action.
class HomeNowCard extends ConsumerStatefulWidget {
  const HomeNowCard({super.key, this.onNavy = false, this.bare = false});

  /// Drawn inside Home's navy summary card (one card for the day and what
  /// to do now): white text, white buttons, no frame and no rail.
  final bool onNavy;

  /// Flat, inside another card (Home's top card): no box of its own.
  final bool bare;

  @override
  ConsumerState<HomeNowCard> createState() => _HomeNowCardState();
}

class _HomeNowCardState extends ConsumerState<HomeNowCard> {
  bool _busy = false;

  /// Redraws on each minute boundary so countdowns, the block ring and
  /// "Then · in 12 min" stay true. Skips while Home is off-screen.
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _scheduleMinute();
  }

  void _scheduleMinute() {
    final now = DateTime.now();
    final wait = Duration(
      seconds: 60 - now.second,
      milliseconds: -now.millisecond,
    );
    _minute = Timer(wait, () {
      if (!mounted) return;
      if (TickerMode.valuesOf(context).enabled) setState(() {});
      _scheduleMinute();
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  Widget _main(String label, VoidCallback? onPressed) => AscentSmallButton(
    label: label,
    style: widget.onNavy
        ? AscentSmallButtonStyle.inverse
        : AscentSmallButtonStyle.filled,
    onPressed: onPressed,
  );

  Widget _quiet(String label, VoidCallback? onPressed, {String? semantic}) =>
      AscentSmallButton(
        label: label,
        semanticLabel: semantic,
        style: widget.onNavy
            ? AscentSmallButtonStyle.inverseQuiet
            : AscentSmallButtonStyle.plain,
        onPressed: onPressed,
      );

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    AscentHaptics.lightImpact();
    try {
      await action();
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Something went wrong. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activities = ref.watch(todayActivitiesProvider).value ?? const [];
    final reminders = ref.watch(homeVisibleRemindersProvider);
    final hasLiveSession = ref.watch(
      timeTrackingProvider.select(
        (s) => s.activeSession != null && (s.isRunning || s.isPaused),
      ),
    );
    final focus = resolveNowFocus(
      activities: activities,
      reminders: reminders,
      hasLiveSession: hasLiveSession,
      now: DateTime.now(),
    );

    final now = DateTime.now();
    final day = ref.watch(dayPictureProvider).value;
    // A running session comes first. Medicine that is due does too, with
    // the question about the day right under it.
    final medicine = focus.activity?.sourceType == 'medicine' && !focus.isLater;
    final asked = day == null || focus.kind == NowFocusKind.session
        ? null
        : _dayCheck(context, day, now, under: medicine);
    final check = medicine ? null : asked;
    final body = _OnNavy(
      onNavy: widget.onNavy,
      child: AnimatedSwitcher(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 280,
        ),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey(
            check?.$1 ??
                '${focus.kind}-${focus.activity?.id}-${focus.reminder?.id}',
          ),
          child:
              check?.$2 ??
              switch (focus.kind) {
                NowFocusKind.session => _SessionNow(onNavy: widget.onNavy),
                NowFocusKind.overdueReminder => _reminderNow(context, focus),
                NowFocusKind.activity => _activityNow(context, focus, now),
                NowFocusKind.allDone => _NowShell(
                  eyebrow: 'All done',
                  tone: _Tone.success,
                  title: 'Everything for today is done',
                  meta: 'Add something else, or enjoy the time.',
                  primary: _quiet(
                    'Add something',
                    () => AddActivitySheet.show(context),
                  ),
                ),
                NowFocusKind.empty => _NowShell(
                  eyebrow: 'Now',
                  tone: _Tone.action,
                  title: 'Your day is wide open',
                  meta: 'Add one thing and it waits here for you.',
                  primary: _main('Plan your day', () => openPlanPad(context)),
                ),
              },
        ),
      ),
    );
    final under = _OnNavy(
      onNavy: widget.onNavy,
      child: AnimatedSize(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 320,
        ),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: medicine && asked != null
            ? asked.$2
            : const SizedBox(width: double.infinity),
      ),
    );
    final plan = _OnNavy(onNavy: widget.onNavy, child: const HomePlanStrip());
    // What is left from earlier days waits in one line; today keeps the card.
    final earlier = focus.earlier == 0 || focus.kind == NowFocusKind.session
        ? null
        : _OnNavy(
            onNavy: widget.onNavy,
            child: _EarlierLine(
              count: focus.earlier,
              onTap: () => context.push(
                activities.any(
                      (a) =>
                          a.isOverdue && a.status != TodayActivityStatus.done,
                    )
                    ? '/things'
                    : '/reminders',
              ),
            ),
          );
    if (widget.onNavy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [body, ?earlier, under, plan],
      );
    }
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        ?earlier,
        under,
        plan,
        const SizedBox(height: 10),
        const _DayRail(),
      ],
    );
    if (widget.bare) return column;
    return HomeRegion(
      soft: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: column,
    );
  }

  /// When the day isn't going to plan, Now stops pointing at what's overdue
  /// and asks about the person instead: a rest day, a run of missed things,
  /// or the morning after a sick day. With [under] it is the smaller block
  /// below medicine that is due, whose button stays the main one.
  (String, Widget)? _dayCheck(
    BuildContext context,
    DayPicture day,
    DateTime now, {
    required bool under,
  }) {
    final main = under ? _quiet : _main;
    final name = ref.watch(userProfileStreamProvider).value?.name ?? '';
    if (day.resting) {
      final kind = day.state!.what;
      final n = day.state!.movedTasks.length;
      return (
        'rest-${kind.name}',
        _NowShell(
          under: under,
          eyebrow: 'Rest day',
          tone: _Tone.success,
          title: restTitle(kind, name),
          meta: [kind.label, if (n > 0) '$n moved to tomorrow'].join(' · '),
          primary: main(
            kind.isSick || kind == DayKind.tired
                ? 'I feel better'
                : 'Start my day',
            _busy ? null : () => _run(() => replanDay(context, better: true)),
          ),
        ),
      );
    }
    if (day.askBetter(now)) {
      final kind = day.before!.what;
      return (
        'better',
        _NowShell(
          under: under,
          eyebrow: 'Checking in',
          tone: _Tone.action,
          title: 'Feeling better today?',
          meta: 'Take it slow. Anything can wait.',
          primary: main(
            'Much better',
            _busy
                ? null
                : () => _run(() => ref.read(dayStatesProvider).answer()),
          ),
          secondary: _quiet(
            'Still unwell',
            _busy ? null : () => _run(() => takeDayOff(context, kind)),
          ),
        ),
      );
    }
    final slip = day.slip(now);
    if (slip == null) return null;
    return (
      'slip',
      _NowShell(
        under: under,
        eyebrow: 'Checking in',
        tone: _Tone.soon,
        title: day.lastSign == null && now.hour < 14
            ? 'Slow start today?'
            : 'Is everything okay?',
        meta: '${slip.line} Plan reminders are paused.',
        metaLines: 4,
        primary: main(
          'Replan from now',
          _busy ? null : () => _run(() => replanDay(context)),
        ),
        secondary: _quiet(
          'Not today',
          _busy ? null : () => _run(() => askAboutDay(context)),
        ),
      ),
    );
  }

  Widget _reminderNow(BuildContext context, NowFocus focus) {
    final r = focus.reminder!;
    return _NowShell(
      eyebrow: 'Overdue · ${_time(r.scheduledAt)}',
      tone: _Tone.danger,
      title: r.title,
      meta: 'Reminder',
      next: focus.next,
      primary: _main('Review', () => context.push('/reminders')),
    );
  }

  /// Several doses due at once: one moment, one "Take all" (with Undo).
  Widget _doseSlotNow(BuildContext context, NowFocus focus, DateTime now) {
    final slot = focus.group;
    final at = focus.activity!.scheduledTime!;
    final late = now.difference(at).inMinutes >= 30;
    final names = <String>{for (final a in slot) a.title}.join(', ');
    return _NowShell(
      eyebrow: focus.isLater
          ? 'Up next · ${_time(at)}'
          : late
          ? 'Late · ${_time(at)}'
          : 'Now · ${_time(at)}',
      tone: focus.isLater || late ? _Tone.soon : _Tone.action,
      title: '${slot.length} medicines',
      meta: names,
      countdown: at.isAfter(now) ? _countdown(at, now) : null,
      next: focus.next,
      primary: focus.isLater
          ? _quiet('Open', () => context.push('/medicine'))
          : _main(
              'Take all',
              _busy ? null : () => _run(() => _takeAll(context, slot)),
            ),
      secondary: focus.isLater
          ? null
          : _quiet(
              'Open',
              () => context.push('/medicine'),
              semantic: 'Open your medicines',
            ),
    );
  }

  Future<void> _takeAll(
    BuildContext context,
    List<TodayActivityItem> slot,
  ) async {
    final ids = [
      for (final a in slot)
        if (a.doseLogId != null && a.status != TodayActivityStatus.done)
          a.doseLogId!,
    ];
    final service = ref.read(medicineServiceProvider);
    await service.setDoses(ids, true);
    if (!context.mounted) return;
    AscentSnackBar.show(
      context,
      message: '${ids.length} ${ids.length == 1 ? 'dose' : 'doses'} taken',
      actionLabel: 'Undo',
      onAction: () => service.setDoses(ids, false),
    );
  }

  Widget _activityNow(BuildContext context, NowFocus focus, DateTime now) {
    if (focus.group.length > 1) return _doseSlotNow(context, focus, now);
    final a = focus.activity!;
    final lecture = a.sourceType == 'lecture';
    final medicine = a.sourceType == 'medicine';
    final timed =
        !lecture && (a.kind != ActivityKind.todo || (a.targetMinutes ?? 0) > 0);
    final at = a.scheduledTime;

    // A dose past its time by half an hour is "Late", not "Now".
    final lateDose =
        medicine && at != null && now.difference(at).inMinutes >= 30;
    final head = a.isOverdue
        ? 'Overdue'
        : focus.isLater
        ? 'Up next'
        : lateDose
        ? 'Late'
        : 'Now';
    // Only what helps (the user's call, Dec 2026): how long, never a
    // kind label like "Task".
    final metaParts = <String>[
      if (a.targetMinutes != null && a.targetMinutes! > 0)
        _duration(a.targetMinutes!),
    ];

    final act = a.linkedTaskId == null
        ? null
        : thingActionFor(a.title, notes: a.notes);
    Widget? extra;
    final Widget primary;
    // Lectures come from the retired Learning screens; their old sessions
    // can still appear, so they open their actions instead of a dead route.
    if (act != null) {
      // "Call mom", "Watch Dune": doing it is the main action. Done stays
      // beside it.
      primary = _main(
        act.label,
        () => runThingAction(
          context,
          ref,
          taskId: a.linkedTaskId,
          title: a.title,
          action: act,
        ),
      );
      if (!focus.isLater) {
        extra = _quiet(
          'Done',
          _busy
              ? null
              : () => _run(() => completeActivityWithUndo(context, ref, a)),
        );
      }
    } else if (lecture || (focus.isLater && !timed)) {
      primary = _quiet('Details', () => showActivityActions(context, ref, a));
    } else if (timed) {
      primary = _main(
        a.status == TodayActivityStatus.paused ? 'Resume' : 'Start',
        _busy
            ? null
            : () => _run(
                () => ref
                    .read(timeTrackingProvider.notifier)
                    .switchToTask(
                      title: a.title,
                      taskId: a.linkedTaskId,
                      sourceType: a.sourceType,
                      autoStart: true,
                    ),
              ),
      );
    } else {
      primary = _main(
        medicine ? 'Taken' : 'Done',
        _busy
            ? null
            : () => _run(() => completeActivityWithUndo(context, ref, a)),
      );
    }

    // Inside its time block: a ring fills and the minutes left count down.
    final block = timed && !focus.isLater ? nowBlockProgress(a, now) : null;
    return _NowShell(
      eyebrow: at == null ? head : '$head · ${_time(at)}',
      tone: a.isOverdue
          ? _Tone.danger
          : focus.isLater || lateDose
          ? _Tone.soon
          : _Tone.action,
      title: a.title,
      meta: metaParts.isEmpty ? null : metaParts.join(' · '),
      countdown: block != null
          ? (_minutes(block.minutesLeft), 'left')
          : at != null && at.isAfter(now)
          ? _countdown(at, now)
          : null,
      progress: block?.progress,
      next: focus.next,
      primary: primary,
      extra: extra,
      secondary: _quiet(
        'More',
        () => showActivityActions(context, ref, a),
        semantic: 'More actions for ${a.title}',
      ),
    );
  }
}

/// Live running/paused session: ticks every second, scoped to this widget.
class _SessionNow extends ConsumerWidget {
  const _SessionNow({this.onNavy = false});
  final bool onNavy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(timeTrackingProvider);
    final tracker = ref.read(timeTrackingProvider.notifier);
    final title = s.activeSession?.label ?? 'Focus session';
    return _NowShell(
      eyebrow: s.isPaused ? 'Paused' : 'Focusing',
      tone: _Tone.action,
      title: title,
      meta: 'Notifications stay quiet until it ends',
      countdown: (s.formattedTime, s.isPaused ? 'paused' : 'so far'),
      primary: AscentSmallButton(
        label: s.isPaused ? 'Resume' : 'Pause',
        style: onNavy
            ? AscentSmallButtonStyle.inverse
            : AscentSmallButtonStyle.filled,
        onPressed: () {
          AscentHaptics.lightImpact();
          s.isPaused ? tracker.resumeSession() : tracker.pauseSession();
        },
      ),
      secondary: AscentSmallButton(
        label: 'Open',
        style: onNavy
            ? AscentSmallButtonStyle.inverseQuiet
            : AscentSmallButtonStyle.plain,
        onPressed: () => context.push('/focus'),
      ),
    );
  }
}

enum _Tone { action, soon, danger, success }

/// The hero's content: eyebrow, title, meta, an optional big countdown on
/// the right, then small actions and a quiet "Then …" line.
class _NowShell extends StatelessWidget {
  const _NowShell({
    required this.eyebrow,
    required this.tone,
    required this.title,
    required this.primary,
    this.secondary,
    this.extra,
    this.meta,
    this.metaLines = 1,
    this.countdown,
    this.progress,
    this.next,
    this.under = false,
  });

  /// The smaller block below the main one: a hairline, then no eyebrow and
  /// a quieter title.
  final bool under;
  final String eyebrow;

  /// How far through its time block the focus is (0–1), drawn as a ring
  /// around the countdown; null when it isn't in one.
  final double? progress;
  final _Tone tone;
  final String title;
  final String? meta;
  final int metaLines;
  final (String, String)? countdown;
  final TodayActivityItem? next;
  final Widget primary;
  final Widget? secondary;

  /// A third button, between the two; the "Then" line moves under them.
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final navy = _OnNavy.of(context);
    final accent = navy
        ? switch (tone) {
            _Tone.action => CalmBluePalette.summarySoft,
            _Tone.soon => CalmBluePalette.ringFocus,
            _Tone.danger => CalmBluePalette.summaryDown,
            _Tone.success => CalmBluePalette.summaryUp,
          }
        : switch (tone) {
            _Tone.action => t.action,
            _Tone.soon => t.warning,
            _Tone.danger => t.danger,
            _Tone.success => t.success,
          };
    final ink = navy ? CalmBluePalette.summaryInk : t.label;
    final quiet = navy ? CalmBluePalette.summaryMuted : t.labelTertiary;
    return Semantics(
      container: true,
      label: '$eyebrow: $title',
      child: Column(
        key: ValueKey(under ? 'home_day_check' : 'home_now_card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (under) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: quiet.withValues(alpha: .22)),
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!under) ...[
                      Text(
                        eyebrow.toUpperCase(),
                        style: AscentTextStyles.eyebrow.copyWith(color: accent),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (under
                                  ? AscentTextStyles.label
                                  : AscentTextStyles.nowTitle)
                              .copyWith(color: ink),
                    ),
                    if (meta != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        meta!,
                        maxLines: metaLines,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(color: quiet),
                      ),
                    ],
                  ],
                ),
              ),
              if (countdown case (final value, final unit)) ...[
                const SizedBox(width: 12),
                if (progress case final p?)
                  _BlockRing(
                    progress: p,
                    color: accent,
                    track: quiet.withValues(alpha: .25),
                    value: value,
                    unit: unit,
                    unitColor: quiet,
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        value,
                        key: const ValueKey('home_now_countdown'),
                        style: AscentTextStyles.bigNumber.copyWith(
                          color: accent,
                        ),
                      ),
                      Text(
                        unit.toUpperCase(),
                        style: AscentTextStyles.eyebrow.copyWith(color: quiet),
                      ),
                    ],
                  ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (next == null || extra != null) ...[
            Wrap(spacing: 6, children: [primary, ?extra, ?secondary]),
            if (next != null)
              Text(
                thenLabel(next!, DateTime.now(), _time),
                key: const ValueKey('home_now_then'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(color: quiet),
              ),
          ] else
            Row(
              children: [
                primary,
                if (secondary != null) ...[
                  const SizedBox(width: 6),
                  secondary!,
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    thenLabel(next!, DateTime.now(), _time),
                    key: const ValueKey('home_now_then'),
                    maxLines: 1,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(color: quiet),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Today from 6:00 to midnight: a line filled up to now, a dot for every
/// timed thing (green done, red overdue, amber the next one) and four hour
/// marks.
class _DayRail extends ConsumerWidget {
  const _DayRail();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rail = ref.watch(homeRailProvider);
    final t = context.tokens;
    final nextIndex = rail.marks.indexWhere(
      (m) => !m.done && !m.overdue && m.at >= rail.now,
    );
    return Semantics(
      label: 'Day timeline',
      excludeSemantics: true,
      child: SizedBox(
        height: 26,
        child: CustomPaint(
          painter: _RailPainter(
            rail: rail,
            nextIndex: nextIndex,
            track: t.lineFaint,
            fill: t.actionFill,
            done: t.success,
            overdue: t.danger,
            soon: t.warning,
            open: t.line,
            hole: t.canvas,
            labelStyle: AscentTextStyles.meta.copyWith(
              color: t.labelTertiary,
              fontSize: 11,
            ),
          ),
        ),
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.rail,
    required this.nextIndex,
    required this.track,
    required this.fill,
    required this.done,
    required this.overdue,
    required this.soon,
    required this.open,
    required this.hole,
    required this.labelStyle,
  });

  final DayRail rail;
  final int nextIndex;
  final Color track, fill, done, overdue, soon, open, hole;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    const y = 7.5, r = 4.0;
    final w = size.width;
    final line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, y), Offset(w, y), line..color = track);
    if (rail.now > 0) {
      canvas.drawLine(
        const Offset(0, y),
        Offset(w * rail.now, y),
        line..color = fill,
      );
    }
    // With many things the dots would pile up: keep one per slot, the most
    // telling one (overdue, then next, then open, then done).
    int rank(int i, RailMark m) => m.overdue
        ? 0
        : i == nextIndex
        ? 1
        : m.done
        ? 3
        : 2;
    final slots = <int, (int, RailMark)>{};
    const slotWidth = r * 2 + 3;
    for (final (i, m) in rail.marks.indexed) {
      final slot = ((w * m.at) / slotWidth).floor();
      final had = slots[slot];
      if (had == null || rank(i, m) < rank(had.$1, had.$2)) {
        slots[slot] = (i, m);
      }
    }
    for (final (i, m) in slots.values) {
      final c = Offset((w * m.at).clamp(r, w - r), y);
      final color = m.done
          ? done
          : m.overdue
          ? overdue
          : i == nextIndex
          ? soon
          : null;
      if (i == nextIndex) {
        canvas.drawCircle(
          c,
          r + 3,
          Paint()..color = soon.withValues(alpha: .22),
        );
      }
      if (color != null) {
        canvas.drawCircle(c, r, Paint()..color = color);
      } else {
        canvas.drawCircle(c, r, Paint()..color = hole);
        canvas.drawCircle(
          c,
          r - 1,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = open,
        );
      }
    }
    for (final (h, at) in const [
      (6, 0.0),
      (12, 1 / 3),
      (18, 2 / 3),
      (24, 1.0),
    ]) {
      final tp = TextPainter(
        text: TextSpan(text: '$h', style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (w * at - tp.width / 2).clamp(0.0, w - tp.width);
      tp.paint(canvas, Offset(x, 14));
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.rail != rail ||
      old.nextIndex != nextIndex ||
      old.fill != fill ||
      old.track != track;
}

/// The time when it's today, else the day ("Overdue · 6 Nov"), so an item
/// from weeks ago never reads like one from this afternoon.
String _time(DateTime t) {
  final n = DateTime.now();
  final today = t.year == n.year && t.month == n.month && t.day == n.day;
  return DateFormat(today ? 'h:mm a' : 'd MMM').format(t);
}

String _duration(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// "42m" or "1h 20m" to go, with its unit line.
(String, String) _countdown(DateTime at, DateTime now) =>
    (_minutes(at.difference(now).inMinutes.clamp(1, 1 << 20)), 'to go');

/// "42m" or "1h 20m".
String _minutes(int mins) {
  if (mins < 60) return '${mins}m';
  final h = mins ~/ 60, m = mins % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// The minutes left in a time block inside a ring that fills as the block
/// runs. The fill eases to each new minute (instantly under reduce-motion).
class _BlockRing extends StatelessWidget {
  const _BlockRing({
    required this.progress,
    required this.color,
    required this.track,
    required this.value,
    required this.unit,
    required this.unitColor,
  });

  final double progress;
  final Color color, track, unitColor;
  final String value, unit;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: '$value $unit, ${(progress * 100).round()} percent through',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          key: const ValueKey('home_now_block_ring'),
          tween: Tween(end: progress),
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (context, p, child) =>
              CustomPaint(painter: _RingPainter(p, color, track), child: child),
          child: SizedBox.square(
            dimension: 64,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        value,
                        key: const ValueKey('home_now_countdown'),
                        style: AscentTextStyles.value.copyWith(color: color),
                      ),
                      Text(
                        unit.toUpperCase(),
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: unitColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress, this.color, this.track);
  final double progress;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 3.5;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 6.2832, false, paint..color = track);
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -1.5708,
        6.2832 * progress,
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// The plan made with Buddy that is under way (or next today): how far
/// along it is and what's next. Tapping opens the plan's own page. Nothing
/// when there's no plan.
class HomePlanStrip extends ConsumerWidget {
  const HomePlanStrip({super.key, this.clock});

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(buddyNowPlanProvider);
    final now = clock ?? DateTime.now();
    final recap = plan != null && isRecap(plan, now);
    final t = context.tokens;
    final navy = _OnNavy.of(context);
    final ink = navy ? CalmBluePalette.summaryInk : t.label;
    final quiet = navy ? CalmBluePalette.summaryMuted : t.labelTertiary;
    final fill = navy ? CalmBluePalette.summarySoft : t.action;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: Duration(milliseconds: reduce ? 0 : 320),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: plan == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                button: true,
                label: planStripLabel(plan, now),
                excludeSemantics: true,
                child: AscentPressFeedback(
                  child: GestureDetector(
                    key: const ValueKey('home_plan_strip'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => context.push(planRoute(plan.id)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(AppIcons.eventNote, size: 16, color: fill),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${plan.title} · ${plan.done} of '
                                  '${plan.total}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.label.copyWith(
                                    color: ink,
                                  ),
                                ),
                              ),
                              Icon(
                                AppIcons.chevronRight,
                                size: 18,
                                color: quiet,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  planStripLine(plan, now),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: quiet,
                                  ),
                                ),
                              ),
                              if (!recap && plan.missed(now).isNotEmpty) ...[
                                const SizedBox(width: 8),
                                // Running late: the rest moves to start now,
                                // fixed times stay.
                                AscentSmallButton(
                                  key: const ValueKey('home_plan_flow'),
                                  label: 'Start from now',
                                  style: navy
                                      ? AscentSmallButtonStyle.inverse
                                      : AscentSmallButtonStyle.filled,
                                  onPressed: () async {
                                    AscentHaptics.lightImpact();
                                    final undo = await ref
                                        .read(buddyPlansProvider)
                                        .flowFrom(plan.id, DateTime.now());
                                    if (!context.mounted || undo == null) {
                                      return;
                                    }
                                    AscentSnackBar.undo(
                                      context,
                                      message: 'Moved to start from now',
                                      onUndo: () => undo(),
                                    );
                                  },
                                ),
                              ],
                              if (recap) ...[
                                const SizedBox(width: 8),
                                AscentSmallButton(
                                  key: const ValueKey('home_plan_tomorrow'),
                                  label: 'Plan tomorrow',
                                  style: navy
                                      ? AscentSmallButtonStyle.inverse
                                      : AscentSmallButtonStyle.filled,
                                  onPressed: () => HomeBuddySection.open(
                                    context,
                                    prompt: 'Plan tomorrow',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// "1 missed · Next: DSA at 8:00 pm", or "All done. Nice." when it's finished.
String planStripLine(LivePlan plan, DateTime now) {
  if (plan.finished) return 'All done. Nice.';
  if (isRecap(plan, now)) {
    final left = [
      for (final s in plan.steps)
        if (!s.done) s.title,
    ];
    return left.length == 1
        ? '${left.single} is still open.'
        : '${left.length} still open: ${left.join(', ')}.';
  }
  return planNowLine(plan, now);
}

String planStripLabel(LivePlan plan, DateTime now) =>
    '${plan.title}, ${plan.done} of ${plan.total} done. '
    '${planStripLine(plan, now)} Open the plan.';

/// Marks Now content that sits on the navy summary card.
/// "3 from earlier days · See them": everything left over from before today,
/// folded into one quiet line under the Now card.
class _EarlierLine extends StatelessWidget {
  const _EarlierLine({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final navy = _OnNavy.of(context);
    final quiet = navy ? CalmBluePalette.summaryMuted : t.labelTertiary;
    final ink = navy ? CalmBluePalette.summaryInk : t.label;
    return Semantics(
      button: true,
      label: '$count from earlier days. See them',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('home_now_earlier'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: quiet),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$count from earlier days',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(color: quiet),
                ),
              ),
              Text(
                'See them',
                style: AscentTextStyles.meta.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnNavy extends InheritedWidget {
  const _OnNavy({required this.onNavy, required super.child});
  final bool onNavy;
  static bool of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<_OnNavy>()?.onNavy ?? false;
  @override
  bool updateShouldNotify(_OnNavy old) => old.onNavy != onNavy;
}
