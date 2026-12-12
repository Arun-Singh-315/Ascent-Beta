import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/buddy/plan_progress.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_progress_ring.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';

/// Where every plan made with Buddy lives.
const yourPlansRoute = '/your-plans';

/// One plan's page, with [step] (a to-do id) lit when given.
String planRoute(String id, {int? step}) => Uri(
  path: '$yourPlansRoute/plan',
  queryParameters: {'id': id, if (step != null) 'focus': '$step'},
).toString();

/// "Today", "Tomorrow", "Yesterday" or "Wed 9 Dec".
String planDayLabel(DateTime day, DateTime now) {
  final gap = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (gap) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => DateFormat(
      day.year == now.year ? 'EEE d MMM' : 'EEE d MMM y',
    ).format(day),
  };
}

/// Your plans: the one for now, the ones coming up, and every past one,
/// each a tap away from its whole page.
class YourPlansScreen extends ConsumerStatefulWidget {
  const YourPlansScreen({super.key, this.clock});

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  ConsumerState<YourPlansScreen> createState() => _YourPlansScreenState();
}

class _YourPlansScreenState extends ConsumerState<YourPlansScreen> {
  static const _page = 40;
  int _limit = _page;

  /// Kept while a longer list loads, so the page never blinks.
  List<LivePlan>? _last;

  void _plan([String? prompt]) => context.push(
    Uri(
      path: '/buddy',
      queryParameters: prompt == null ? null : {'prompt': prompt},
    ).toString(),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = widget.clock ?? DateTime.now();
    final plans = _last = ref.watch(planListProvider(_limit)).value ?? _last;
    final shelves = <PlanShelf, List<LivePlan>>{};
    for (final p in plans ?? const <LivePlan>[]) {
      shelves.putIfAbsent(planShelf(p, now), () => []).add(p);
    }
    // Soonest first for what's ahead; the past stays newest first.
    final ahead = [...?shelves[PlanShelf.upcoming]].reversed.toList();

    Widget shelf(String title, List<LivePlan> plans) => Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              title,
              style: AscentTextStyles.section.copyWith(color: t.label),
            ),
          ),
          GroupedList(
            rows: [for (final p in plans) _PlanTile(plan: p, now: now)],
          ),
        ],
      ),
    );

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Plans',
        backgroundColor: Colors.transparent,
        showFeatureHelp: false,
        actions: [
          AscentButton.icon(
            key: const ValueKey('plans_new'),
            icon: AppIcons.add,
            tooltip: 'Make a plan',
            onPressed: _plan,
          ),
        ],
        body: plans == null
            ? const Padding(padding: EdgeInsets.all(16), child: ListSkeleton())
            : plans.isEmpty
            ? EmptyState(
                icon: AppIcons.eventNote,
                title: 'Your plans will live here',
                subtitle:
                    'Plan a morning, an evening or a whole day. See it, '
                    'change it and look back on it any time.',
                actionLabel: 'Make a plan',
                onAction: _plan,
                starters: [
                  for (final s in const ['Plan my day', 'Plan tomorrow'])
                    EmptyStarter(label: s, onTap: () => _plan(s)),
                ],
              )
            : ListView(
                key: const ValueKey('your_plans'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (shelves[PlanShelf.now] case final running?) ...[
                    for (final c in planClashes(running, now).take(2))
                      _Clash(clash: c, now: now),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Text(
                        running.length == 1
                            ? 'Running'
                            : 'Running · ${running.length}',
                        style: AscentTextStyles.section.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    for (final p in running.reversed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _PlanCard(plan: p, now: now),
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (ahead.isNotEmpty) shelf('Coming up', ahead),
                  if (shelves[PlanShelf.past] case final past?)
                    shelf('Past', past),
                  if (plans.length >= _limit)
                    Center(
                      child: AscentButton.ghost(
                        key: const ValueKey('plans_earlier'),
                        compact: true,
                        label: 'Show earlier plans',
                        onPressed: () => setState(() => _limit += _page),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.plan, required this.now});
  final LivePlan plan;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final at = plan.row.startsAt;
    final timed = at.hour != 0 || at.minute != 0;
    final n = plan.total;
    return GroupedRow(
      key: ValueKey('plan_tile_${plan.id}'),
      title: plan.title,
      subtitle: [
        planDayLabel(at, now),
        if (timed) planTimeLabel(formatHm(at.hour, at.minute)),
        if (n > 0) '${plan.done} of $n done',
      ].join(' · '),
      leading: SizedBox.square(
        dimension: 36,
        child: Center(
          child: plan.finished
              ? const AscentTick(done: true, size: 28)
              : SizedBox.square(
                  dimension: 26,
                  child: AscentProgressRing(
                    value: n == 0 ? 0 : plan.done / n,
                    strokeWidth: 3,
                    color: t.action,
                    trackColor: t.separator,
                  ),
                ),
        ),
      ),
      trailing: Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
      onTap: () {
        AscentHaptics.selectionClick();
        context.push(planRoute(plan.id));
      },
    );
  }
}

/// Two plans want the same time: says so once, with a one-tap fix.
class _Clash extends ConsumerWidget {
  const _Clash({required this.clash, required this.now});
  final PlanClash clash;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = clash;
    final aEnd = c.a.at!.add(
      Duration(minutes: (c.a.minutes ?? 0) > 0 ? c.a.minutes! : 30),
    );
    final by = aEnd.difference(c.b.at!).inMinutes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AscentCard.solid(
        key: ValueKey('plans_clash_${c.second.id}'),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Icon(AppIcons.warningAmber, size: 20, color: t.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${c.b.title} (${c.second.title}) runs into '
                '${c.a.title} (${c.first.title}) at '
                '${planTimeLabel(formatHm(c.b.at!.hour, c.b.at!.minute))}',
                style: AscentTextStyles.meta.copyWith(color: t.label),
              ),
            ),
            const SizedBox(width: 8),
            AscentButton.tonal(
              key: ValueKey('plans_clash_fix_${c.second.id}'),
              compact: true,
              label: 'Move after',
              tooltip: 'Move ${c.second.title} after ${c.a.title}',
              onPressed: () async {
                AscentHaptics.selectionClick();
                final undo = await ref
                    .read(buddyPlansProvider)
                    .shift(c.second.id, by);
                if (!context.mounted || undo == null) return;
                AscentSnackBar.undo(
                  context,
                  message: '${c.second.title} moved $by min later',
                  onUndo: () => undo(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// A running plan, live: today's ring, which day of how many, what's next,
/// and its last days as a strip. Tap opens the plan.
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.now});
  final LivePlan plan;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final g = planProgress(plan, now);
    final recipe = plan.recipe;
    final today = g.todayTotal;
    final off = recipe != null && !recipe.runsOn(now);
    final next = recipe?.nextDay(now);
    final first = [
      if (g.dayNumber != null) 'Day ${g.dayNumber} of ${g.totalDays}',
      if (today > 0)
        '${g.todayDone} of $today today'
      else if (off && next != null)
        'Next on ${planDayLabel(next, now)}',
    ].join(' · ');
    final line = today == 0
        ? (off ? 'A day off' : 'Nothing left today')
        : plan.finished
        ? 'All done today. Nice.'
        : planNowLine(plan, now);
    final strip = [
      for (final d in g.strip)
        if (!d.$1.isAfter(now)) d,
    ];
    final shown = strip.length > 7 ? strip.sublist(strip.length - 7) : strip;
    return Semantics(
      button: true,
      label: '${plan.title}. $first. $line',
      excludeSemantics: true,
      child: AscentCard.solid(
        key: ValueKey('plan_card_${plan.id}'),
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        onTap: () {
          AscentHaptics.selectionClick();
          context.push(planRoute(plan.id));
        },
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: plan.finished && today > 0
                  ? const Center(child: AscentTick(done: true, size: 36))
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.square(
                          dimension: 44,
                          child: AscentProgressRing(
                            value: today == 0 ? 0 : g.todayDone / today,
                            strokeWidth: 4,
                            color: t.action,
                            trackColor: t.separator,
                          ),
                        ),
                        Text(
                          today == 0 ? '–' : '${g.todayDone}/$today',
                          style: AscentTextStyles.tabular(AscentTextStyles.meta)
                              .copyWith(
                                color: t.label,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                  if (first.isNotEmpty)
                    Text(
                      first,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(color: t.label),
                  ),
                  if (shown.length > 1) ...[
                    const SizedBox(height: 8),
                    PlanDayStrip(days: shown),
                  ],
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
          ],
        ),
      ),
    );
  }
}

/// A plan's days as small marks: done, partly, missed, off, today, ahead.
class PlanDayStrip extends StatelessWidget {
  const PlanDayStrip({super.key, required this.days, this.size = 14});
  final List<(DateTime, DayMark)> days;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (day, mark) in days)
          Tooltip(
            message:
                '${DateFormat('EEE d MMM').format(day)}: ${switch (mark) {
                  DayMark.done => 'all done',
                  DayMark.partly => 'partly done',
                  DayMark.missed => 'missed',
                  DayMark.off => 'day off',
                  DayMark.today => 'today',
                  DayMark.ahead => 'coming up',
                }}',
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: switch (mark) {
                  DayMark.done => t.success,
                  DayMark.partly => t.warning.withValues(alpha: .7),
                  DayMark.missed => t.danger.withValues(alpha: .35),
                  DayMark.off || DayMark.ahead => null,
                  DayMark.today => t.action.withValues(alpha: .18),
                },
                border: switch (mark) {
                  DayMark.off => Border.all(color: t.labelTertiary),
                  DayMark.today => Border.all(color: t.action),
                  DayMark.ahead => Border.all(color: t.separator),
                  _ => null,
                },
              ),
            ),
          ),
      ],
    );
  }
}
