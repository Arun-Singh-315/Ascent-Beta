import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_plan.dart';
import '../../core/buddy/buddy_plans.dart';
import '../../core/buddy/plan_book.dart';
import '../../core/buddy/plan_days.dart';
import '../../core/database/app_database.dart';
import '../../core/planning/auto_scheduler.dart';
import '../../core/planning/day_balance.dart';
import '../../core/planning/day_planner_provider.dart';
import '../../core/planning/day_scheduler.dart';
import '../../core/planning/meal_plan_engine.dart';
import '../../core/planning/planner_models.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/plan_collection_service.dart';
import '../../core/services/quick_add_parser.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_tick.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/voice_mic_button.dart';
import '../plans/planning_providers.dart';
import '../plans/widgets/plan_collection_detail.dart';
import '../planning/sheets/block_inspector_sheet.dart';
import '../planning/sheets/shape_day_sheet.dart';
import '../planning/widgets/charts/planner_hero_header.dart';
import '../planning/widgets/day_lens_view.dart';
import '../planning/widgets/meals_lens_view.dart';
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

enum _PlannerLens { day, meals, tracks }

/// Unified flagship Planning Hub:
/// - Edge-to-edge Harbor Navy Hero with live Day Horizon Bar & 7-day Sparkline
/// - Three cohesive lenses: **Day** (timeline + ring + energy curve + fuel bar),
///   **Meals** (synced straight to **Ascent Nourish** + grocery list), and
///   **Tracks** (all Buddy plans + repeating tracks with Pause / Resume / Stop / Undo)
/// - Thumb-zone Floating Pill Quick-Add dock with Voice dictation
/// - `Shape your day` (`⚙`) customization & `Running late` smart shift recovery.
class YourPlansScreen extends ConsumerStatefulWidget {
  const YourPlansScreen({super.key, this.clock});

  /// For tests; the real time otherwise.
  final DateTime? clock;

  @override
  ConsumerState<YourPlansScreen> createState() => _YourPlansScreenState();
}

class _YourPlansScreenState extends ConsumerState<YourPlansScreen>
    with ComposerVoiceMixin {
  static const _page = 40;
  int _limit = _page;
  final _search = TextEditingController();
  final _dockCtrl = TextEditingController();
  final _dockFocus = FocusNode();
  String _query = '';
  bool _showSearch = false;
  bool _showWeek = false;
  _PlannerLens _lens = _PlannerLens.day;
  int? _pendingSlotMinute;

  late DateTime _selectedDay = normalizePlannerDay(
    widget.clock ?? DateTime.now(),
  );

  /// Kept while a longer list loads, so the page never blinks.
  List<LivePlan>? _last;

  String _dayDockDraft = '';
  String _mealDockDraft = '';

  static const _dockDayDraftKey = 'ascent_planner_dock_day_v1';
  static const _dockMealDraftKey = 'ascent_planner_dock_meal_v1';

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _dayDockDraft = prefs.getString(_dockDayDraftKey) ?? '';
    _mealDockDraft = prefs.getString(_dockMealDraftKey) ?? '';
    if (_dayDockDraft.isNotEmpty) _dockCtrl.text = _dayDockDraft;
    _dockCtrl.addListener(_syncDockDraft);
  }

  void _syncDockDraft() {
    final prefs = ref.read(sharedPreferencesProvider);
    if (_lens == _PlannerLens.meals) {
      _mealDockDraft = _dockCtrl.text;
      prefs.setString(_dockMealDraftKey, _mealDockDraft).ignore();
    } else if (_lens == _PlannerLens.day) {
      _dayDockDraft = _dockCtrl.text;
      prefs.setString(_dockDayDraftKey, _dayDockDraft).ignore();
    }
  }

  void _switchLens(_PlannerLens next) {
    if (next == _lens) return;
    _lens = next;
    final restored = next == _PlannerLens.meals
        ? _mealDockDraft
        : next == _PlannerLens.day
        ? _dayDockDraft
        : '';
    _dockCtrl.value = TextEditingValue(
      text: restored,
      selection: TextSelection.collapsed(offset: restored.length),
    );
  }

  @override
  void dispose() {
    _dockCtrl.removeListener(_syncDockDraft);
    _search.dispose();
    _dockCtrl.dispose();
    _dockFocus.dispose();
    super.dispose();
  }

  void _plan() => context.push(planPadRoute);

  bool _matches(String title, String extra) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) || extra.toLowerCase().contains(q);
  }

  Future<void> _openMoreMenu(DayPlannerSnapshot? snap) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Planning actions',
      actions: [
        const AscentAction(
          'today',
          'Jump to today',
          AppIcons.today,
          quick: true,
        ),
        const AscentAction(
          'search',
          'Search plans & tracks',
          AppIcons.search,
          quick: true,
        ),
        const AscentAction(
          'pad',
          'Write multi-step plan',
          AppIcons.editNote,
          quick: true,
        ),
        const AscentAction(
          'templates',
          'Templates & repeating tracks',
          AppIcons.eventRepeat,
        ),
        if (snap != null &&
            snap.schedule.busyBlocks.any((b) => b.taskId != null)) ...[
          const AscentAction(
            'shift15',
            'Running late · shift +15 min',
            AppIcons.schedule,
          ),
          const AscentAction(
            'shift30',
            'Running late · shift +30 min',
            AppIcons.schedule,
          ),
          const AscentAction(
            'shift60',
            'Running late · shift +1 hour',
            AppIcons.schedule,
          ),
          const AscentAction(
            'recovery',
            'Light / Recovery day · move open to tomorrow',
            AppIcons.nightlight,
          ),
        ],
      ],
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'today':
        setState(
          () => _selectedDay = normalizePlannerDay(
            widget.clock ?? DateTime.now(),
          ),
        );
      case 'search':
        setState(() {
          _showSearch = !_showSearch;
          if (!_showSearch) {
            _search.clear();
            _query = '';
          }
        });
      case 'pad':
        _plan();
      case 'templates':
        context.push('/plans');
      case 'shift15':
        await _shiftDay(snap!, 15);
      case 'shift30':
        await _shiftDay(snap!, 30);
      case 'shift60':
        await _shiftDay(snap!, 60);
      case 'recovery':
        await _recoveryDay(snap!);
    }
  }

  /// Calm 1-tap sick / emergency recovery mode: pushes non-essential open
  /// tasks on this day to tomorrow while keeping Care doses & Meals untouched.
  Future<void> _recoveryDay(DayPlannerSnapshot snap) async {
    final openTasks = snap.schedule.busyBlocks
        .where((b) => b.kind == BusyKind.task && b.taskId != null)
        .toList();
    if (openTasks.isEmpty) {
      AscentSnackBar.show(context, message: 'No open tasks left to move.');
      return;
    }
    final db = ref.read(databaseProvider);
    final prev = <int, DateTime?>{};
    for (final b in openTasks) {
      final id = b.taskId!;
      final row = await (db.select(
        db.taskTable,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) continue;
      prev[id] = row.plannedDate;
      final pd = row.plannedDate ?? b.start;
      final nextAt = DateTime(
        pd.year,
        pd.month,
        pd.day + 1,
        pd.hour,
        pd.minute,
      );
      await (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
        TaskTableCompanion(plannedDate: Value(nextAt)),
      );
    }
    AscentHaptics.lightImpact();
    if (!mounted || prev.isEmpty) return;
    AscentSnackBar.undo(
      context,
      message:
          'Recovery mode · moved ${prev.length} task${prev.length == 1 ? '' : 's'} to tomorrow',
      onUndo: () async {
        for (final entry in prev.entries) {
          await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
              .write(TaskTableCompanion(plannedDate: Value(entry.value)));
        }
      },
    );
  }

  Future<void> _shiftDay(DayPlannerSnapshot snap, int minutes) async {
    final now = widget.clock ?? DateTime.now();
    final isToday =
        snap.day.year == now.year &&
        snap.day.month == now.month &&
        snap.day.day == now.day;
    final from = isToday ? now : snap.day;
    final moves = computeSmartShift(
      blocks: snap.schedule.busyBlocks,
      shiftMinutes: minutes,
      fromTime: from,
      bufferMinutes: snap.prefs.bufferMinutes,
    );
    if (moves.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'No movable open blocks left to shift.',
        icon: AppIcons.infoOutline,
      );
      return;
    }
    final db = ref.read(databaseProvider);
    final prev = <int, DateTime?>{};
    for (final entry in moves.entries) {
      final row = await (db.select(
        db.taskTable,
      )..where((t) => t.id.equals(entry.key))).getSingleOrNull();
      if (row == null) continue;
      prev[entry.key] = row.plannedDate;
      await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
          .write(TaskTableCompanion(plannedDate: Value(entry.value)));
    }
    AscentHaptics.lightImpact();
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message:
          'Shifted ${prev.length} block${prev.length == 1 ? '' : 's'} by +${minutes}m',
      onUndo: () async {
        for (final entry in prev.entries) {
          await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
              .write(TaskTableCompanion(plannedDate: Value(entry.value)));
        }
      },
    );
  }

  Future<void> _submitDock(DayPlannerSnapshot? snap) async {
    final raw = _dockCtrl.text.trim();
    if (raw.isEmpty) {
      if (_lens == _PlannerLens.tracks) _plan();
      return;
    }
    final now = widget.clock ?? DateTime.now();

    if (_lens == _PlannerLens.meals) {
      final dateKey = plannerDateKey(_selectedDay);
      final parsed = parseQuickAdd(raw, now, ignore: const {QuickAddField.day});
      final cleanTitle = parsed.title.trim().isEmpty
          ? raw
          : parsed.title.trim();
      final title = cleanTitle[0].toUpperCase() + cleanTitle.substring(1);
      final min = parsed.hour != null
          ? parsed.hour! * 60 + (parsed.minute ?? 0)
          : _pendingSlotMinute;
      final kind = min == null
          ? MealSlotKind.lunch
          : min < 11 * 60
          ? MealSlotKind.breakfast
          : min < 15 * 60 + 30
          ? MealSlotKind.lunch
          : min < 18 * 60 + 30
          ? MealSlotKind.snack
          : MealSlotKind.dinner;
      final existing = ref
          .read(mealPlanDayProvider(dateKey))
          .firstWhere((m) => m.kind == kind);
      final mealNotifier = ref.read(mealPlanDayProvider(dateKey).notifier);
      await mealNotifier.updateSlot(
        existing.copyWith(
          title: title,
          category: guessNourishCategory(title),
          minuteOfDay: min ?? existing.effectiveMinute,
          enabled: true,
        ),
      );
      _dockCtrl.clear();
      _mealDockDraft = '';
      ref.read(sharedPreferencesProvider).remove(_dockMealDraftKey).ignore();
      setState(() => _pendingSlotMinute = null);
      AscentHaptics.lightImpact();
      if (mounted) {
        AscentSnackBar.undo(
          context,
          message: existing.isPlanned
              ? 'Replaced ${kind.label} with $title'
              : 'Planned $title for ${kind.label}',
          onUndo: () => mealNotifier.updateSlot(existing),
        );
      }
      return;
    }

    final parsed = parseQuickAdd(raw, now, ignore: const {QuickAddField.day});
    final cleanTitle = parsed.title.trim().isEmpty ? raw : parsed.title.trim();
    final title = cleanTitle[0].toUpperCase() + cleanTitle.substring(1);
    final dur = parsed.durationMinutes ?? 30;
    int startMin;
    if (parsed.hour != null) {
      startMin = parsed.hour! * 60 + (parsed.minute ?? 0);
    } else if (_pendingSlotMinute != null) {
      startMin = _pendingSlotMinute!;
    } else if (snap != null) {
      final isToday =
          _selectedDay.year == now.year &&
          _selectedDay.month == now.month &&
          _selectedDay.day == now.day;
      final slot = suggestBestSlot(
        durationMinutes: dur,
        busyBlocks: snap.schedule.busyBlocks,
        meals: snap.meals,
        prefs: snap.prefs,
        earliestMinute: isToday ? (now.hour * 60 + now.minute + 10) : 0,
        preferHighEnergy: dur >= 40,
      );
      startMin = slot?.startMinute ?? snap.prefs.wakeMinute + 60;
    } else {
      startMin = 9 * 60;
    }
    final at = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      startMin ~/ 60,
      startMin % 60,
    );
    final db = ref.read(databaseProvider);
    final id = await db
        .into(db.taskTable)
        .insert(
          TaskTableCompanion.insert(
            title: title,
            plannedDate: Value(at),
            estimatedMinutes: Value(dur),
          ),
        );
    _dockCtrl.clear();
    setState(() => _pendingSlotMinute = null);
    AscentHaptics.lightImpact();
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Slotted $title at ${formatMinuteOfDay(startMin)}',
      onUndo: () async {
        await (db.delete(db.taskTable)..where((t) => t.id.equals(id))).go();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final now = widget.clock ?? DateTime.now();
    final snapAsync = ref.watch(dayPlannerSnapshotProvider(_selectedDay));
    final snap = snapAsync.value;
    final weekBars =
        ref.watch(weekLoadProvider(_selectedDay)).value ?? const [];
    final prefs = ref.watch(plannerPrefsProvider);

    final fallbackBalance = DayBalanceSummary.compute(
      day: _selectedDay,
      blocks: const [],
      meals: const [],
      prefs: prefs,
    );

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
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              title,
              style: AscentTextStyles.eyebrow.copyWith(
                color: t.labelTertiary,
                letterSpacing: 0.8,
              ),
            ),
          ),
          GroupedList(rows: rows),
        ],
      ),
    );

    final Widget? draftRow = ref.watch(planDraftProvider) == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 14),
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

    HeroSpotlight? spotlight;
    if (snap != null) {
      final taskBlocks =
          snap.schedule.busyBlocks
              .where((b) => b.kind == BusyKind.task && b.taskId != null)
              .toList()
            ..sort((a, b) => a.start.compareTo(b.start));
      final activeBlock = taskBlocks.where(
        (b) => !b.start.isAfter(now) && b.end.isAfter(now),
      );
      final nextBlock = taskBlocks.where((b) => b.start.isAfter(now));
      final pick = activeBlock.isNotEmpty
          ? (activeBlock.first, true)
          : nextBlock.isNotEmpty
          ? (nextBlock.first, false)
          : taskBlocks.isNotEmpty
          ? (taskBlocks.first, false)
          : null;
      if (pick != null) {
        final (b, isNow) = pick;
        final dur = b.minutes;
        final isTimed = dur >= 40;
        final startMin = b.start.hour * 60 + b.start.minute;
        final endMin = b.end.hour * 60 + b.end.minute;
        spotlight = HeroSpotlight(
          eyebrow: isNow ? 'NOW' : 'NEXT UP',
          title: b.title,
          subtitle:
              '${formatMinuteOfDay(startMin)} – ${formatMinuteOfDay(endMin)} · ${isTimed ? 'Focus block' : 'To-do'}',
          actionLabel: isTimed ? formatDurationCompact(dur) : 'Done',
          isTimed: isTimed,
          onTap: () => showBlockInspectorSheet(
            context,
            taskId: b.taskId!,
            initialTitle: b.title,
            initialStart: b.start,
            initialMinutes: dur,
            isFocusBlock: isTimed,
          ),
          onAction: () async {
            if (isTimed) {
              context.push('/focus?taskId=${b.taskId}');
            } else {
              final dao = ref.read(taskDaoProvider);
              final undo = await dao.completeWithUndo(b.taskId!);
              if (!context.mounted || undo == null) return;
              AscentSnackBar.undo(
                context,
                message: 'Completed ${b.title}',
                onUndo: () => dao.undoCompletion(undo),
              );
            }
          },
        );
      }
    }

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? CalmBluePalette.thingsDark
                : CalmBluePalette.thingsLight,
          ),
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Column(
                children: [
                  PlannerHeroHeader(
                    selectedDay: _selectedDay,
                    now: now,
                    prefs: snap?.prefs ?? prefs,
                    balance: snap?.balance ?? fallbackBalance,
                    weekBars: weekBars,
                    showWeek: _showWeek,
                    spotlight: spotlight,
                    onToggleWeek: (v) => setState(() => _showWeek = v),
                    onPrevDay: () => setState(
                      () => _selectedDay = _selectedDay.subtract(
                        const Duration(days: 1),
                      ),
                    ),
                    onNextDay: () => setState(
                      () => _selectedDay = _selectedDay.add(
                        const Duration(days: 1),
                      ),
                    ),
                    onSelectDay: (d) =>
                        setState(() => _selectedDay = normalizePlannerDay(d)),
                    onOpenShapeDay: () => showShapeDaySheet(context),
                    onOpenMore: () => _openMoreMenu(snap),
                    onBack: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/home');
                      }
                    },
                  ),
                  Expanded(
                    child: ListView(
                      key: const ValueKey('your_plans'),
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        116 + safeBottom,
                      ),
                      children: [
                        if (_showSearch) ...[
                          AppTextField(
                            key: const ValueKey('plans_search'),
                            controller: _search,
                            hintText: 'Search plans & tracks…',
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
                          const SizedBox(height: 10),
                        ],

                        _CrispLensSwitcher(
                          key: const ValueKey('planner_lens_switcher'),
                          selected: _lens,
                          onChanged: (v) {
                            AscentHaptics.selectionClick();
                            setState(() {
                              _switchLens(v);
                              _pendingSlotMinute = null;
                            });
                          },
                        ),
                        const SizedBox(height: 12),

                        if (_lens == _PlannerLens.day)
                          if (snap == null)
                            const ListSkeleton()
                          else
                            DayLensView(
                              snapshot: snap,
                              now: now,
                              onJumpMeals: () => setState(
                                () => _switchLens(_PlannerLens.meals),
                              ),
                              onSlotAtMinute: (m) {
                                setState(() => _pendingSlotMinute = m);
                                _dockFocus.requestFocus();
                              },
                            )
                        else if (_lens == _PlannerLens.meals)
                          if (snap == null)
                            const ListSkeleton()
                          else
                            MealsLensView(snapshot: snap)
                        else ...[
                          ?draftRow,
                          Row(
                            children: [
                              Expanded(
                                child: AscentButton.tonal(
                                  key: const ValueKey('plans_new'),
                                  icon: AppIcons.add,
                                  label: 'Multi-step',
                                  onPressed: _plan,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: AscentButton.ghost(
                                  key: const ValueKey('plans_templates'),
                                  icon: AppIcons.eventRepeat,
                                  label: 'Templates',
                                  onPressed: () => context.push('/plans'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (totalUnfiltered == 0 && rawPlans == null)
                            const ListSkeleton()
                          else if (totalUnfiltered == 0)
                            EmptyState(
                              icon: AppIcons.eventNote,
                              title: 'Your plans will live here',
                              subtitle:
                                  'Create a focused day, a multi-day sprint, or a repeating track. '
                                  'Pause, adjust and look back anytime.',
                              actionLabel: 'Write a plan',
                              onAction: _plan,
                            )
                          else if (!hasAnyFiltered)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Text(
                                  'No plans match “${_query.trim()}”.',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            if (runningRows.isNotEmpty) ...[
                              for (final c in planClashes(
                                (shelves[PlanShelf.now] ?? const <LivePlan>[])
                                    .where((p) => p.isActive)
                                    .toList(),
                                now,
                              ))
                                _Clash(clash: c, now: now),
                              shelf('RUNNING', runningRows),
                            ],
                            if (upcomingRows.isNotEmpty)
                              shelf('COMING UP', upcomingRows),
                            if (pausedRows.isNotEmpty)
                              shelf(
                                pausedRows.length == 1
                                    ? 'PAUSED'
                                    : 'PAUSED · ${pausedRows.length}',
                                pausedRows,
                              ),
                            if (pastRows.isNotEmpty)
                              shelf(
                                pastRows.length == 1
                                    ? 'PAST & ARCHIVED'
                                    : 'PAST & ARCHIVED · ${pastRows.length}',
                                pastRows,
                              ),
                            if ((rawPlans?.length ?? 0) >= _limit)
                              Center(
                                child: AscentButton.ghost(
                                  key: const ValueKey('plans_earlier'),
                                  compact: true,
                                  label: 'Show earlier plans',
                                  onPressed: () =>
                                      setState(() => _limit += _page),
                                ),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),

              // Floating Glass Pill Quick-Add Dock with clean fade apron so
              // scrolled cards never peek underneath the bottom edge.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        (dark ? t.canvas : CalmBluePalette.thingsLight.last)
                            .withValues(alpha: 0.0),
                        (dark ? t.canvas : CalmBluePalette.thingsLight.last)
                            .withValues(alpha: 0.94),
                        (dark ? t.canvas : CalmBluePalette.thingsLight.last),
                      ],
                      stops: const [0.0, 0.35, 1.0],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      12,
                      14,
                      10 + (bottomInset > 0 ? 0 : safeBottom),
                    ),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                      decoration: BoxDecoration(
                        color: dark ? t.raised : t.surface,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: _pendingSlotMinute != null
                              ? t.action
                              : dark
                              ? t.separator
                              : CalmBluePalette.homeCardEdge,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: CalmBluePalette.summaryShadow.withValues(
                              alpha: dark ? 0.45 : 0.14,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('planner_dock_input'),
                              controller: _dockCtrl,
                              focusNode: _dockFocus,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.send,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.label,
                                fontSize: 14.5,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                fillColor: Colors.transparent,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                hintText: _pendingSlotMinute != null
                                    ? 'Add at ${formatMinuteOfDay(_pendingSlotMinute!)}…'
                                    : _lens == _PlannerLens.meals
                                    ? 'Add meal (e.g. Oats at 8 am)…'
                                    : _lens == _PlannerLens.tracks
                                    ? 'Quick task or tap + above…'
                                    : 'Add block (e.g. Walk 30m at 6 pm)…',
                                hintStyle: AscentTextStyles.meta.copyWith(
                                  color: t.labelTertiary,
                                ),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _submitDock(snap),
                            ),
                          ),
                          VoiceMicButton(
                            key: const ValueKey('planner_dock_mic'),
                            controller: _dockCtrl,
                            tooltip: 'Speak to add',
                          ),
                          const SizedBox(width: 2),
                          Semantics(
                            button: true,
                            label: 'Add to plan',
                            child: InkWell(
                              key: const ValueKey('planner_dock_send'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _submitDock(snap),
                              child: Container(
                                width: 40,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: t.actionFill,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  AppIcons.arrowUpward,
                                  size: 19,
                                  color: t.onAction,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crisp high-contrast lens switcher (`Day | Meals | Tracks`) designed to stay
/// razor sharp in both light and dark mode (zero muddy grey active pill).
class _CrispLensSwitcher extends StatelessWidget {
  const _CrispLensSwitcher({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final _PlannerLens selected;
  final ValueChanged<_PlannerLens> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final trackBg = dark ? t.recessed : t.recessed.withValues(alpha: 0.85);

    Widget pill(_PlannerLens lens, String label) {
      final active = lens == selected;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () => onChanged(lens),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 36),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? (dark ? t.actionFill : t.surface)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              border: active && !dark
                  ? Border.all(
                      color: CalmBluePalette.homeCardEdge.withValues(
                        alpha: 0.8,
                      ),
                    )
                  : null,
              boxShadow: active && !dark
                  ? [
                      BoxShadow(
                        color: CalmBluePalette.cardShadow.withValues(
                          alpha: 0.08,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 1.5),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: active
                    ? (dark ? t.onAction : t.label)
                    : t.labelSecondary,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: t.separator.withValues(alpha: dark ? 0.9 : 0.6),
        ),
      ),
      child: Row(
        children: [
          pill(_PlannerLens.day, 'Day'),
          pill(_PlannerLens.meals, 'Meals'),
          pill(_PlannerLens.tracks, 'Tracks'),
        ],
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
