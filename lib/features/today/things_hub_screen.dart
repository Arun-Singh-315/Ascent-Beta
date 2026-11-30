import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'dart:ui' show ImageFilter;
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import 'package:flutter/material.dart';
import 'widgets/things_row.dart';
import 'widgets/things_today_view.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/brand_palette.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_composer.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../home/widgets/activity_composer.dart';
import '../plans/widgets/home_plans_preview.dart';
import 'add_activity_sheet.dart';
import 'models/things_sections.dart';
import 'screens/add_activity_screen.dart';
import 'things_providers.dart';
import '../../shared/widgets/group_header.dart';
import '../capture/capture_button.dart';

/// The planning hero (CLAUDE.md §5.2): Today · Upcoming · Anytime · Routines.
class ThingsHubScreen extends ConsumerStatefulWidget {
  const ThingsHubScreen({
    super.key,
    this.initialTab,
    this.initialFocusId,
    this.initialMode,
  });

  /// `today` (or legacy `now` / `done`), `upcoming`, `anytime`, `routines`
  /// (or legacy `plans`).
  final String? initialTab;
  final String? initialFocusId;
  final String? initialMode;

  @override
  ConsumerState<ThingsHubScreen> createState() => _ThingsHubScreenState();
}

class _ThingsHubScreenState extends ConsumerState<ThingsHubScreen> {
  late ThingsSegment _segment = thingsSegmentForTab(widget.initialTab);
  late bool _showCompleted = widget.initialTab == 'done';
  late bool _wrapupMode = widget.initialMode == 'wrapup';
  String _query = '';
  bool _showSearch = false;
  bool _moving = false;
  final FocusNode _composerFocusNode = FocusNode();

  /// Day parts opened past their fold (medicine starts folded).
  final _openParts = <DayPart>{};

  /// Today's filter chip (null: everything) and List or Timeline view.
  ThingsFilter? _filter;
  late bool _timeline =
      ref.read(sharedPreferencesProvider).getBool(_timelineKey) ?? false;
  static const _timelineKey = 'things_today_timeline';
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _anytimeController = TextEditingController();
  bool _savingAnytime = false;

  static const _starters = [
    'Drink a glass of water',
    'Read for 20 minutes',
    'Plan tomorrow',
  ];

  @override
  void initState() {
    super.initState();
    _checkInitialFocus();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _anytimeController.dispose();
    _composerFocusNode.dispose();
    super.dispose();
  }

  void _checkInitialFocus() {
    final focusId = widget.initialFocusId;
    if (focusId == null || focusId.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final activities = await ref.read(todayActivitiesProvider.future);
      if (!mounted) return;
      if (!activities.any(
        (a) => a.id == focusId || a.linkedTaskId.toString() == focusId,
      )) {
        AscentSnackBar.show(
          context,
          message: 'This activity is no longer pending. Here are your Things.',
        );
      }
    });
  }

  Color get _dueColor => context.glass.isDark
      ? SharedControlColors.dueRedDark
      : SharedControlColors.dueRed;

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _selectSegment(ThingsSegment segment) {
    setState(() => _segment = segment);
  }

  void _toggleSearch() => setState(() {
    _showSearch = !_showSearch;
    if (!_showSearch) {
      _query = '';
      _searchController.clear();
    }
  });

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  /// Moves dated tasks to [day] and offers Undo. Reminders move with them.
  Future<void> _moveTasks(
    Iterable<int> taskIds,
    DateTime day, {
    required String Function(int count) message,
  }) async {
    if (_moving) return;
    setState(() => _moving = true);
    HapticFeedback.lightImpact();
    final dao = ref.read(taskDaoProvider);
    try {
      final moved = await dao.moveManyToDay(taskIds, day);
      if (!mounted) return;
      if (moved.isEmpty) {
        AscentSnackBar.show(context, message: 'Nothing could be moved.');
        return;
      }
      showUndoSnackbar(
        context,
        message: message(moved.length),
        onUndo: () => dao.restorePlannedDays(moved),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not move your things. Nothing changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _moveOverdueToToday(ThingsTodayView view) => _moveTasks(
    view.movableOverdueTaskIds,
    _today,
    message: (n) => 'Moved $n ${n == 1 ? 'thing' : 'things'} to today',
  );

  Future<void> _carryOverToTomorrow(ThingsTodayView view) async {
    final ids = [
      for (final a in [...view.overdue, ...view.today])
        if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
    ];
    await _moveTasks(
      ids,
      _today.add(const Duration(days: 1)),
      message: (n) => 'Moved $n ${n == 1 ? 'thing' : 'things'} to tomorrow',
    );
    if (mounted) setState(() => _wrapupMode = false);
  }

  /// Empty-state starter: creates a real to-do for today, with Undo.
  Future<void> _addStarter(String title) async {
    final dao = ref.read(taskDaoProvider);
    final id = await dao.insertTask(
      TaskTableCompanion.insert(title: title, plannedDate: Value(_today)),
    );
    if (!mounted) return;
    HapticFeedback.lightImpact();
    showUndoSnackbar(
      context,
      message: 'Added “$title” to today',
      onUndo: () => dao.deleteTask(id),
    );
  }

  /// Saves an undated thing for the Anytime list, with Undo.
  Future<void> _addAnytime() async {
    final title = _anytimeController.text.trim();
    if (title.isEmpty || _savingAnytime) return;
    if (title.length > 300) {
      AscentSnackBar.error(context, message: 'Keep it under 300 characters.');
      return;
    }
    setState(() => _savingAnytime = true);
    final dao = ref.read(taskDaoProvider);
    try {
      final id = await dao.insertTask(TaskTableCompanion.insert(title: title));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _anytimeController.clear();
      showUndoSnackbar(
        context,
        message: 'Added “$title” to Anytime',
        onUndo: () => dao.deleteTask(id),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not save. Your text is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingAnytime = false);
    }
  }

  void _focusComposer() {
    if (_usesScrollingControls(context)) {
      _openAddScreen();
    } else {
      _composerFocusNode.requestFocus();
    }
  }

  void _openAddScreen() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const AddActivityScreen()));

  bool _usesScrollingControls(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) >= 1.45 ||
      MediaQuery.sizeOf(context).height < 600;

  // ---------------------------------------------------------------------------
  // Building blocks
  // ---------------------------------------------------------------------------

  // The light list row: thousands of things scroll smoothly.
  Widget _row(TodayActivityItem item) =>
      ThingsRow(key: ValueKey('things_item_${item.id}'), item: item);

  Widget _sectionHeader(
    String title, {
    Color? color,
    int? count,
    Widget? trailing,
    Key? key,
  }) {
    final g = context.glass;
    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                count == null ? title : '$title · $count',
                style: AscentTextStyles.sectionHeading.copyWith(
                  color: color ?? g.ink,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  /// A grouped, rounded list of rows (CLAUDE.md §3.3).
  Widget _group(List<TodayActivityItem> items, {Key? key}) {
    final g = context.glass;
    return SliverPadding(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      sliver: SliverList.separated(
        itemCount: items.length,
        itemBuilder: (_, i) => _row(items[i]),
        separatorBuilder: (_, _) => Divider(
          height: 1,
          thickness: .5,
          indent: 46,
          color: g.line.withValues(alpha: .6),
        ),
      ),
    );
  }

  List<Widget> _section(
    String title,
    List<TodayActivityItem> items, {
    required String id,
    Color? color,
    Widget? trailing,
  }) {
    if (items.isEmpty) return const [];
    return [
      SliverToBoxAdapter(
        child: _sectionHeader(
          title,
          color: color,
          count: items.length,
          trailing: trailing,
          key: ValueKey('things_section_$id'),
        ),
      ),
      _group(items, key: ValueKey('things_group_$id')),
    ];
  }

  /// Today as one big card: sections by part of the day (and medicine
  /// together), each with a tinted icon header and hairlines between, so
  /// long lists stay readable and you can see at a glance what is where.
  Widget _dayBoard(List<TodayActivityItem> items) {
    final g = context.glass;
    final parts = groupByDayPart(items);
    Color tint(DayPart p) => switch (p) {
      DayPart.morning => g.amber,
      DayPart.afternoon => g.actionInk,
      DayPart.evening => BrandPalette.pillarTint('mind', dark: g.isDark),
      DayPart.anytime => g.inkMuted,
      DayPart.medicine => BrandPalette.pillarTint('medicine', dark: g.isDark),
    };
    IconData icon(DayPart p) => switch (p) {
      DayPart.morning => AppIcons.wbTwilight,
      DayPart.afternoon => AppIcons.wbSunny,
      DayPart.evening => AppIcons.nightlight,
      DayPart.anytime => AppIcons.allInclusive,
      DayPart.medicine => AppIcons.medication,
    };
    // One group per part of the day; its header sticks to the top while
    // its rows scroll, so with a long list you always know where you are.
    // Medicine folds into its heading (taken, next dose); any other part
    // with many things shows the first few and "Show N more".
    const fold = 6, preview = 5;
    String timeOf(TodayActivityItem a) {
      final at = a.scheduledTime ?? a.plannedDate;
      return at == null
          ? ''
          : MaterialLocalizations.of(
              context,
            ).formatTimeOfDay(TimeOfDay.fromDateTime(at));
    }

    return SliverMainAxisGroup(
      key: const ValueKey('things_day_board'),
      slivers: [
        for (final (part, rows) in parts)
          () {
            final medicine = part == DayPart.medicine;
            final open = _openParts.contains(part);
            final folded = medicine
                ? !open && rows.length > 2
                : !open && rows.length > fold;
            final shown = !folded
                ? rows
                : medicine
                ? const <TodayActivityItem>[]
                : rows.take(preview).toList();
            final taken = rows
                .where((a) => a.status == TodayActivityStatus.done)
                .length;
            final next = rows
                .where((a) => a.status != TodayActivityStatus.done)
                .firstOrNull;
            void toggle() {
              HapticFeedback.selectionClick();
              setState(
                () => open ? _openParts.remove(part) : _openParts.add(part),
              );
            }

            return SliverMainAxisGroup(
              key: ValueKey('things_part_${part.name}'),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _StickyHeader(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: medicine && rows.length > 2 ? toggle : null,
                      child: GroupHeader(
                        icon: icon(part),
                        tint: tint(part),
                        title: part.label,
                        count: medicine ? null : rows.length,
                        trailing: !medicine
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      [
                                        '$taken/${rows.length}',
                                        if (next != null && folded)
                                          'next ${timeOf(next)}',
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AscentTextStyles.caption.copyWith(
                                        color: context.glass.inkMuted,
                                      ),
                                    ),
                                  ),
                                  AscentButton.icon(
                                    key: const ValueKey('things_medicine_fold'),
                                    icon: folded
                                        ? AppIcons.keyboardArrowDown
                                        : AppIcons.keyboardArrowUp,
                                    tooltip: folded
                                        ? 'Show doses'
                                        : 'Fold doses',
                                    onPressed: rows.length > 2 ? toggle : null,
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) => _row(shown[i]),
                  ),
                ),
                if (folded && !medicine)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(52, 2, 16, 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AscentButton.ghost(
                          key: ValueKey('things_more_${part.name}'),
                          label: 'Show ${rows.length - preview} more',
                          icon: AppIcons.keyboardArrowDown,
                          iconAtEnd: true,
                          compact: true,
                          onPressed: toggle,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }(),
      ],
    );
  }

  Widget _box(Widget child) => SliverToBoxAdapter(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _fill(Widget child) =>
      SliverFillRemaining(hasScrollBody: false, child: child);

  Widget _noMatches() => _box(
    EmptyState.inline(
      icon: AppIcons.searchOff,
      title: 'No things match “$_query”',
      actionLabel: 'Clear search',
      onAction: _clearSearch,
    ),
  );

  Widget _summary(List<TodayActivityItem> items) {
    final g = context.glass;
    final done = items.where((a) => a.status == TodayActivityStatus.done);
    final total = items.length;
    if (total == 0) return const SizedBox.shrink();
    final progress = (done.length / total).clamp(0.0, 1.0);
    final left = total - done.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: left == 0 ? 'All done' : '$left left',
                  style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
                ),
                TextSpan(
                  text: left == 0
                      ? '  ·  ${done.length} completed'
                      : '  ·  ${done.length} done today',
                  style: AscentTextStyles.supportingText.copyWith(
                    color: g.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: g.line.withValues(alpha: g.isDark ? .35 : .20),
              color: progress == 1 ? context.doneInk : g.actionInk,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Segments
  // ---------------------------------------------------------------------------

  Future<void> _viewMenu(List<TodayActivityItem> items) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Show Today',
      actions: [
        AscentAction(
          'view',
          _timeline ? 'As a list' : 'As a timeline',
          _timeline ? AppIcons.viewAgenda : AppIcons.timeline,
        ),
        for (final f in ThingsFilter.values)
          if (items.any(f.matches) && f != _filter)
            AscentAction(
              f.name,
              'Only ${f.label.toLowerCase()} · ${items.where(f.matches).length}',
              f.icon,
              group: 'Filter',
            ),
        if (_filter != null)
          const AscentAction(
            'all',
            'Show everything',
            AppIcons.doneAll,
            group: 'Filter',
          ),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick == 'view') return _setTimeline(!_timeline);
    HapticFeedback.selectionClick();
    setState(
      () => _filter = pick == 'all'
          ? null
          : ThingsFilter.values.firstWhere((f) => f.name == pick),
    );
  }

  void _setTimeline(bool on) {
    HapticFeedback.selectionClick();
    setState(() => _timeline = on);
    ref.read(sharedPreferencesProvider).setBool(_timelineKey, on);
  }

  List<Widget> _todaySlivers(List<TodayActivityItem> items) {
    final all = groupToday(items);
    bool keep(TodayActivityItem a) =>
        matchesThingsQuery(a, _query) && (_filter?.matches(a) ?? true);
    // Up next leads only when there is a list to lead (3+ open things),
    // never a medicine dose (doses keep their own fold), and its row moves
    // up into the card instead of showing twice.
    final pending = [
      ...all.overdue,
      ...all.today,
    ].where((a) => a.sourceType != 'medicine').toList();
    final upNext = _query.isEmpty && _filter == null && pending.length >= 3
        ? pickUpNext(pending)
        : null;
    final then = upNext == null
        ? null
        : pickUpNext(pending.where((a) => a.id != upNext.id).toList());
    bool keepRow(TodayActivityItem a) => keep(a) && a.id != upNext?.id;
    final view = ThingsTodayView(
      overdue: all.overdue.where(keepRow).toList(),
      today: all.today.where(keepRow).toList(),
      completed: all.completed.where(keep).toList(),
    );
    final hasPending = all.overdue.isNotEmpty || all.today.isNotEmpty;

    if (all.isEmpty && !items.any(isAnytimeThing)) {
      return [
        _fill(
          EmptyState(
            icon: AppIcons.checkCircleOutline,
            title: 'Your day is wide open',
            subtitle:
                'Add one thing you want to get done today. You can add a time or reminder whenever you like.',
            actionLabel: 'Add your first thing',
            onAction: _focusComposer,
            starters: [
              for (final title in _starters)
                EmptyStarter(label: title, onTap: () => _addStarter(title)),
            ],
          ),
        ),
      ];
    }
    if (_query.isNotEmpty && view.isEmpty) return [_noMatches()];

    return [
      // Progress counts only what belongs to today, not Anytime things.
      if (_query.isEmpty)
        SliverToBoxAdapter(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _summary([
                  ...all.overdue,
                  ...all.today,
                  ...all.completed,
                ]),
              ),
              // One quiet button for how Today looks: list or timeline,
              // and an optional filter. Keeps the page calm.
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: AscentButton.icon(
                  key: const ValueKey('things_view_menu'),
                  icon: AppIcons.tune,
                  tooltip: 'View and filter',
                  onPressed: () => _viewMenu([
                    ...all.overdue,
                    ...all.today,
                    ...all.completed,
                  ]),
                ),
              ),
            ],
          ),
        ),
      if (upNext != null)
        SliverToBoxAdapter(
          child: ThingsUpNextCard(item: upNext, then: then),
        ),
      if (_query.isEmpty && _filter != null)
        SliverToBoxAdapter(
          child: ThingsFilterChips(
            items: [...all.overdue, ...all.today, ...all.completed],
            selected: _filter,
            onChanged: (f) => setState(() => _filter = f),
          ),
        ),
      if (_filter != null && view.isEmpty)
        _box(
          EmptyState.inline(
            icon: _filter!.icon,
            title: 'Nothing ${_filter!.label.toLowerCase()} today',
            actionLabel: 'Show all',
            onAction: () => setState(() => _filter = null),
          ),
        ),
      if (_wrapupMode && hasPending)
        SliverToBoxAdapter(child: _buildWrapup(all)),
      ..._section(
        'Overdue',
        view.overdue,
        id: 'overdue',
        color: _dueColor,
        trailing: view.movableOverdueTaskIds.isEmpty
            ? null
            : AscentButton.ghost(
                key: const ValueKey('things_move_overdue'),
                label: 'Move all to today',
                compact: true,
                loading: _moving,
                onPressed: () => _moveOverdueToToday(view),
              ),
      ),
      if (view.today.isNotEmpty)
        _timeline
            ? SliverToBoxAdapter(child: ThingsTimeline(items: view.today))
            : _dayBoard(view.today)
      else if (_query.isEmpty && _filter == null && view.overdue.isEmpty)
        _box(
          EmptyState.inline(
            icon: AppIcons.doneAll,
            title: all.completed.isEmpty
                ? 'Nothing planned for today yet'
                : 'All done for today',
            actionLabel: 'Add a thing',
            onAction: _focusComposer,
          ),
        ),
      if (view.completed.isNotEmpty) ...[
        SliverToBoxAdapter(child: _completedHeader(view.completed.length)),
        if (_showCompleted || _query.isNotEmpty) ...[
          _group(view.completed, key: const ValueKey('things_group_completed')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: AscentButton.ghost(
                label: 'Browse all history',
                icon: AppIcons.history,
                compact: true,
                onPressed: () => context.push('/history'),
              ),
            ),
          ),
        ],
      ],
    ];
  }

  Widget _completedHeader(int count) {
    final g = context.glass;
    final open = _showCompleted || _query.isNotEmpty;
    return Semantics(
      button: true,
      expanded: open,
      excludeSemantics: true,
      label: 'Completed, $count ${count == 1 ? 'thing' : 'things'}',
      child: InkWell(
        key: const ValueKey('things_completed_toggle'),
        onTap: _query.isNotEmpty
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _showCompleted = !_showCompleted);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Completed · $count',
                    style: AscentTextStyles.sectionHeading.copyWith(
                      color: g.inkMuted,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: Icon(AppIcons.expandMore, color: g.inkMuted, size: 22),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _upcomingSlivers() {
    final async = ref.watch(upcomingThingsProvider);
    final items = async.value;
    if (items == null) return [_loadingSliver()];
    final now = DateTime.now();
    final days = groupUpcoming(
      items.where((a) => matchesThingsQuery(a, _query)),
      now,
    );
    if (days.isEmpty) {
      if (_query.isNotEmpty) return [_noMatches()];
      return [
        _fill(
          EmptyState(
            icon: AppIcons.event,
            title: 'Nothing coming up',
            subtitle:
                'Things you plan for later days show up here, grouped by day.',
            actionLabel: 'Plan something',
            onAction: () => AddActivitySheet.show(
              context,
              initialDate: _today.add(const Duration(days: 1)),
            ),
          ),
        ),
      ];
    }
    return [
      for (final day in days)
        ..._section(
          upcomingDayLabel(day.day, now),
          day.items,
          id: 'day_${day.day.toIso8601String().substring(0, 10)}',
        ),
    ];
  }

  List<Widget> _anytimeSlivers(List<TodayActivityItem> items) {
    final anytime = anytimeThings(
      items,
    ).where((a) => matchesThingsQuery(a, _query)).toList();
    if (anytime.isEmpty) {
      if (_query.isNotEmpty) return [_noMatches()];
      return [
        _fill(
          EmptyState(
            icon: AppIcons.inbox,
            title: 'Nothing waiting for anytime',
            subtitle:
                'Keep things without a date here and pick them up when you have a moment.',
            actionLabel: 'Add an anytime thing',
            onAction: _composerFocusNode.requestFocus,
          ),
        ),
      ];
    }
    return _section('No date', anytime, id: 'anytime');
  }

  List<Widget> _routineSlivers(List<TodayActivityItem> items) {
    final daily = dailyRoutines(
      items,
    ).where((a) => matchesThingsQuery(a, _query)).toList();
    return [
      ..._section('Every day', daily, id: 'daily'),
      SliverToBoxAdapter(child: _sectionHeader('Plans and routines')),
      const SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: HomePlansPreview()),
      ),
    ];
  }

  Widget _loadingSliver() => SliverPadding(
    padding: const EdgeInsets.all(16),
    sliver: SliverList.list(
      children: [
        SkeletonShimmer(height: 160),
        const SizedBox(height: 12),
        SkeletonShimmer(height: 120),
      ],
    ),
  );

  Widget _errorSliver() => _fill(
    Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Unable to load your things. Your tasks and history are preserved.',
              textAlign: TextAlign.center,
              style: AscentTextStyles.supportingText.copyWith(
                color: context.glass.inkMuted,
              ),
            ),
            const SizedBox(height: 12),
            AscentButton.tonal(
              label: 'Retry',
              icon: AppIcons.refresh,
              onPressed: () => ref.invalidate(todayActivitiesProvider),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildWrapup(ThingsTodayView view) {
    final g = context.glass;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(16),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(AppIcons.nightlightRound, size: 16, color: g.actionInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Evening wrap-up',
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                ),
                AscentButton.icon(
                  icon: AppIcons.close,
                  tooltip: 'Dismiss wrap-up',
                  semanticLabel: 'Dismiss wrap-up',
                  onPressed: () => setState(() => _wrapupMode = false),
                ),
              ],
            ),
            Text(
              'Ready to close out today? Move what’s left to tomorrow in one tap.',
              style: AscentTextStyles.supportingText.copyWith(
                color: g.inkMuted,
              ),
            ),
            const SizedBox(height: 10),
            AscentButton.primary(
              key: const ValueKey('things_carry_over'),
              compact: true,
              expanded: true,
              label: 'Move to tomorrow',
              icon: AppIcons.nextPlan,
              loading: _moving,
              onPressed: () => _carryOverToTomorrow(view),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearch() => AppTextField(
    controller: _searchController,
    autofocus: true,
    hintText: 'Search your things',
    prefixIcon: const Icon(AppIcons.search, size: 20),
    suffixIcon: _query.isNotEmpty
        ? AscentButton.icon(
            icon: AppIcons.clear,
            tooltip: 'Clear search',
            semanticLabel: 'Clear search',
            onPressed: _clearSearch,
          )
        : null,
    onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
  );

  Widget _buildComposer(BuildContext context) {
    // Anytime things have no date, so that segment gets a one-field capture
    // that saves without one.
    if (_segment == ThingsSegment.anytime) {
      return AscentComposer(
        key: const ValueKey('things_anytime_composer'),
        controller: _anytimeController,
        focusNode: _composerFocusNode,
        hint: 'e.g. Read that article',
        maxLines: 1,
        submitOnEnter: true,
        busy: _savingAnytime,
        fieldKey: const ValueKey('things_anytime_field'),
        sendKey: const ValueKey('things_anytime_send'),
        sendTooltip: 'Add to Anytime',
        onSend: (_) => _addAnytime(),
      );
    }
    if (!_usesScrollingControls(context)) {
      return ActivityComposer(
        key: ValueKey('things_composer_${_segment.name}'),
        focusNode: _composerFocusNode,
        defaultDay: _segment == ThingsSegment.upcoming
            ? _today.add(const Duration(days: 1))
            : null,
      );
    }
    return AscentButton.primary(
      label: 'Add a thing',
      icon: AppIcons.add,
      onPressed: _openAddScreen,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activities = ref.watch(todayActivitiesProvider);
    final items = activities.value;
    final List<Widget> content;
    if (_segment == ThingsSegment.upcoming) {
      content = _upcomingSlivers();
    } else if (items == null) {
      content = [activities.hasError ? _errorSliver() : _loadingSliver()];
    } else {
      content = switch (_segment) {
        ThingsSegment.today => _todaySlivers(items),
        ThingsSegment.anytime => _anytimeSlivers(items),
        ThingsSegment.routines => _routineSlivers(items),
        ThingsSegment.upcoming => const [],
      };
    }

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Things',
        largeTitle: true,
        showBackButton: false,
        // Its own calm sky backdrop with a faint doodle, like Mind and Riya;
        // the list sits straight on it.
        backgroundColor: Colors.transparent,
        actions: [
          const CaptureButton.nav(),
          AscentButton.icon(
            icon: _showSearch ? AppIcons.searchOff : AppIcons.search,
            tooltip: _showSearch ? 'Close search' : 'Search things',
            semanticLabel: _showSearch ? 'Close search' : 'Search things',
            onPressed: _toggleSearch,
          ),
          // Calendar, reminders and history in one labelled menu, so the
          // bar never shows a row of puzzling icons.
          AscentButton.icon(
            key: const ValueKey('things_more_button'),
            icon: AppIcons.moreHoriz,
            tooltip: 'Calendar, reminders, history',
            semanticLabel: 'More: calendar, reminders and history',
            onPressed: _moreMenu,
          ),
        ],
        body: Column(
          children: [
            // Fixed: segments and search stay put; only the list card scrolls.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: AscentSegmentedControl<ThingsSegment>(
                key: const ValueKey('things_segments'),
                segments: [
                  for (final s in ThingsSegment.values)
                    AscentSegment(
                      key: ValueKey('things_segment_${s.name}'),
                      value: s,
                      label: s.label,
                    ),
                ],
                selected: _segment,
                onChanged: _selectSegment,
              ),
            ),
            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: _buildSearch(),
              ),
            // The list lies on the backdrop (no box) and fades out under the
            // quick add instead of ending in a hard edge.
            Expanded(
              child: ScrollEdgeFade(
                extent: 20,
                child: Scrollbar(
                  thickness: 3,
                  radius: const Radius.circular(999),
                  child: CustomScrollView(
                    key: ValueKey('things_list_${_segment.name}'),
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    slivers: [
                      ...content,
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  ),
                ),
              ),
            ),
            // Quick add on every list segment; Routines has its own plan
            // controls.
            if (_segment != ThingsSegment.routines)
              SafeArea(
                top: false,
                // No strip of its own: the field sits straight on the page,
                // like Mindspace's composer.
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: _buildComposer(context),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _moreMenu() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Things',
      actions: const [
        AscentAction('calendar', 'Calendar', AppIcons.calendarMonth),
        AscentAction('reminders', 'Reminders', AppIcons.notificationsNone),
        AscentAction('history', 'History', AppIcons.history),
      ],
    );
    if (!mounted || pick == null) return;
    context.push(switch (pick) {
      'calendar' => '/calendar?scope=things',
      'reminders' => '/reminders',
      _ => '/history',
    });
  }
}

/// A day-part heading that sticks to the top of the list while its rows
/// scroll; a soft frosted strip keeps it readable over the rows.
class _StickyHeader extends SliverPersistentHeaderDelegate {
  _StickyHeader({required this.child});
  final Widget child;

  static const _height = 52.0;

  @override
  double get minExtent => _height;
  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final bg = AscentBackdrop.bottomOf(context, BackdropTone.things);
    final header = Container(
      color: overlaps ? bg.withValues(alpha: .88) : null,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
      alignment: Alignment.centerLeft,
      child: child,
    );
    // Frosted only while it sits over rows; at rest it is just the heading.
    if (!overlaps) return header;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: header,
      ),
    );
  }

  @override
  bool shouldRebuild(_StickyHeader old) => old.child != child;
}
