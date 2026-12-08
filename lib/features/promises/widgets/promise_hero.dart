import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/promises/promise_providers.dart';
import '../../../core/promises/promise_service.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../promise_copy.dart';
import '../promise_sheet.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../shared/widgets/ascent_icon.dart';
import 'promise_calendar.dart';
import '../promise_check_in.dart' show answerPromiseWithReason;

/// Answers today (or yesterday) for a promise, with haptics, Undo and a
/// small celebration at milestones.
Future<void> answerPromise(
  BuildContext context,
  WidgetRef ref,
  PromiseView view,
  String result, {
  DateTime? day,
}) async {
  final service = ref.read(promiseServiceProvider);
  final when = day ?? DateTime.now();
  if (result == 'kept') {
    AscentHaptics.lightImpact();
  } else {
    AscentHaptics.selectionClick();
  }
  try {
    await service.checkIn(view.id, result, day: when);
  } on ArgumentError catch (e) {
    if (context.mounted) {
      AscentSnackBar.error(context, message: '${e.message}');
    }
    return;
  }
  if (!context.mounted || result != 'kept') return;
  final after = await service.get(view.id);
  if (after == null || !context.mounted) return;
  final p = after.progress;
  if (after.promise.status == 'done') {
    AscentSnackBar.applaud(
      context,
      message: 'Promise kept',
      subtitle: promiseFinishLine(p),
    );
  } else if (p.streak > view.progress.streak &&
      promiseMilestones.contains(p.streak)) {
    AscentSnackBar.applaud(
      context,
      message: '${p.streak}-day streak',
      subtitle: 'You keep your word.',
    );
  }
}

/// One promise, laid out so the next step is obvious: what it is, how far
/// along (a progress bar and three numbers), today's question with a filled
/// Kept it button, the next milestone, and the last two weeks as a
/// calendar. Also the top of the detail.
class PromiseHero extends ConsumerWidget {
  const PromiseHero({
    super.key,
    required this.view,
    this.linkToDetail = true,
    this.calendarDays = 14,
  });
  final PromiseView view;
  final bool linkToDetail;

  /// Days of calendar to show; null hides it (the detail shows the run).
  final int? calendarDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final finished = view.promise.status == 'done';
    final milestone = finished ? null : promiseMilestoneLine(p);
    final header = Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.commit.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(9),
          ),
          child: AscentIcon(AscentGlyph.promise, size: 17, color: t.commit),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            finished
                ? 'PROMISE KEPT'
                : 'PROMISE · ${promiseDayLabel(p).toUpperCase()}',
            style: AscentTextStyles.eyebrow.copyWith(color: t.commit),
          ),
        ),
        if (linkToDetail)
          AscentIcon(AscentGlyph.chevron, size: 16, color: t.labelTertiary),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (linkToDetail)
          Semantics(
            button: true,
            label: 'Open promise ${view.title}',
            child: InkWell(
              key: ValueKey('promise_open_${view.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => showPromiseDetail(context, view.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: ExcludeSemantics(child: header),
              ),
            ),
          )
        else
          header,
        const SizedBox(height: 6),
        Text(
          view.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.greeting.copyWith(
            color: t.label,
            fontSize: 24,
          ),
        ),
        const SizedBox(height: 14),
        _ProgressLine(p: p),
        const SizedBox(height: 14),
        _Stats(p: p),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          child: _Actions(
            key: ValueKey('${view.promise.status}${p.today}${p.yesterdayOpen}'),
            view: view,
          ),
        ),
        if (promiseInsight(view) case final insight?) ...[
          const SizedBox(height: 12),
          Row(
            key: const ValueKey('promise_insight'),
            children: [
              Icon(AppIcons.insights, size: 18, color: t.action),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  insight,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
        if ((view.promise.why ?? '').trim().isNotEmpty && !p.answeredToday) ...[
          const SizedBox(height: 12),
          Text(
            'Why: ${view.promise.why!.trim()}',
            key: const ValueKey('promise_why_line'),
            style: AscentTextStyles.meta.copyWith(
              color: t.commit,
              fontSize: 14,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (milestone != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(AppIcons.flag, size: 18, color: t.commit),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  milestone,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (calendarDays != null) ...[
          const SizedBox(height: 18),
          Text(
            calendarDays! <= 7
                ? 'THIS WEEK'
                : calendarDays! <= 14
                ? 'LAST 2 WEEKS'
                : 'LAST $calendarDays DAYS',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
          ),
          const SizedBox(height: 8),
          PromiseCalendar(view: view, recentDays: calendarDays),
        ],
        if (linkToDetail) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: AscentButton.ghost(
              key: ValueKey('promise_see_all_${view.id}'),
              label: 'See every day and edit',
              icon: AppIcons.chevronRight,
              iconAtEnd: true,
              compact: true,
              onPressed: () => showPromiseDetail(context, view.id),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Day 7 of 21" and "14 days to go" over a progress bar.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.p});
  final PromiseProgress p;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final left = p.daysLeft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              promiseDayLabel(p),
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
            Text(
              left == null
                  ? 'No end date'
                  : left == 0
                  ? 'Last day'
                  : '$left ${left == 1 ? 'day' : 'days'} to go',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
        ),
        if (p.length != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: LinearProgressIndicator(
                value: (p.dayNumber / p.length!).clamp(0.0, 1.0),
                color: t.commit,
                backgroundColor: t.lineFaint,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Streak, kept and grace left as three readable numbers.
class _Stats extends StatelessWidget {
  const _Stats({required this.p});
  final PromiseProgress p;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget stat(IconData icon, Color c, String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: t.recessed.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: c),
                const SizedBox(width: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: AscentTextStyles.value.copyWith(color: t.label),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
    final tiles = [
      stat(
        AppIcons.localFireDepartment,
        t.warning,
        '${p.streak}',
        p.weekly ? 'week streak' : 'day streak',
      ),
      stat(AppIcons.checkCircle, t.success, '${p.kept}', 'kept'),
      p.weekly
          ? stat(
              AppIcons.calendarMonth,
              t.action,
              '${p.weekDone}/${p.weekTarget}',
              'this week',
            )
          : stat(AppIcons.shield, t.action, '${p.graceLeft}', 'grace left'),
    ];
    // Large text: one number per line, so labels never squeeze.
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        children: [
          for (final (i, w) in tiles.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(children: [w]),
          ],
        ],
      );
    }
    return Row(
      children: [
        stat(
          AppIcons.localFireDepartment,
          t.warning,
          '${p.streak}',
          p.weekly ? 'week streak' : 'day streak',
        ),
        const SizedBox(width: 8),
        stat(AppIcons.checkCircle, t.success, '${p.kept}', 'kept'),
        const SizedBox(width: 8),
        p.weekly
            ? stat(
                AppIcons.calendarMonth,
                t.action,
                '${p.weekDone}/${p.weekTarget}',
                'this week',
              )
            : stat(AppIcons.shield, t.action, '${p.graceLeft}', 'grace left'),
      ],
    );
  }
}

class _Actions extends ConsumerWidget {
  const _Actions({super.key, required this.view});
  final PromiseView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final service = ref.read(promiseServiceProvider);
    Widget block({
      required String question,
      required String hint,
      required Widget child,
      Color? tint,
    }) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (tint ?? t.commit).withValues(alpha: .07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: (tint ?? t.commit).withValues(alpha: .2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            question,
            style: AscentTextStyles.section.copyWith(
              color: t.label,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
    if (view.promise.status == 'done') {
      return block(
        question: 'You did it.',
        hint: promiseFinishLine(p),
        tint: t.success,
        child: AscentButton.primary(
          key: const ValueKey('promise_again'),
          label: 'Promise again',
          icon: AppIcons.replay,
          expanded: true,
          onPressed: () => service.renew(view.id),
        ),
      );
    }
    if (p.yesterdayOpen) {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      return block(
        question: 'Did you keep it yesterday?',
        hint: 'Yesterday is still open. Answer it so your streak counts.',
        child: _Pair(
          keptKey: const ValueKey('promise_yesterday_kept'),
          missedKey: const ValueKey('promise_yesterday_missed'),
          keptLabel: 'I kept it',
          missedLabel: 'I missed it',
          onKept: () =>
              answerPromise(context, ref, view, 'kept', day: yesterday),
          onMissed: () =>
              answerPromise(context, ref, view, 'missed', day: yesterday),
        ),
      );
    }
    final copy = promiseKindCopy(view.kind);
    if (!p.answeredToday && view.kind == PromiseKind.weekly) {
      return block(
        question: copy.question,
        hint: '${p.weekDone} of ${p.weekTarget} done this week.',
        child: AscentButton.primary(
          key: const ValueKey('promise_kept'),
          label: '+1 today',
          icon: AppIcons.add,
          expanded: true,
          onPressed: () => answerPromise(context, ref, view, 'kept'),
        ),
      );
    }
    if (!p.answeredToday) {
      return block(
        question: copy.question,
        hint: 'Answer once each evening. You can undo it.',
        child: _Pair(
          keptKey: const ValueKey('promise_kept'),
          missedKey: const ValueKey('promise_missed'),
          keptLabel: copy.kept,
          missedLabel: copy.missed,
          onKept: () => answerPromise(context, ref, view, 'kept'),
          onMissed: () => answerPromiseWithReason(context, ref, view, 'missed'),
        ),
      );
    }
    final kept = p.keptToday;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: (kept ? t.success : t.labelTertiary).withValues(alpha: .09),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(
            kept ? AppIcons.checkCircle : AppIcons.nightsStay,
            color: kept ? t.success : t.labelSecondary,
            size: 26,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              promiseAnsweredLine(p),
              style: AscentTextStyles.row.copyWith(
                color: t.label,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          AscentButton.ghost(
            key: const ValueKey('promise_undo'),
            label: 'Undo',
            compact: true,
            onPressed: () {
              AscentHaptics.selectionClick();
              service.clearCheckIn(view.id, DateTime.now());
            },
          ),
        ],
      ),
    );
  }
}

/// "Kept it" (filled, the main action) beside "Not today". Stacks when the
/// text is large so nothing truncates.
class _Pair extends StatelessWidget {
  const _Pair({
    required this.keptKey,
    required this.missedKey,
    required this.keptLabel,
    required this.missedLabel,
    required this.onKept,
    required this.onMissed,
  });
  final Key keptKey, missedKey;
  final String keptLabel, missedLabel;
  final VoidCallback onKept, onMissed;

  @override
  Widget build(BuildContext context) {
    final kept = AscentButton.primary(
      key: keptKey,
      label: keptLabel,
      icon: AppIcons.check,
      expanded: true,
      onPressed: onKept,
    );
    final missed = AscentButton.secondary(
      key: missedKey,
      label: missedLabel,
      expanded: true,
      onPressed: onMissed,
    );
    final big = MediaQuery.textScalerOf(context).scale(10) > 13;
    if (big) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          kept,
          const SizedBox(height: AppSpace.s8),
          missed,
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 3, child: kept),
        const SizedBox(width: AppSpace.s8),
        Expanded(flex: 2, child: missed),
      ],
    );
  }
}
