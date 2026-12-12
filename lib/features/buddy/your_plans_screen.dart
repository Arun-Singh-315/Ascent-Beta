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
import 'plan_pad_screen.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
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

  /// A new plan is written on the plan pad.
  void _plan() => context.push(planPadRoute);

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

    final Widget? draftRow = ref.watch(planDraftProvider) == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: GroupedList(
              rows: [
                GroupedRow(
                  key: const ValueKey('plans_draft'),
                  leading: GroupedRow.tile(
                    context,
                    AppIcons.editNote,
                    color: t.action,
                  ),
                  title: 'Continue your draft',
                  subtitle: 'A plan you started writing',
                  trailing: Icon(
                    AppIcons.chevronRight,
                    size: 18,
                    color: t.labelTertiary,
                  ),
                  onTap: _plan,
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
            : plans.isEmpty && draftRow != null
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [draftRow],
              )
            : plans.isEmpty
            ? EmptyState(
                icon: AppIcons.eventNote,
                title: 'Your plans will live here',
                subtitle:
                    'Plan a morning, an evening or a whole day. See it, '
                    'change it and look back on it any time.',
                actionLabel: 'Write a plan',
                onAction: _plan,
              )
            : ListView(
                key: const ValueKey('your_plans'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  ?draftRow,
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
                    GroupedList(
                      rows: [
                        for (final p in running.reversed)
                          _PlanTile(plan: p, now: now),
                      ],
                    ),
                    const SizedBox(height: 24),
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
    final recipe = plan.recipe;
    final running = planShelf(plan, now) == PlanShelf.now;
    return GroupedRow(
      key: ValueKey('plan_tile_${plan.id}'),
      title: plan.title,
      subtitle: [
        if (recipe != null)
          'Day ${recipe.dayNumber(now).clamp(1, recipe.totalDays)} of ${recipe.totalDays}'
        else
          planDayLabel(at, now),
        if (recipe == null && timed)
          planTimeLabel(formatHm(at.hour, at.minute)),
        if (n > 0) '${plan.done} of $n${recipe != null ? ' today' : ' done'}',
        if (running && n > 0 && !plan.finished) planNowLine(plan, now),
      ].join(' · '),
      leading: plan.finished
          ? const SizedBox.square(
              dimension: 30,
              child: Center(child: AscentTick(done: true, size: 26)),
            )
          : GroupedRow.tile(context, AppIcons.eventNote, color: t.action),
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
