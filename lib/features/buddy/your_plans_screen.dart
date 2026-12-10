import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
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
        title: 'Your plans',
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
                  if (shelves[PlanShelf.now] case final now?)
                    shelf('Now', now.reversed.toList()),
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
