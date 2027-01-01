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
import '../../core/services/haptics.dart';
import '../../core/services/plan_collection_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../plans/planning_providers.dart';
import '../plans/widgets/plan_collection_detail.dart';
import 'plan_pad_screen.dart';

/// Where every plan made in Ascent lives (both day/multi-day Buddy plans and
/// repeating tracks / templates).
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

/// Unified Plans Hub: shows every active, upcoming, paused, and past/archived
/// plan — both Buddy plans and repeating tracks — with 1-tap Pause / Resume,
/// Stop / Archive, Edit, Search, and Delete (Undo).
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
  final _search = TextEditingController();
  String _query = '';

  /// Kept while a longer list loads, so the page never blinks.
  List<LivePlan>? _last;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// A new plan is written on the plan pad.
  void _plan() => context.push(planPadRoute);

  bool _matches(String title, String extra) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) || extra.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = widget.clock ?? DateTime.now();
    final rawPlans = _last = ref.watch(planListProvider(_limit)).value ?? _last;
    final collectionsAsync = ref.watch(planCollectionsProvider);
    final rawCollections =
        collectionsAsync.value ?? const <PlanCollectionView>[];

    final buddyPlans = [
      for (final p in rawPlans ?? const <LivePlan>[])
        if (_matches(p.title, p.status)) p,
    ];
    final collections = [
      for (final c in rawCollections)
        if (_matches(c.title, '${c.description} ${c.status} repeating')) c,
    ];

    final shelves = <PlanShelf, List<LivePlan>>{};
    for (final p in buddyPlans) {
      shelves.putIfAbsent(planShelf(p, now), () => []).add(p);
    }
    // Soonest first for what's ahead; the past stays newest first.
    final ahead = [...?shelves[PlanShelf.upcoming]].reversed.toList();

    final activeCols = [
      for (final c in collections)
        if (c.status == 'active') c,
    ];
    final pausedCols = [
      for (final c in collections)
        if (c.status == 'paused') c,
    ];
    final archivedCols = [
      for (final c in collections)
        if (c.status == 'archived') c,
    ];

    final runningRows = <Widget>[
      for (final p in (shelves[PlanShelf.now] ?? const <LivePlan>[]).reversed)
        _PlanTile(plan: p, now: now),
      for (final c in activeCols) _CollectionTile(plan: c),
    ];
    final upcomingRows = <Widget>[
      for (final p in ahead) _PlanTile(plan: p, now: now),
    ];
    final pausedRows = <Widget>[
      for (final p in shelves[PlanShelf.paused] ?? const <LivePlan>[])
        _PlanTile(plan: p, now: now),
      for (final c in pausedCols) _CollectionTile(plan: c),
    ];
    final pastRows = <Widget>[
      for (final p in shelves[PlanShelf.past] ?? const <LivePlan>[])
        _PlanTile(plan: p, now: now),
      for (final c in archivedCols) _CollectionTile(plan: c),
    ];

    final totalUnfiltered = (rawPlans?.length ?? 0) + rawCollections.length;
    final hasAnyFiltered =
        runningRows.isNotEmpty ||
        upcomingRows.isNotEmpty ||
        pausedRows.isNotEmpty ||
        pastRows.isNotEmpty;

    Widget shelf(String title, List<Widget> rows) => Padding(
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
          GroupedList(rows: rows),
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

    final loading = rawPlans == null && collectionsAsync.isLoading;

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Plans',
        backgroundColor: Colors.transparent,
        showFeatureHelp: false,
        actions: [
          AscentButton.icon(
            key: const ValueKey('plans_templates'),
            icon: AppIcons.eventRepeat,
            tooltip: 'Templates & repeating tracks',
            onPressed: () => context.push('/plans'),
          ),
          AscentButton.icon(
            key: const ValueKey('plans_new'),
            icon: AppIcons.add,
            tooltip: 'Make a plan',
            onPressed: _plan,
          ),
        ],
        body: loading
            ? const Padding(padding: EdgeInsets.all(16), child: ListSkeleton())
            : totalUnfiltered == 0 && draftRow != null
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [draftRow],
              )
            : totalUnfiltered == 0
            ? EmptyState(
                icon: AppIcons.eventNote,
                title: 'Your plans will live here',
                subtitle:
                    'Plan a morning, an evening, a multi-day goal, or a repeating track. '
                    'Pause, adjust and look back on it any time.',
                actionLabel: 'Write a plan',
                onAction: _plan,
              )
            : ListView(
                key: const ValueKey('your_plans'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  ?draftRow,
                  if (totalUnfiltered >= 4) ...[
                    AppTextField(
                      key: const ValueKey('plans_search'),
                      controller: _search,
                      hintText: 'Search plans…',
                      prefixIcon: Icon(
                        AppIcons.search,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: Icon(
                                AppIcons.close,
                                size: 18,
                                color: t.labelSecondary,
                              ),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!hasAnyFiltered && _query.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text(
                          'No plans match “${_query.trim()}”.',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ),
                    ),
                  if (runningRows.isNotEmpty) ...[
                    for (final c in planClashes(
                      shelves[PlanShelf.now] ?? const <LivePlan>[],
                      now,
                    ).take(2))
                      _Clash(clash: c, now: now),
                    shelf(
                      runningRows.length == 1
                          ? 'Running'
                          : 'Running · ${runningRows.length}',
                      runningRows,
                    ),
                  ],
                  if (upcomingRows.isNotEmpty) shelf('Coming up', upcomingRows),
                  if (pausedRows.isNotEmpty)
                    shelf(
                      pausedRows.length == 1
                          ? 'Paused'
                          : 'Paused · ${pausedRows.length}',
                      pausedRows,
                    ),
                  if (pastRows.isNotEmpty)
                    shelf(
                      pastRows.length == 1
                          ? 'Past & Archived'
                          : 'Past & Archived · ${pastRows.length}',
                      pastRows,
                    ),
                  if ((rawPlans?.length ?? 0) >= _limit)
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

class _PlanTile extends ConsumerWidget {
  const _PlanTile({required this.plan, required this.now});
  final LivePlan plan;
  final DateTime now;

  Future<void> _openMenu(BuildContext context, WidgetRef ref) async {
    final store = ref.read(buddyPlansProvider);
    final isActive = plan.isActive;
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: plan.title,
      actions: [
        const AscentAction(
          'open',
          'Open plan',
          AppIcons.openInNew,
          quick: true,
        ),
        const AscentAction('edit', 'Edit plan', AppIcons.edit, quick: true),
        AscentAction(
          isActive ? 'pause' : 'resume',
          isActive ? 'Pause' : 'Resume',
          isActive ? AppIcons.pauseCircleOutline : AppIcons.playCircleOutline,
          quick: true,
        ),
        if (!plan.isStopped)
          const AscentAction('stop', 'Stop plan', AppIcons.removeCircleOutline),
        const AscentAction(
          'delete',
          'Delete plan',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case 'open':
        context.push(planRoute(plan.id));
      case 'edit':
        context.push(planPadEditRoute(plan.id));
      case 'pause':
      case 'resume':
      case 'stop':
        final target = switch (pick) {
          'pause' => 'paused',
          'stop' => 'stopped',
          _ => 'active',
        };
        final undo = await store.setStatus(plan.id, target);
        if (!context.mounted || undo == null) return;
        final msg = switch (target) {
          'paused' => '“${plan.title}” paused',
          'stopped' => '“${plan.title}” stopped',
          _ => '“${plan.title}” resumed',
        };
        AscentSnackBar.undo(context, message: msg, onUndo: () => undo());
      case 'delete':
        AscentHaptics.mediumImpact();
        final undo = await store.delete(plan.id, andSteps: false);
        if (!context.mounted || undo == null) return;
        AscentSnackBar.undo(
          context,
          message: '“${plan.title}” removed, to-dos kept',
          onUndo: () => undo(),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        if (plan.isPaused)
          'Paused'
        else if (plan.isStopped)
          'Stopped'
        else if (recipe != null)
          'Day ${recipe.dayNumber(now).clamp(1, recipe.totalDays)} of ${recipe.totalDays}'
        else
          planDayLabel(at, now),
        if (recipe == null && timed && plan.isActive)
          planTimeLabel(formatHm(at.hour, at.minute)),
        if (n > 0) '${plan.done} of $n${recipe != null ? ' today' : ' done'}',
        if (running && n > 0 && !plan.finished) planNowLine(plan, now),
      ].join(' · '),
      leading: plan.finished
          ? const SizedBox.square(
              dimension: 30,
              child: Center(child: AscentTick(done: true, size: 26)),
            )
          : GroupedRow.tile(
              context,
              plan.isPaused ? AppIcons.pauseCircleOutline : AppIcons.eventNote,
              color: plan.isPaused
                  ? t.warning
                  : plan.isStopped
                  ? t.labelTertiary
                  : t.action,
            ),
      trailing: IconButton(
        key: ValueKey('plan_tile_menu_${plan.id}'),
        tooltip: 'Plan actions for ${plan.title}',
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
        icon: Icon(AppIcons.moreHoriz, size: 18, color: t.labelTertiary),
        onPressed: () {
          AscentHaptics.selectionClick();
          _openMenu(context, ref);
        },
      ),
      onTap: () {
        AscentHaptics.selectionClick();
        context.push(planRoute(plan.id));
      },
    );
  }
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({required this.plan});
  final PlanCollectionView plan;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final paused = plan.status == 'paused';
    final archived = plan.status == 'archived';
    final parts = <String>[
      if (paused) 'Paused' else if (archived) 'Archived' else 'Repeating',
      '${plan.done} of ${plan.total} done',
      if (plan.overdue > 0 && !paused && !archived) '${plan.overdue} overdue',
    ];
    return GroupedRow(
      key: ValueKey('plan_collection_tile_${plan.id}'),
      title: plan.title,
      subtitle: parts.join(' · '),
      leading: GroupedRow.tile(
        context,
        paused
            ? AppIcons.pauseCircleOutline
            : archived
            ? AppIcons.archive
            : AppIcons.eventRepeat,
        color: paused
            ? t.warning
            : archived
            ? t.labelTertiary
            : t.action,
      ),
      trailing: IconButton(
        key: ValueKey('plan_collection_menu_${plan.id}'),
        tooltip: 'Plan actions for ${plan.title}',
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
        icon: Icon(AppIcons.moreHoriz, size: 18, color: t.labelTertiary),
        onPressed: () {
          AscentHaptics.selectionClick();
          showPlanActionMenu(context, plan);
        },
      ),
      onTap: () {
        AscentHaptics.selectionClick();
        showPlanCollectionDetail(context, plan.id);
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
