import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'models/week_load.dart';
import '../../app/theme/surface_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/buddy/buddy_plans.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/features/feature_registry.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_composer.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_spotlight.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/scroll_edge_fade.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/undo_snackbar.dart';
import '../capture/capture_button.dart';
import '../home/widgets/activity_composer.dart';
import '../plans/widgets/home_plans_preview.dart';
import 'models/things_day.dart';
import '../medicine/missed_doses.dart';
import 'models/things_sections.dart';
import 'screens/add_activity_screen.dart';
import 'things_providers.dart';
import 'widgets/things_row.dart';
import 'widgets/trip_packing.dart';
import '../../shared/share/share_out.dart';

DateTime _d0(DateTime t) => DateTime(t.year, t.month, t.day);
bool _same(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
final _time = DateFormat('h:mm a');
final _dueDay = DateFormat('d MMM');

/// The planning hero (docs/PRODUCT.md §5.2), kept simple: a strip of days and one
/// list for the chosen day with everything that has a time (to-dos, timed
/// activities, medicine, reminders) in time order, a Now line, "any time"
/// things after it, and one add bar. Someday (no date) and Routines are a
/// tap away; nothing else competes for the screen.
class ThingsHubScreen extends ConsumerStatefulWidget {
  const ThingsHubScreen({
    super.key,
    this.initialTab,
    this.initialFocusId,
    this.initialMode,
  });

  /// Deep links: `upcoming` opens tomorrow, `anytime` opens Someday,
  /// `routines` (or legacy `plans`) opens Routines; anything else is today.
  final String? initialTab;
  final String? initialFocusId;
  final String? initialMode;

  @override
  ConsumerState<ThingsHubScreen> createState() => _ThingsHubScreenState();
}

class _ThingsHubScreenState extends ConsumerState<ThingsHubScreen> {
  final DateTime _today = _d0(DateTime.now());
  late DateTime _day = widget.initialTab == 'upcoming'
      ? _today.add(const Duration(days: 1))
      : _today;
  late bool _wrapupMode = widget.initialMode == 'wrapup';
  String _query = '';
  bool _showSearch = false;
  bool _moving = false;
  final _composerFocusNode = FocusNode();
  final _searchController = TextEditingController();

  /// The list as last built, for "Share this day".
  ThingsDay? _lastView;

  /// The item a tap elsewhere asked for, until it has been lit.
  String? _lit;
  final _dayScroll = ScrollController();

  /// Set once the lit row is built (it may be far down a lazy list).
  bool _litBuilt = false;

  bool _isLit(TodayActivityItem a) =>
      _lit != null && (a.id == _lit || '${a.linkedTaskId}' == _lit);

  Widget _spot(TodayActivityItem a, Widget child) {
    if (!_isLit(a)) return child;
    _litBuilt = true;
    return AscentSpotlight(
      key: ValueKey('things_lit_${a.id}'),
      on: true,
      onDone: () => setState(() => _lit = null),
      child: child,
    );
  }

  /// Medicine times opened to show each dose.
  final _openMedicine = <String>{};

  static const _origin = 500;
  late final _weeks = PageController(initialPage: _origin + _weekOffset(_day));

  static const _starters = [
    'Drink a glass of water',
    'Read for 20 minutes',
    'Plan tomorrow',
  ];

  static DateTime _monday(DateTime d) =>
      _d0(d).subtract(Duration(days: d.weekday - DateTime.monday));

  int _weekOffset(DateTime d) =>
      _monday(d).difference(_monday(_today)).inDays ~/ 7;

  @override
  void initState() {
    super.initState();
    _checkInitialFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (widget.initialTab) {
        case 'anytime':
          _openSomeday();
        case 'routines' || 'plans':
          _openRoutines();
      }
    });
  }

  @override
  void dispose() {
    _dayScroll.dispose();
    _searchController.dispose();
    _composerFocusNode.dispose();
    _weeks.dispose();
    super.dispose();
  }

  /// A tap elsewhere asked for one item: go to the day it is on, scroll to
  /// it and light it for a second. Undated ones are lit in Someday.
  void _checkInitialFocus() {
    final focusId = widget.initialFocusId;
    if (focusId == null || focusId.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final activities = await ref.read(todayActivitiesProvider.future);
      if (!mounted) return;
      final here = activities
          .where((a) => a.id == focusId || '${a.linkedTaskId}' == focusId)
          .firstOrNull;
      if (here != null && isAnytimeThing(here)) {
        if (here.status != TodayActivityStatus.done) {
          return _openSomeday(light: here.id);
        }
      }
      if (here == null) {
        final id = int.tryParse(focusId);
        final task = id == null
            ? null
            : await ref.read(taskDaoProvider).getTaskById(id);
        if (!mounted) return;
        final day = task?.plannedDate;
        if (task == null || task.isArchived || day == null) {
          AscentSnackBar.show(
            context,
            message: task == null
                ? 'This one was deleted. Here are your Things.'
                : 'This one is finished. Here are your Things.',
          );
          return;
        }
        setState(() => _day = _d0(day));
        if (_weeks.hasClients) _weeks.jumpToPage(_origin + _weekOffset(_day));
      }
      if (here?.sourceType == 'medicine') {
        final at = here!.scheduledTime ?? here.plannedDate;
        _openMedicine.add(MedicineEntry([here], at).slot);
      }
      setState(() => _lit = focusId);
      // The day's list may still be loading.
      for (var i = 0; i < 60 && mounted && _lastView == null; i++) {
        await WidgetsBinding.instance.endOfFrame;
      }
      if (mounted) await AscentSpotlight.reveal(_dayScroll, () => _litBuilt);
    });
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _pick(DateTime d) {
    AscentHaptics.selectionClick();
    setState(() => _day = _d0(d));
    final page = _origin + _weekOffset(_day);
    if (_weeks.hasClients && _weeks.page?.round() != page) {
      _weeks.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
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
    AscentHaptics.lightImpact();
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

  /// "Let go" of an overdue pile: the to-dos move to Someday (no date),
  /// out of today's way but not deleted. Undo puts every date back.
  Future<void> _letGo(Iterable<int> taskIds) async {
    if (_moving) return;
    setState(() => _moving = true);
    AscentHaptics.lightImpact();
    final dao = ref.read(taskDaoProvider);
    try {
      final moved = await dao.letGoMany(taskIds);
      if (!mounted || moved.isEmpty) return;
      final n = moved.length;
      showUndoSnackbar(
        context,
        message: 'Moved $n ${n == 1 ? 'thing' : 'things'} to Someday',
        onUndo: () => dao.restoreExactDates(moved),
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not move. Nothing changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  Future<void> _carryOverToTomorrow(List<TodayActivityItem> pending) async {
    final ids = [
      for (final a in pending)
        if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
    ];
    await _moveTasks(
      ids,
      _today.add(const Duration(days: 1)),
      message: (n) => 'Moved $n ${n == 1 ? 'thing' : 'things'} to tomorrow',
    );
    if (mounted) setState(() => _wrapupMode = false);
  }

  /// Empty-state starter: creates a real to-do for the day, with Undo.
  Future<void> _addStarter(String title) async {
    final dao = ref.read(taskDaoProvider);
    final id = await dao.insertTask(
      TaskTableCompanion.insert(title: title, plannedDate: Value(_day)),
    );
    if (!mounted) return;
    AscentHaptics.lightImpact();
    showUndoSnackbar(
      context,
      message: 'Added “$title”',
      onUndo: () => dao.deleteTask(id),
    );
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

  void _openSomeday({String? light}) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => SomedayScreen(light: light)));

  void _openRoutines() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const RoutinesScreen()));

  Future<void> _moreMenu() async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Things',
      actions: const [
        AscentAction('plans', 'Plans', AppIcons.eventNote),
        AscentAction('share', 'Share this day', AppIcons.share),
        AscentAction('routines', 'Routines', AppIcons.repeat),
        AscentAction('calendar', 'Calendar', AppIcons.calendarMonth),
        AscentAction('reminders', 'Reminders', AppIcons.notificationsNone),
        AscentAction('history', 'History', AppIcons.history),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick == 'routines') return _openRoutines();
    if (pick == 'share') {
      final view = _lastView;
      if (view != null) {
        await showShareMenu(
          context,
          thingsDayShareText(_day, view),
          title: 'Share this day',
        );
      }
      return;
    }
    context.push(switch (pick) {
      'plans' => '/your-plans',
      'calendar' => '/calendar',
      'reminders' => '/reminders',
      _ => '/history',
    });
  }

  // ---------------------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------------------

  /// The chosen day's items: today's live list, the upcoming window, or (for
  /// past and far days) the saved tasks with their done state.
  List<TodayActivityItem>? _itemsFor(DateTime day) {
    if (_same(day, _today)) return ref.watch(todayActivitiesProvider).value;
    if (day.isAfter(_today) &&
        day.difference(_today).inDays <= upcomingWindowDays) {
      final up = ref.watch(upcomingThingsProvider).value;
      return up
          ?.where((a) => a.plannedDate != null && _same(a.plannedDate!, day))
          .toList();
    }
    final tasks = ref.watch(allTasksStreamProvider).value;
    return tasks == null
        ? null
        : [
            for (final t in tasks)
              if (t.plannedDate != null && _same(t.plannedDate!, day))
                upcomingItemFromTask(t).copyWith(
                  status: t.actualCompletedDate != null
                      ? TodayActivityStatus.done
                      : TodayActivityStatus.notStarted,
                ),
          ];
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final todayItems = ref.watch(todayActivitiesProvider).value;
    final items = _itemsFor(_day);
    final reminders =
        ref.watch(allRemindersProvider).value ?? const <Reminder>[];
    final view = _lastView = items == null
        ? null
        : buildThingsDay(
            day: _day,
            now: DateTime.now(),
            items: items,
            reminders: reminders,
            query: _query,
          );
    final someday = todayItems == null ? 0 : anytimeThings(todayItems).length;
    // Trips only when Travel is switched on (it is an optional module).
    final trips =
        ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)
        ? ref.watch(tripsProvider).value ?? const <TripView>[]
        : const <TripView>[];

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Things',
        largeTitle: true,
        showBackButton: false,
        backgroundColor: Colors.transparent,
        actions: [
          const CaptureButton.nav(),
          AscentButton.icon(
            icon: _showSearch ? AppIcons.searchOff : AppIcons.search,
            tooltip: _showSearch ? 'Close search' : 'Search things',
            semanticLabel: _showSearch ? 'Close search' : 'Search things',
            onPressed: _toggleSearch,
          ),
          AscentButton.icon(
            key: const ValueKey('things_plans_button'),
            icon: AppIcons.eventNote,
            tooltip: 'Plans',
            semanticLabel: 'Plans: every plan, running and past',
            onPressed: () => context.push('/your-plans'),
          ),
          AscentButton.icon(
            key: const ValueKey('things_more_button'),
            icon: AppIcons.moreHoriz,
            tooltip: 'Routines, calendar, reminders, history',
            semanticLabel:
                'More: plans, routines, calendar, reminders and history',
            onPressed: _moreMenu,
          ),
        ],
        body: Column(
          children: [
            _DayStrip(
              controller: _weeks,
              origin: _origin,
              today: _today,
              selected: _day,
              onPick: _pick,
            ),
            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: AppTextField(
                  controller: _searchController,
                  autofocus: true,
                  hintText: 'Search this day',
                  prefixIcon: const Icon(AppIcons.search, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? AscentButton.icon(
                          icon: AppIcons.clear,
                          tooltip: 'Clear search',
                          semanticLabel: 'Clear search',
                          onPressed: _clearSearch,
                        )
                      : null,
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
            if (view != null)
              _Progress(
                left: view.left,
                done: view.done,
                someday: someday,
                onSomeday: _openSomeday,
              ),
            Expanded(
              child: ScrollEdgeFade(
                extent: 20,
                child: CustomScrollView(
                  key: const ValueKey('things_list'),
                  controller: _dayScroll,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    if (view == null)
                      const SliverPadding(
                        padding: EdgeInsets.all(16),
                        sliver: SliverToBoxAdapter(child: ListSkeleton()),
                      )
                    else
                      ..._list(view, trips, t),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: _usesScrollingControls(context)
                    ? AscentButton.primary(
                        label: 'Add a thing',
                        icon: AppIcons.add,
                        onPressed: _openAddScreen,
                      )
                    : ActivityComposer(
                        key: ValueKey(
                          'things_composer_${_day.toIso8601String()}',
                        ),
                        focusNode: _composerFocusNode,
                        defaultDay: _same(_day, _today) ? null : _day,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _list(ThingsDay view, List<TripView> trips, AscentTokens t) {
    final isToday = _same(_day, _today);
    final trip = _tripLine(trips);
    final pack = isToday && _query.isEmpty
        ? tripToPack(trips, DateTime.now())
        : null;
    if (view.isEmpty) {
      final nothing = _query.isNotEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: EmptyState.inline(
                icon: AppIcons.searchOff,
                title: 'No things match “$_query”',
                actionLabel: 'Clear search',
                onAction: _clearSearch,
              ),
            )
          : EmptyState(
              icon: AppIcons.checkCircleOutline,
              title: isToday
                  ? 'Your day is wide open'
                  : 'Nothing planned for ${DateFormat('EEE d MMM').format(_day)}',
              subtitle:
                  'Add one thing you want to get done. You can add a time or reminder whenever you like.',
              actionLabel: 'Add a thing',
              onAction: _focusComposer,
              starters: [
                for (final title in _starters)
                  EmptyStarter(label: title, onTap: () => _addStarter(title)),
              ],
            );
      return [
        if (trip != null) SliverToBoxAdapter(child: trip),
        if (pack != null) SliverToBoxAdapter(child: TripPacking(trip: pack)),
        // Under a packing list there is no height left to centre it in.
        if (pack != null)
          SliverToBoxAdapter(child: nothing)
        else
          SliverFillRemaining(hasScrollBody: false, child: nothing),
      ];
    }
    final pending = [
      ...view.overdue,
      for (final e in [...view.timed, ...view.anytime])
        if (e is ThingEntry && e.item.status != TodayActivityStatus.done)
          e.item,
    ];
    return [
      if (trip != null) SliverToBoxAdapter(child: trip),
      if (_wrapupMode && isToday && pending.isNotEmpty)
        SliverToBoxAdapter(child: _wrapup(pending, t)),
      // Medicine missed on earlier days: one line, never a to-do each.
      if (isToday)
        const SliverToBoxAdapter(
          child: MissedDosesRow(padding: EdgeInsets.fromLTRB(16, 4, 16, 8)),
        ),
      if (view.overdue.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            key: const ValueKey('things_overdue_header'),
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpace.s8,
              children: [
                Text(
                  'Overdue · ${view.overdue.length}',
                  style: AscentTextStyles.label.copyWith(color: t.danger),
                ),
                if (view.movableOverdueTaskIds.isNotEmpty)
                  Wrap(
                    children: [
                      AscentButton.ghost(
                        key: const ValueKey('things_let_go_overdue'),
                        label: 'Let go',
                        compact: true,
                        onPressed: () => _letGo(view.movableOverdueTaskIds),
                      ),
                      AscentButton.ghost(
                        key: const ValueKey('things_move_overdue'),
                        label: 'Move all to today',
                        compact: true,
                        loading: _moving,
                        onPressed: () => _moveTasks(
                          view.movableOverdueTaskIds,
                          _today,
                          message: (n) =>
                              'Moved $n ${n == 1 ? 'thing' : 'things'} to today',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        // The rail shows the day each one was due, so it's clear how late.
        _rows(
          [
            for (final a in view.overdue)
              ThingEntry(a, a.scheduledTime ?? a.plannedDate),
          ],
          t,
          days: true,
        ),
      ],
      if (view.timed.isNotEmpty) _rows(view.timed, t),
      if (view.anytime.isNotEmpty) _rows(view.anytime, t, anyTime: true),
      if (pack != null) SliverToBoxAdapter(child: TripPacking(trip: pack)),
    ];
  }

  Widget _rows(
    List<DayEntry> entries,
    AscentTokens t, {
    bool anyTime = false,
    bool days = false,
  }) {
    // To-dos that belong to a plan made with Buddy get a ring, not a dot.
    final planned = ref.watch(buddyPlanTaskIdsProvider);
    return SliverList.builder(
      itemCount: entries.length,
      itemBuilder: (_, i) {
        final e = entries[i];
        final label = anyTime
            ? (i == 0 ? 'Any time' : '')
            : e.at == null
            ? ''
            : days
            ? _dueDay.format(e.at!)
            : _time.format(e.at!).toLowerCase();
        return switch (e) {
          NowEntry() => _NowLine(at: e.at!),
          ThingEntry(:final item) => _spot(
            item,
            _TimeRow(
              time: label,
              dot: t.action,
              plan: item.linkedTaskId == null
                  ? null
                  : planned[item.linkedTaskId],
              child: ThingsRow(
                key: ValueKey('things_item_${item.id}'),
                item: item,
                showTime: false,
              ),
            ),
          ),
          ReminderEntry(:final reminder) => _TimeRow(
            time: label,
            dot: t.warning,
            child: _ReminderRow(reminder: reminder),
          ),
          MedicineEntry() => _medicine(e, label, t),
        };
      },
    );
  }

  Widget _medicine(MedicineEntry e, String time, AscentTokens t) {
    final open = _openMedicine.contains(e.slot);
    final names = e.doses.map((d) => d.title).join(', ');
    return Column(
      children: [
        _TimeRow(
          time: time,
          dot: t.care,
          child: InkWell(
            key: ValueKey('things_medicine_${e.slot}'),
            onTap: () => context.push('/medicine'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Icon(AppIcons.medication, size: 20, color: t.care),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.doses.length == 1
                              ? e.doses.single.title
                              : 'Medicine · ${e.doses.length} doses',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.body.copyWith(
                            color: e.taken == e.doses.length
                                ? t.labelSecondary
                                : t.label,
                          ),
                        ),
                        Text(
                          e.doses.length == 1
                              ? (e.taken == 1 ? 'Taken' : 'Medicine')
                              : '${e.taken}/${e.doses.length} taken · $names',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.caption.copyWith(
                            color: t.labelTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // The arrow shows the doses here, to tick them in place.
                  AscentButton.icon(
                    key: ValueKey('things_doses_${e.slot}'),
                    icon: open
                        ? AppIcons.keyboardArrowUp
                        : AppIcons.keyboardArrowDown,
                    tooltip: open ? 'Hide doses' : 'Show doses',
                    onPressed: () => setState(
                      () => open
                          ? _openMedicine.remove(e.slot)
                          : _openMedicine.add(e.slot),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          for (final d in e.doses)
            _spot(
              d,
              _TimeRow(
                time: '',
                dot: Colors.transparent,
                child: ThingsRow(
                  key: ValueKey('things_item_${d.id}'),
                  item: d,
                  showTime: false,
                ),
              ),
            ),
      ],
    );
  }

  /// A trip in progress on this day, or (today) the next trip coming up.
  Widget? _tripLine(List<TripView> trips) {
    final t = context.tokens;
    String? text;
    String? id;
    for (final v in trips) {
      final s = v.trip.startDay, e = v.trip.endDay;
      if (s == null || v.trip.endedAt != null) continue;
      final start = _d0(s), end = _d0(e ?? s);
      if (!_day.isBefore(start) && !_day.isAfter(end)) {
        text =
            '${v.trip.name} · day ${_day.difference(start).inDays + 1}'
            '${e == null ? '' : ' of ${end.difference(start).inDays + 1}'}';
        id = v.trip.id;
        break;
      }
      final days = start.difference(_day).inDays;
      if (_same(_day, _today) && days > 0 && days <= 60) {
        text = '${v.trip.name} in $days ${days == 1 ? 'day' : 'days'}';
        id = v.trip.id;
      }
    }
    if (text == null) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: t.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: t.separator),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('things_trip'),
          onTap: () => context.push('/travel/trip?id=$id'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(AppIcons.flightTakeoff, size: 18, color: t.think),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ),
                  Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wrapup(List<TodayActivityItem> pending, AscentTokens t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: GlassSurface(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.nightlightRound, size: 16, color: t.action),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Evening wrap-up',
                  style: AscentTextStyles.label.copyWith(color: t.label),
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
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: 10),
          AscentButton.primary(
            key: const ValueKey('things_carry_over'),
            compact: true,
            expanded: true,
            label: 'Move to tomorrow',
            icon: AppIcons.nextPlan,
            loading: _moving,
            onPressed: () => _carryOverToTomorrow(pending),
          ),
          Center(
            child: AscentButton.ghost(
              key: const ValueKey('things_review_day'),
              label: 'Review your day',
              compact: true,
              onPressed: () => context.push('/review'),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Seven days you can tap; swipe for the next or previous week.
class _DayStrip extends StatelessWidget {
  const _DayStrip({
    required this.controller,
    required this.origin,
    required this.today,
    required this.selected,
    required this.onPick,
  });
  final PageController controller;
  final int origin;
  final DateTime today, selected;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final h = 64 + 10 * (MediaQuery.textScalerOf(context).scale(1) - 1);
    return SizedBox(
      height: h.clamp(64, 86),
      child: PageView.builder(
        key: const ValueKey('things_day_strip'),
        controller: controller,
        itemBuilder: (_, page) {
          final start = monday.add(Duration(days: (page - origin) * 7));
          return Consumer(
            builder: (context, ref, _) {
              final load =
                  ref.watch(weekLoadProvider(start)).value ??
                  const <String, int>{};
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: () {
                          final d = DateTime(
                            start.year,
                            start.month,
                            start.day + i,
                          );
                          final on = _same(d, selected);
                          final isToday = _same(d, today);
                          final open =
                              load[DateFormat('yyyy-MM-dd').format(d)] ?? 0;
                          final dots = loadDots(open);
                          return Semantics(
                            button: true,
                            selected: on,
                            label: [
                              DateFormat('EEEE d MMMM').format(d),
                              if (open > 0)
                                '$open ${open == 1 ? 'thing' : 'things'}',
                            ].join(', '),
                            excludeSemantics: true,
                            child: InkWell(
                              key: ValueKey(
                                'things_day_${DateFormat('yyyy-MM-dd').format(d)}',
                              ),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => onPick(d),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: on ? t.actionFill : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        DateFormat('EEE').format(d),
                                        style: AscentTextStyles.caption
                                            .copyWith(
                                              color: on
                                                  ? t.onAction
                                                  : isToday
                                                  ? t.action
                                                  : t.labelTertiary,
                                            ),
                                      ),
                                      Text(
                                        '${d.day}',
                                        style: AscentTextStyles.label.copyWith(
                                          color: on
                                              ? t.onAction
                                              : isToday
                                              ? t.action
                                              : t.label,
                                          fontWeight: on || isToday
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                      // How full the day is; space kept even
                                      // when empty so dates never jump.
                                      SizedBox(
                                        height: 6,
                                        child: Row(
                                          key: ValueKey(
                                            'things_day_dots_${DateFormat('yyyy-MM-dd').format(d)}_$dots',
                                          ),
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (var k = 0; k < dots; k++)
                                              Container(
                                                width: 4,
                                                height: 4,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 1,
                                                    ),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: on
                                                      ? t.onAction
                                                      : t.labelTertiary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }(),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// "4 left · 2 done", a thin bar, and the Someday pile on the right.
class _Progress extends StatelessWidget {
  const _Progress({
    required this.left,
    required this.done,
    required this.someday,
    required this.onSomeday,
  });
  final int left, done, someday;
  final VoidCallback onSomeday;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final total = left + done;
    return Padding(
      key: const ValueKey('things_progress'),
      padding: const EdgeInsets.fromLTRB(20, 2, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: total == 0
                            ? 'Nothing yet'
                            : left == 0
                            ? 'All done'
                            : '$left left',
                        style: AscentTextStyles.label.copyWith(color: t.label),
                      ),
                      if (done > 0)
                        TextSpan(
                          text: ' · $done done',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('things_someday'),
                label: someday == 0 ? 'Someday' : 'Someday $someday',
                icon: AppIcons.chevronRight,
                iconAtEnd: true,
                compact: true,
                onPressed: onSomeday,
              ),
            ],
          ),
          if (total > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: done / total,
                  minHeight: 4,
                  backgroundColor: t.separator,
                  color: left == 0 ? t.success : t.action,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A time on the left, a kind dot, then the row.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.time,
    required this.dot,
    required this.child,
    this.plan,
  });
  final String time;
  final Color dot;
  final Widget child;

  /// The Buddy plan this row is part of, if any: drawn as a ring.
  final String? plan;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: AscentTextStyles.caption.copyWith(
                color: t.labelTertiary,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (plan == null)
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
            )
          else
            Tooltip(
              message: 'Part of $plan',
              child: Container(
                key: const ValueKey('things_plan_mark'),
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.actionTint,
                  border: Border.all(color: dot, width: 2),
                ),
              ),
            ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow({required this.reminder});
  final Reminder reminder;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      key: ValueKey('things_reminder_${reminder.id}'),
      onTap: () => context.push('/reminders?reminder=${reminder.id}'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Icon(
                AppIcons.notificationsNone,
                size: 20,
                color: t.warning,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                reminder.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.body.copyWith(color: t.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NowLine extends StatelessWidget {
  const _NowLine({required this.at});
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('things_now_line'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          Text(
            'Now ${_time.format(at).toLowerCase()}',
            style: AscentTextStyles.caption.copyWith(
              color: t.danger,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1.5, color: t.danger)),
        ],
      ),
    );
  }
}

/// To-dos with no date: pick them up when you have a moment.
class SomedayScreen extends ConsumerStatefulWidget {
  const SomedayScreen({super.key, this.light});

  /// The item a tap elsewhere asked for; lit on arrival.
  final String? light;

  @override
  ConsumerState<SomedayScreen> createState() => _SomedayScreenState();
}

class _SomedayScreenState extends ConsumerState<SomedayScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _saving = false;
  late String? _lit = widget.light;
  bool _litBuilt = false;

  @override
  void initState() {
    super.initState();
    if (_lit != null) AscentSpotlight.reveal(_scroll, () => _litBuilt);
  }

  Widget _row(TodayActivityItem a) {
    final row = ThingsRow(key: ValueKey('things_item_${a.id}'), item: a);
    if (a.id != _lit) return row;
    _litBuilt = true;
    return AscentSpotlight(
      on: true,
      onDone: () => setState(() => _lit = null),
      child: row,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final title = _controller.text.trim();
    if (title.isEmpty || _saving) return;
    if (title.length > 300) {
      AscentSnackBar.error(context, message: 'Keep it under 300 characters.');
      return;
    }
    setState(() => _saving = true);
    final dao = ref.read(taskDaoProvider);
    try {
      final id = await dao.insertTask(TaskTableCompanion.insert(title: title));
      if (!mounted) return;
      AscentHaptics.lightImpact();
      _controller.clear();
      showUndoSnackbar(
        context,
        message: 'Added “$title” to Someday',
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
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(todayActivitiesProvider).value;
    final list = items == null ? null : anytimeThings(items);
    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Someday',
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            Expanded(
              child: list == null
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: ListSkeleton(),
                    )
                  : list.isEmpty
                  ? EmptyState(
                      icon: AppIcons.inbox,
                      title: 'Nothing waiting for someday',
                      subtitle:
                          'Keep things without a date here and pick them up when you have a moment.',
                      actionLabel: 'Add a thing',
                      onAction: _focus.requestFocus,
                    )
                  : ListView.builder(
                      key: const ValueKey('things_someday_list'),
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _row(list[i]),
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: AscentComposer(
                  key: const ValueKey('things_anytime_composer'),
                  controller: _controller,
                  focusNode: _focus,
                  hint: 'e.g. Read that article',
                  maxLines: 1,
                  submitOnEnter: true,
                  busy: _saving,
                  fieldKey: const ValueKey('things_anytime_field'),
                  sendKey: const ValueKey('things_anytime_send'),
                  sendTooltip: 'Add to Someday',
                  onSend: (_) => _add(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Daily routines and plans, in one place.
class RoutinesScreen extends ConsumerWidget {
  const RoutinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final items = ref.watch(todayActivitiesProvider).value ?? const [];
    final daily = dailyRoutines(items);
    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Routines and plans',
        backgroundColor: Colors.transparent,
        body: ListView(
          key: const ValueKey('things_routines'),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
          children: [
            if (daily.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Text(
                  'Every day · ${daily.length}',
                  style: AscentTextStyles.label.copyWith(color: t.label),
                ),
              ),
              for (final a in daily)
                ThingsRow(key: ValueKey('things_item_${a.id}'), item: a),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 16, 8, 0),
              child: HomePlansPreview(),
            ),
          ],
        ),
      ),
    );
  }
}

/// A day as a short message: ticks, times, then any-time things.
String thingsDayShareText(DateTime day, ThingsDay view) {
  String time(DateTime? at) =>
      at == null ? '' : '${_time.format(at).toLowerCase()} ';
  String line(DayEntry e) => switch (e) {
    ThingEntry(:final item) =>
      '${item.status == TodayActivityStatus.done ? '✓' : '○'} '
          '${time(e.at)}${item.title}'
          '${(item.targetMinutes ?? 0) > 0 ? ' · ${item.targetMinutes} min' : ''}',
    MedicineEntry() =>
      '💊 ${time(e.at)}${e.doses.map((d) => d.title).join(', ')} '
          '(${e.taken}/${e.doses.length})',
    ReminderEntry(:final reminder) => '🔔 ${time(e.at)}${reminder.title}',
    NowEntry() => '',
  };
  final b = StringBuffer(
    '📋 ${DateFormat('EEE d MMM').format(day)} · '
    '${view.left} left, ${view.done} done\n\n',
  );
  for (final a in view.overdue) {
    b.writeln('⚠ ${a.title} (overdue)');
  }
  for (final e in [...view.timed, ...view.anytime]) {
    final l = line(e);
    if (l.isNotEmpty) b.writeln(l);
  }
  b.write('\n— shared from Ascent');
  return b.toString();
}
