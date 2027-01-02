import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_checks.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_date_sheet.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_spotlight.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import 'buddy_plan_views.dart';
import 'plan_knobs.dart';
import 'plan_pad_screen.dart';
import 'your_plans_screen.dart';

String _clock(DateTime t) => DateFormat('h:mm a').format(t).toLowerCase();
String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// One plan, whole: how far along it is, every step (tick, change, add or
/// remove), its reminders, what moved to another day, and what to do with
/// it next. The same page while it runs and long after it's done.
class PlanPageScreen extends ConsumerStatefulWidget {
  const PlanPageScreen({super.key, required this.id, this.focus, this.clock});
  final String id;

  /// The step (to-do id) that was tapped to get here; lit on arrival.
  final int? focus;

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  ConsumerState<PlanPageScreen> createState() => _PlanPageScreenState();
}

class _PlanPageScreenState extends ConsumerState<PlanPageScreen> {
  late int? _lit = widget.focus;

  DateTime get _now => widget.clock ?? DateTime.now();
  BuddyPlans get _store => ref.read(buddyPlansProvider);

  /// Says what changed, with Undo; or that it couldn't.
  void _said(PlanUndo? undo, String message, {String? failed}) {
    if (!mounted) return;
    if (undo == null) {
      if (failed != null) AscentSnackBar.error(context, message: failed);
      return;
    }
    AscentSnackBar.undo(
      context,
      message: message,
      onUndo: () => unawaited(undo()),
    );
  }

  void _things(int taskId) => context.open('/things?focus=$taskId');

  /// A plan of many days takes today's hand-made changes for the days
  /// after.
  Future<void> _adopt(PlanPage p) async {
    if (p.live.recipe != null) await _store.adoptToday(p.id);
  }

  Future<void> _tick(PlanStep s) async {
    if (s.done) return _things(s.taskId!);
    final dao = ref.read(taskDaoProvider);
    final undo = await dao.completeWithUndo(s.taskId!);
    if (!mounted) return;
    if (undo == null) {
      // Timed steps finish through their timer.
      AscentSnackBar.show(
        context,
        message: 'This one finishes with its timer.',
        actionLabel: 'Start',
        onAction: () => _start(s),
      );
      return;
    }
    AscentHaptics.lightImpact();
    AscentSnackBar.undo(
      context,
      message: '“${s.title}” done',
      onUndo: () => dao.undoCompletion(undo),
    );
  }

  Future<void> _start(PlanStep s) async {
    AscentHaptics.lightImpact();
    await ref
        .read(timeTrackingProvider.notifier)
        .switchToTask(title: s.title, taskId: s.taskId);
    if (mounted) unawaited(context.push('/focus'));
  }

  DateTime _at(DateTime day, String? time) {
    final (h, m) = parseHm(time) ?? (0, 0);
    return DateTime(day.year, day.month, day.day, h, m);
  }

  Future<void> _edit(PlanPage p, PlanStep s) async {
    if (s.done) return _things(s.taskId!);
    final result = await showBuddyItemEditor(
      context,
      item: {
        'title': s.title,
        if (s.at != null) 'time': formatHm(s.at!.hour, s.at!.minute),
        'minutes': ?s.minutes,
        'remind': !p.live.quiet.contains(s.taskId),
        'fixed': p.live.isFixed(s.taskId!),
        'nice': p.live.isNice(s.taskId!),
      },
      onOpen: () => _things(s.taskId!),
    );
    if (result == null || !mounted) return;
    if (result.isEmpty) return _remove(p, s);
    final undo = await _store.editStep(
      p.id,
      s.taskId!,
      title: result['title'] as String,
      at: _at(s.at ?? p.day, result['time'] as String?),
      minutes: (result['minutes'] as num?)?.toInt(),
      remind: result['remind'] as bool? ?? true,
    );
    final fixed = result['fixed'] as bool?, nice = result['nice'] as bool?;
    if (fixed != null) await _store.setFixed(p.id, s.taskId!, fixed);
    if (nice != null) await _store.setNice(p.id, s.taskId!, nice);
    if (undo != null) await _adopt(p);
    _said(
      undo,
      'Changed “${result['title']}”',
      failed: 'Couldn’t change it. Finish its timer first.',
    );
  }

  /// Ticks one micro step (never the step itself: that stays a tap).
  Future<void> _tickMicro(PlanPage p, PlanStep s, int i) async {
    AscentHaptics.selectionClick();
    final next = [
      for (final (j, m) in s.micro.indexed)
        j == i ? m.copyWith(done: !m.done) : m,
    ];
    await _store.setMicroSteps(p.id, s.taskId!, next);
    if (!mounted || currentMicro(next) != null || s.micro[i].done) return;
    AscentSnackBar.show(
      context,
      message: 'All parts of “${s.title}” done',
      actionLabel: 'Mark it done',
      onAction: () => _tick(s),
    );
  }

  /// Suggests parts that fit the step's length; Undo takes them away.
  Future<void> _breakDown(PlanPage p, PlanStep s) async {
    AscentHaptics.lightImpact();
    final parts = breakDown(s.title, minutes: s.minutes);
    final undo = await _store.setMicroSteps(
      p.id,
      s.taskId!,
      parts,
      fit: s.minutes == null,
    );
    if (undo != null) await _adopt(p);
    _said(undo, 'Split into ${parts.length} parts');
  }

  /// One line per part ("Warm-up · 10 min"); empty removes them.
  Future<void> _editMicro(PlanPage p, PlanStep s) async {
    final text = await showAscentSheet<String>(
      context: context,
      builder: (_) => _PartsPanel(step: s),
    );
    if (text == null || !mounted) return;
    final old = {for (final m in s.micro) m.text: m.done};
    final parts = [
      for (final m in microSteps(
        text
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .map((l) => '☐ ${l.trim()}')
            .join('\n'),
      ))
        m.copyWith(done: old[m.text] ?? false),
    ];
    final total = microTotal(parts);
    final fit = total != null && total != s.minutes;
    final undo = await _store.setMicroSteps(p.id, s.taskId!, parts, fit: fit);
    if (undo != null) await _adopt(p);
    _said(
      undo,
      parts.isEmpty
          ? 'Parts removed'
          : fit
          ? 'Parts saved · ${s.title} is now ${planLengthLabel(total)}'
          : 'Parts saved',
    );
  }

  Future<void> _remove(PlanPage p, PlanStep s) async {
    final undo = await _store.removeStep(p.id, s.taskId!);
    if (undo != null) await _adopt(p);
    _said(undo, 'Removed “${s.title}”');
  }

  Future<void> _add(PlanPage p) async {
    AscentHaptics.selectionClick();
    // After the last step, or the next half hour when that has passed.
    final timed = p.live.steps.any((s) => s.at != null);
    var at = timed ? p.live.endsAt : p.day.add(const Duration(hours: 9));
    if (at.isBefore(_now) && _ymd(p.day) == _ymd(_now)) {
      at = DateTime(
        _now.year,
        _now.month,
        _now.day,
        _now.hour,
        _now.minute < 30 ? 30 : 60,
      );
    }
    final result = await showBuddyItemEditor(
      context,
      isNew: true,
      item: {
        'title': '',
        'time': formatHm(at.hour, at.minute),
        'minutes': 30,
        'remind': true,
      },
    );
    if (result == null || result.isEmpty || !mounted) return;
    final undo = await _store.addStep(
      p.id,
      title: result['title'] as String,
      at: _at(p.day, result['time'] as String?),
      minutes: (result['minutes'] as num?)?.toInt(),
      remind: result['remind'] as bool? ?? true,
    );
    if (undo != null) await _adopt(p);
    _said(undo, 'Added “${result['title']}”');
  }

  Future<DateTime?> _pickDay(String help, DateTime initial) {
    final today = DateTime(_now.year, _now.month, _now.day);
    return showAscentDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: help,
    );
  }

  Future<void> _move(PlanPage p) async {
    final day = await _pickDay('Move this plan to', p.day);
    if (day == null || !mounted) return;
    _said(
      await _store.moveTo(p.id, day),
      'Moved to ${planDayLabel(day, _now)}',
      failed: 'Nothing is left to move.',
    );
  }

  Future<void> _again(PlanPage p) async {
    final day = await _pickDay('Use this plan again on', _now);
    if (day == null || !mounted) return;
    final made = await _store.again(p.id, day);
    if (made == null || !mounted) return;
    final (id, undo) = made;
    _said(undo, 'Added for ${planDayLabel(day, _now)}');
    context.pushReplacement(planRoute(id));
  }

  Future<void> _carry(PlanPage p) async {
    final undo = await _store.moveRest(p.id, _now);
    _said(undo, 'Moved the rest to tomorrow');
  }

  Future<void> _rename(PlanPage p) async {
    final name = await showAscentSheet<String>(
      context: context,
      builder: (_) => _NamePanel(initial: p.title),
    );
    if (name == null || !mounted) return;
    _said(await _store.rename(p.id, name), 'Renamed to “${name.trim()}”');
  }

  Future<void> _setStatus(PlanPage p, String status) async {
    final undo = await _store.setStatus(p.id, status);
    final msg = switch (status) {
      'paused' => '“${p.title}” paused · alerts quiet',
      'stopped' => '“${p.title}” stopped',
      _ => '“${p.title}” resumed',
    };
    _said(undo, msg);
  }

  Future<void> _menu(PlanPage p) async {
    final open =
        p.live.steps.any((s) => !s.done) || p.moved.any((s) => !s.done);
    final isActive = p.live.isActive;
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: p.title,
      actions: [
        const AscentAction('rename', 'Rename', AppIcons.edit, quick: true),
        AscentAction(
          isActive ? 'pause' : 'resume',
          isActive ? 'Pause' : 'Resume',
          isActive ? AppIcons.pauseCircleOutline : AppIcons.playCircleOutline,
          quick: true,
        ),
        if (!p.live.isStopped)
          const AscentAction('stop', 'Stop plan', AppIcons.removeCircleOutline),
        if (open && isActive)
          const AscentAction(
            'move',
            'Move day',
            AppIcons.calendarMonth,
            quick: true,
          ),
        const AscentAction('again', 'Use again', AppIcons.repeat, quick: true),
        const AscentAction('share', 'Share', AppIcons.share, quick: true),
        const AscentAction(
          'forget',
          'Remove plan, keep its to-dos',
          AppIcons.removeCircleOutline,
        ),
        const AscentAction(
          'delete',
          'Delete plan and open to-dos',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'rename':
        await _rename(p);
      case 'pause':
        await _setStatus(p, 'paused');
      case 'resume':
        await _setStatus(p, 'active');
      case 'stop':
        await _setStatus(p, 'stopped');
      case 'move':
        await _move(p);
      case 'again':
        await _again(p);
      case 'share':
        await showShareMenu(
          context,
          planShareText(p, _now),
          title: 'Share this plan',
        );
      default:
        AscentHaptics.mediumImpact();
        final undo = await _store.delete(p.id, andSteps: pick == 'delete');
        _said(
          undo,
          pick == 'delete' ? 'Plan deleted' : 'Plan removed, to-dos kept',
        );
        if (mounted) context.canPop() ? context.pop() : context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(planPageProvider(widget.id));
    final p = page.value;
    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Your plan',
        backgroundColor: Colors.transparent,
        showFeatureHelp: false,
        actions: [
          if (p != null)
            AscentButton.ghost(
              key: const ValueKey('plan_edit'),
              compact: true,
              label: 'Edit',
              onPressed: () => context.push(planPadEditRoute(p.id)),
            ),
          if (p != null)
            AscentButton.icon(
              key: const ValueKey('plan_menu'),
              icon: AppIcons.moreHoriz,
              tooltip: 'Rename, move, use again, share, delete',
              onPressed: () => _menu(p),
            ),
        ],
        body: p != null
            ? _body(p)
            : page.isLoading
            ? const Padding(padding: EdgeInsets.all(16), child: ListSkeleton())
            : EmptyState(
                icon: AppIcons.eventNote,
                title: 'This plan is gone',
                subtitle: 'It was removed. Your other plans are safe.',
                actionLabel: 'See your plans',
                onAction: () => context.pushReplacement(yourPlansRoute),
              ),
      ),
    );
  }

  Widget _body(PlanPage p) {
    final t = context.tokens;
    final over = isRecap(p.live, _now);
    final open = [
      for (final s in p.live.steps)
        if (!s.done) s,
    ];
    // Not lazy: plans are short, and a tapped step must exist to be lit.
    return SingleChildScrollView(
      key: const ValueKey('plan_page'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Summary(page: p, now: _now),
          if (!p.live.isActive) ...[
            const SizedBox(height: 12),
            AscentCard.solid(
              key: ValueKey('plan_status_banner_${p.live.status}'),
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  Icon(
                    p.live.isPaused
                        ? AppIcons.pauseCircleOutline
                        : AppIcons.removeCircleOutline,
                    size: 20,
                    color: p.live.isPaused ? t.warning : t.labelSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      p.live.isPaused
                          ? 'Paused · alerts stay quiet until you resume'
                          : 'Stopped · kept safely in your history',
                      style: AscentTextStyles.meta.copyWith(color: t.label),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AscentButton.tonal(
                    key: const ValueKey('plan_resume_btn'),
                    compact: true,
                    label: 'Resume',
                    onPressed: () => _setStatus(p, 'active'),
                  ),
                ],
              ),
            ),
          ],
          if (over) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (open.isNotEmpty)
                  AscentButton.primary(
                    key: const ValueKey('plan_carry'),
                    compact: true,
                    label: 'Move the rest to tomorrow',
                    onPressed: () => _carry(p),
                  ),
                AscentButton.outlined(
                  key: const ValueKey('plan_again'),
                  compact: true,
                  icon: AppIcons.repeat,
                  label: 'Use again',
                  onPressed: () => _again(p),
                ),
              ],
            ),
          ],
          _heading('Steps'),
          GroupedList(
            indent: 58,
            rows: [
              for (final s in p.live.steps) _step(p, s),
              GroupedRow(
                key: const ValueKey('plan_add_step'),
                leading: SizedBox(
                  width: 30,
                  child: Icon(AppIcons.add, size: 20, color: t.action),
                ),
                title: 'Add a step',
                onTap: () => _add(p),
              ),
            ],
          ),
          if (!over || p.live.recipe != null) ...[
            const SizedBox(height: 12),
            PlanKnobs(
              plan: p.live,
              now: _now,
              onDone: (undo, message, nothing) =>
                  _said(undo, message, failed: nothing),
            ),
          ],
          if (!over) ...[_heading('Reminders'), _Nudges(page: p)],
          if (p.reminders.isNotEmpty) ...[
            if (over) _heading('Reminders') else const SizedBox(height: 12),
            GroupedList(
              rows: [
                for (final r in p.reminders)
                  GroupedRow(
                    key: ValueKey('plan_reminder_${r.id}'),
                    leading: GroupedRow.tile(
                      context,
                      AppIcons.notificationsNone,
                      color: t.warning,
                    ),
                    title: r.title,
                    subtitle: [
                      planDayLabel(r.scheduledAt, _now),
                      _clock(r.scheduledAt),
                      if (!r.isActive) 'done',
                    ].join(' · '),
                    trailing: _chevron(t),
                    onTap: () => context.push('/reminders?reminder=${r.id}'),
                  ),
              ],
            ),
          ],
          if (p.moved.isNotEmpty) ...[
            _heading('Moved to another day'),
            GroupedList(
              rows: [
                for (final s in p.moved)
                  GroupedRow(
                    key: ValueKey('plan_moved_${s.taskId}'),
                    leading: SizedBox.square(
                      dimension: 36,
                      child: Center(child: AscentTick(done: s.done)),
                    ),
                    title: s.title,
                    subtitle: s.at == null
                        ? 'Someday'
                        : planDayLabel(s.at!, _now),
                    trailing: _chevron(t),
                    onTap: () => _things(s.taskId!),
                  ),
              ],
            ),
          ],
          if (p.routines.isNotEmpty) ...[
            _heading('Repeats on its own'),
            GroupedList(
              rows: [
                for (final r in p.routines)
                  GroupedRow(
                    key: ValueKey('plan_routine_${r.id}'),
                    leading: GroupedRow.tile(
                      context,
                      AppIcons.repeat,
                      color: t.action,
                    ),
                    title: r.title,
                    subtitle: r.detail,
                    trailing: _chevron(t),
                    onTap: () => context.push('/plan-detail/${r.id}'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chevron(AscentTokens t) =>
      Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary);

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 28, 4, 8),
    child: Text(
      text,
      style: AscentTextStyles.section.copyWith(color: context.tokens.label),
    ),
  );

  Widget _step(PlanPage p, PlanStep s) {
    final t = context.tokens;
    final timed = (s.minutes ?? 0) > 0;
    final away = s.at != null && _ymd(s.at!) != _ymd(p.day);
    final quiet = p.live.lead == null || p.live.quiet.contains(s.taskId);
    final now =
        !s.done &&
        s.at != null &&
        !s.at!.isAfter(_now) &&
        p.live.upNext(_now) == s;
    final over = isRecap(p.live, _now);
    final detail = [
      if (away) planDayLabel(s.at!, _now),
      s.at == null ? 'Any time' : _clock(s.at!),
      if (timed) planLengthLabel(s.minutes!),
      if (s.taskId != null && p.live.isFixed(s.taskId!)) 'fixed time',
      if (s.taskId != null && p.live.isNice(s.taskId!)) 'nice to have',
    ].join(' · ');
    return AscentSpotlight(
      on: _lit == s.taskId,
      onDone: () => setState(() => _lit = null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('plan_step_${s.taskId}'),
            onTap: () => _edit(p, s),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: s.done
                          ? '${s.title}, done'
                          : 'Mark ${s.title} done',
                      excludeSemantics: true,
                      child: InkResponse(
                        key: ValueKey('plan_tick_${s.taskId}'),
                        radius: 22,
                        onTap: () => _tick(s),
                        child: SizedBox.square(
                          dimension: 44,
                          child: Center(child: AscentTick(done: s.done)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.row.copyWith(
                              color: s.done ? t.labelSecondary : t.label,
                              decoration: s.done
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: t.labelTertiary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (now)
                            Text(
                              'Now · $detail',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.action,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          else
                            Text(
                              detail,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!s.done && s.at != null && s.at!.isAfter(_now))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          quiet
                              ? AppIcons.notificationsOff
                              : AppIcons.notificationsNone,
                          size: 17,
                          color: quiet ? t.labelTertiary : t.action,
                          semanticLabel: quiet ? 'No reminder' : 'Reminder on',
                        ),
                      ),
                    if (timed && !s.done)
                      AscentButton.icon(
                        key: ValueKey('plan_start_${s.taskId}'),
                        icon: AppIcons.playCircleOutline,
                        tooltip: 'Start ${s.title}',
                        onPressed: () => _start(s),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (s.micro.isNotEmpty) _parts(p, s),
          if (s.micro.isEmpty && !s.done && !over)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(50, 0, 8, 6),
                child: AscentButton.ghost(
                  key: ValueKey('plan_split_${s.taskId}'),
                  compact: true,
                  icon: AppIcons.add,
                  label: 'Break it down',
                  onPressed: () => _breakDown(p, s),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The step's parts: a thin rail, each part tickable, the current one lit.
  Widget _parts(PlanPage p, PlanStep s) {
    final t = context.tokens;
    final current = s.done ? null : currentMicro(s.micro);
    final done = s.micro.where((m) => m.done).length;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(30, 0, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, m) in s.micro.indexed)
            Semantics(
              button: true,
              label: m.done ? '${m.text}, done' : 'Mark ${m.text} done',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey('plan_part_${s.taskId}_$i'),
                borderRadius: BorderRadius.circular(12),
                onTap: s.done ? null : () => _tickMicro(p, s, i),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Center(
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: m.done
                                  ? t.success.withValues(alpha: 0.16)
                                  : null,
                              border: Border.all(
                                color: m.done
                                    ? t.success
                                    : i == current
                                    ? t.action
                                    : t.labelTertiary,
                              ),
                            ),
                            child: m.done
                                ? Icon(
                                    AppIcons.check,
                                    size: 12,
                                    color: t.success,
                                  )
                                : null,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          m.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: m.done
                                ? t.labelTertiary
                                : i == current
                                ? t.label
                                : t.labelSecondary,
                            fontWeight: i == current ? FontWeight.w600 : null,
                            decoration: m.done
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: t.labelTertiary,
                          ),
                        ),
                      ),
                      if (m.minutes != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: Text(
                            planLengthLabel(m.minutes!),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Row(
            children: [
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  '$done of ${s.micro.length} parts',
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ),
              AscentButton.ghost(
                key: ValueKey('plan_parts_edit_${s.taskId}'),
                compact: true,
                label: 'Edit parts',
                onPressed: () => _editMicro(p, s),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The plan at a glance: name, when, a line of blocks, and how far along.
class _Summary extends StatelessWidget {
  const _Summary({required this.page, required this.now});
  final PlanPage page;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = dark
        ? CalmBluePalette.darkSummaryTop
        : CalmBluePalette.summaryTop;
    final bot = dark
        ? CalmBluePalette.darkSummaryBottom
        : CalmBluePalette.summaryBottom;
    const ink = CalmBluePalette.summaryInk;
    const muted = CalmBluePalette.summaryMuted;
    final live = page.live;
    final timed = [
      for (final s in live.steps)
        if (s.at != null && _ymd(s.at!) == _ymd(page.day)) s,
    ];
    final rows = timedRows({
      'items': [
        for (final s in timed)
          {
            'kind': 'todo',
            'title': s.title,
            'date': _ymd(s.at!),
            'time': formatHm(s.at!.hour, s.at!.minute),
            'minutes': s.minutes ?? 30,
          },
      ],
    });
    final end = rows.isEmpty
        ? null
        : rows.map((r) => r.$3).reduce((a, b) => a.isAfter(b) ? a : b);
    final left = live.total - live.done;
    final ratio = live.total <= 0
        ? 0.0
        : (live.done / live.total).clamp(0.0, 1.0);
    final line = live.total == 0
        ? 'No steps left here'
        : live.finished
        ? 'All done. Nice.'
        : isRecap(live, now)
        ? '$left still open'
        : planNowLine(live, now);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bot],
        ),
        border: Border.all(color: ink.withValues(alpha: 0.14)),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: top.withValues(alpha: 0.2),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            page.title,
            key: const ValueKey('plan_title'),
            style: AscentTextStyles.nowTitle.copyWith(color: ink),
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (live.recipe case final r?)
                'Day ${r.dayNumber(now).clamp(1, r.totalDays)} of ${r.totalDays}'
              else
                planDayLabel(page.day, now),
              if (end != null) '${_clock(rows.first.$2)} – ${_clock(end)}',
            ].join(' · '),
            style: AscentTextStyles.meta.copyWith(color: muted),
          ),

          if (live.total > 0) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 5,
                backgroundColor: ink.withValues(alpha: 0.18),
                color: live.finished ? CalmBluePalette.glassStatusReady : ink,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${live.done} of ${live.total} done',
                  key: const ValueKey('plan_progress'),
                  style: AscentTextStyles.label.copyWith(
                    color: live.finished
                        ? CalmBluePalette.glassStatusReady
                        : ink,
                  ),
                ),
                Text(line, style: AscentTextStyles.meta.copyWith(color: muted)),
              ],
            ),
          ] else ...[
            const SizedBox(height: 12),
            Text(line, style: AscentTextStyles.meta.copyWith(color: muted)),
          ],
        ],
      ),
    );
  }
}

/// When the plan nudges you before each step.
class _Nudges extends ConsumerWidget {
  const _Nudges({required this.page});
  final PlanPage page;

  static const _choices = [null, 0, 5, 10, 30];

  static String _label(int? m) => switch (m) {
    null => 'Off',
    0 => 'At the start',
    _ => '$m min before',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final lead = page.live.lead?.inMinutes;
    return AscentCard.solid(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lead == null
                ? 'No nudges for this plan. Your own reminders still ring.'
                : 'A nudge for each step, with Start, +15 min and Skip. '
                      'Tap a step to quiet just that one.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _choices)
                Semantics(
                  selected: m == lead,
                  child:
                      (m == lead ? AscentButton.tonal : AscentButton.outlined)(
                        key: ValueKey('plan_lead_${m ?? 'off'}'),
                        compact: true,
                        label: _label(m),
                        onPressed: () {
                          AscentHaptics.selectionClick();
                          ref.read(buddyPlansProvider).setLead(page.id, m);
                        },
                      ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NamePanel extends StatefulWidget {
  const _NamePanel({required this.initial});
  final String initial;

  @override
  State<_NamePanel> createState() => _NamePanelState();
}

class _NamePanelState extends State<_NamePanel> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isNotEmpty) Navigator.of(context).pop(_name.text);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: const ValueKey('plan_name'),
          controller: _name,
          labelText: 'Name',
          hintText: 'e.g. Sunday reset',
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 16),
        AscentButton.primary(
          key: const ValueKey('plan_name_save'),
          label: 'Save name',
          onPressed: _save,
        ),
      ],
    ),
  );
}

/// A plan as a short message.
String planShareText(PlanPage p, DateTime now) {
  final b = StringBuffer('${p.title} · ${planDayLabel(p.day, now)}\n\n');
  for (final s in p.live.steps) {
    b.writeln(
      [
        '${s.done ? '✓' : '○'} ${s.at == null ? '' : '${_clock(s.at!)} '}'
            '${s.title}',
        if ((s.minutes ?? 0) > 0) planLengthLabel(s.minutes!),
      ].join(' · '),
    );
  }
  for (final Reminder r in p.reminders) {
    b.writeln('🔔 ${_clock(r.scheduledAt)} ${r.title}');
  }
  b.write('\n— shared from Ascent');
  return b.toString();
}

/// Edits a step's parts as plain lines: "Warm-up · 10 min".
class _PartsPanel extends StatefulWidget {
  const _PartsPanel({required this.step});
  final PlanStep step;

  @override
  State<_PartsPanel> createState() => _PartsPanelState();
}

class _PartsPanelState extends State<_PartsPanel> {
  late final _text = TextEditingController(
    text: [
      for (final m in widget.step.micro)
        m.minutes == null ? m.text : '${m.text} · ${m.minutes} min',
    ].join('\n'),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AscentButton.ghost(
                label: 'Cancel',
                compact: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Text(
                  'Parts of ${widget.step.title}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              AscentButton.tonal(
                key: const ValueKey('plan_parts_save'),
                label: 'Save',
                compact: true,
                onPressed: () => Navigator.of(context).pop(_text.text),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppTextField(
            key: const ValueKey('plan_parts_text'),
            controller: _text,
            autofocus: true,
            minLines: 5,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            hintText: 'e.g. Warm-up · 10 min',
          ),
          const SizedBox(height: 8),
          Text(
            'One part per line. Add “· 10 min” to time it; the step grows to fit.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
        ],
      ),
    );
  }
}
