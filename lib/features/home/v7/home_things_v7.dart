import '../../../shared/widgets/selection_tick.dart';
import '../../../shared/widgets/ascent_tick.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../core/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import '../widgets/routine_suggestion_row.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/undo_snackbar.dart';
import '../model/home_things.dart';
import '../../../shared/widgets/ascent_throwable.dart';
import '../../../core/actions/thing_action.dart';
import '../../today/call_flow.dart';
import '../widgets/activity_actions.dart';
import '../widgets/activity_throw.dart';
import '../widgets/activity_composer.dart';
import 'home_empty.dart';
import 'home_region.dart';

/// Home's Things: today in at most four rows, then one folded "3 from
/// earlier days" line that opens the leftovers on a tap (newest first), a
/// "See all" into Things, and a quick add. Hold a row to throw it to an
/// action, or let go to select several and finish, move, combine or delete
/// them together.
class HomeThingsSection extends ConsumerStatefulWidget {
  const HomeThingsSection({super.key});

  @override
  ConsumerState<HomeThingsSection> createState() => _HomeThingsSectionState();
}

class _HomeThingsSectionState extends ConsumerState<HomeThingsSection> {
  bool _selecting = false;

  /// The "from earlier days" fold is open.
  bool _earlier = false;
  final _picked = <String>{};

  /// Long-press starts selecting with that row picked.
  void _startSelect(TodayActivityItem a) {
    AscentHaptics.selectionClick();
    setState(() {
      _selecting = true;
      _picked
        ..clear()
        ..add(a.id);
    });
  }

  void _pick(TodayActivityItem a) {
    AscentHaptics.selectionClick();
    setState(
      () => _picked.contains(a.id) ? _picked.remove(a.id) : _picked.add(a.id),
    );
  }

  List<TodayActivityItem> _pickedItems(List<TodayActivityItem> all) => [
    for (final a in all)
      if (_picked.contains(a.id)) a,
  ];

  Future<void> _completePicked(List<TodayActivityItem> items) async {
    final dao = ref.read(taskDaoProvider);
    final undos = [];
    for (final a in items) {
      if (a.linkedTaskId == null ||
          a.isLockedUntilScheduled ||
          a.status == TodayActivityStatus.done) {
        continue;
      }
      final u = await dao.completeWithUndo(a.linkedTaskId!);
      if (u != null) undos.add(u);
    }
    if (!mounted) return;
    _finishSelection();
    if (undos.isEmpty) {
      AscentSnackBar.show(context, message: 'Nothing could be completed.');
      return;
    }
    showUndoSnackbar(
      context,
      message: '${undos.length} ${undos.length == 1 ? 'thing' : 'things'} done',
      onUndo: () async {
        for (final u in undos.reversed) {
          await dao.undoCompletion(u);
        }
      },
    );
  }

  Future<void> _movePicked(List<TodayActivityItem> items) async {
    final dao = ref.read(taskDaoProvider);
    final now = DateTime.now();
    final moved = await dao.moveManyToDay([
      for (final a in items)
        if (a.linkedTaskId != null && !a.isDailyStanding) a.linkedTaskId!,
    ], DateTime(now.year, now.month, now.day + 1));
    if (!mounted) return;
    _finishSelection();
    if (moved.isEmpty) {
      AscentSnackBar.show(context, message: 'Nothing could be moved.');
      return;
    }
    showUndoSnackbar(
      context,
      message:
          'Moved ${moved.length} ${moved.length == 1 ? 'thing' : 'things'} to tomorrow',
      onUndo: () => dao.restorePlannedDays(moved),
    );
  }

  Future<void> _deletePicked(List<TodayActivityItem> items) async {
    AscentHaptics.mediumImpact();
    final container = ProviderScope.containerOf(context, listen: false);
    final dao = ref.read(taskDaoProvider);
    for (final a in items) {
      await deleteTodayActivity(container, a);
    }
    if (!mounted) return;
    _finishSelection();
    showUndoSnackbar(
      context,
      message:
          'Deleted ${items.length} ${items.length == 1 ? 'thing' : 'things'}',
      onUndo: () async {
        for (final a in items) {
          if (a.linkedTaskId != null) {
            await dao.restoreDeletedTask(a.linkedTaskId!);
          }
          await container
              .read(dismissedTodayActivityIdsProvider.notifier)
              .unDismissActivityId(a.id);
        }
      },
    );
  }

  /// Merges the picked things into the first one: the others become its
  /// steps ("☐ Call mom" lines in its notes) and are removed. Undo puts
  /// everything back.
  Future<void> _combinePicked(List<TodayActivityItem> items) async {
    final dao = ref.read(taskDaoProvider);
    final tasks = [
      for (final a in items)
        if (a.linkedTaskId != null) a.linkedTaskId!,
    ];
    if (tasks.length < 2) {
      AscentSnackBar.show(context, message: 'Pick two or more to combine.');
      return;
    }
    final keep = await dao.getTaskById(tasks.first);
    if (keep == null) return;
    final others = <Task>[];
    for (final id in tasks.skip(1)) {
      final t = await dao.getTaskById(id);
      if (t != null) others.add(t);
    }
    final before = keep.notes;
    final steps = [for (final o in others) '☐ ${o.title}'].join('\n');
    await dao.updateTask(
      TaskTableCompanion(
        id: Value(keep.id),
        notes: Value(
          (before ?? '').trim().isEmpty ? steps : '${before!.trim()}\n$steps',
        ),
        updatedAt: Value(DateTime.now()),
      ),
    );
    for (final o in others) {
      await dao.deleteTask(o.id, bypassProtection: true);
    }
    if (!mounted) return;
    _finishSelection();
    showUndoSnackbar(
      context,
      message: 'Combined into “${keep.title}”',
      onUndo: () async {
        await dao.updateTask(
          TaskTableCompanion(
            id: Value(keep.id),
            notes: Value(before),
            updatedAt: Value(DateTime.now()),
          ),
        );
        for (final o in others) {
          await dao.restoreDeletedTask(o.id);
        }
      },
    );
  }

  void _finishSelection() => setState(() {
    _selecting = false;
    _picked.clear();
  });

  Future<void> _moveOverdue(HomeThingsToday t) async {
    final dao = ref.read(taskDaoProvider);
    final now = DateTime.now();
    final moved = await dao.moveManyToDay(
      t.movableOverdue,
      DateTime(now.year, now.month, now.day),
    );
    if (!mounted || moved.isEmpty) return;
    showUndoSnackbar(
      context,
      message:
          'Moved ${moved.length} ${moved.length == 1 ? 'thing' : 'things'} to today',
      onUndo: () => dao.restorePlannedDays(moved),
    );
  }

  /// How many rows Home shows before "See all".
  static const _cap = 4;

  static const _starters = ['Drink water at 11', 'Read 20 min', 'Call mom'];

  /// A starter becomes a real to-do for today, with Undo.
  Future<void> _addStarter(String title) async {
    AscentHaptics.lightImpact();
    final dao = ref.read(taskDaoProvider);
    final now = DateTime.now();
    final id = await dao.insertTask(
      TaskTableCompanion.insert(
        title: title,
        plannedDate: Value(DateTime(now.year, now.month, now.day)),
      ),
    );
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Added: $title',
      onUndo: () => dao.deleteTask(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.things)) {
      return const SizedBox.shrink();
    }
    final tk = context.tokens;
    final items = ref.watch(todayActivitiesProvider).value ?? const [];
    final today = buildHomeThingsToday(items);
    // Today first; what is left from earlier days stays folded in one line.
    final left = today.left;
    final shown = left.take(_cap).toList();
    final more = left.length - shown.length;
    final old = [...today.overdue]
      ..sort(
        (a, b) => (b.plannedDate ?? DateTime(0)).compareTo(
          a.plannedDate ?? DateTime(0),
        ),
      );
    final oldShown = _earlier
        ? old.take(_cap).toList()
        : const <TodayActivityItem>[];
    final picked = _pickedItems([...shown, ...oldShown]);

    final Widget body;
    if (left.isEmpty) {
      final allDone = today.total > 0;
      body = allDone
          ? HomeEmpty(
              key: const ValueKey('home_things_all_done'),
              glyph: AscentGlyph.check,
              color: tk.success,
              title: 'All done for today',
              message: 'Nice work. Add more below, or enjoy the rest of it.',
            )
          : HomeEmpty(
              key: const ValueKey('home_things_empty'),
              glyph: AscentGlyph.things,
              color: tk.action,
              title: 'Your day is wide open',
              message: 'Add what you want to get done. Tap one to try:',
              starters: [
                for (final s in _starters)
                  (label: s, onTap: () => _addStarter(s)),
              ],
            );
    } else {
      body = Column(
        key: const ValueKey('home_things_list'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in shown) _row(a),
          if (more > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: AscentSmallButton.ghost(
                key: const ValueKey('home_things_more'),
                label: '$more more',
                onPressed: () => context.open('/things'),
              ),
            ),
        ],
      );
    }

    return HomeRegion(
      key: const ValueKey('home_things_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.things,
            title: 'Today',
            trailing: _selecting
                ? AscentSmallButton.ghost(
                    key: const ValueKey('home_things_select_cancel'),
                    label: 'Cancel',
                    onPressed: _finishSelection,
                  )
                : AscentSmallButton.ghost(
                    key: const ValueKey('home_things_see_all'),
                    label: 'See all',
                    onPressed: () => context.open('/things'),
                  ),
          ),
          const SizedBox(height: 6),
          body,
          if (old.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: _earlier
                          ? 'Hide the ${old.length} from earlier days'
                          : 'Show the ${old.length} from earlier days',
                      excludeSemantics: true,
                      child: InkWell(
                        key: const ValueKey('home_things_overdue'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _earlier = !_earlier),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${old.length} from earlier days',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: tk.labelSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                _earlier
                                    ? AppIcons.expandLess
                                    : AppIcons.expandMore,
                                size: 18,
                                color: tk.labelTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (today.movableOverdue.isNotEmpty && !_selecting)
                    AscentSmallButton.ghost(
                      key: const ValueKey('home_things_move_overdue'),
                      label: 'Move to today',
                      onPressed: () => _moveOverdue(today),
                    ),
                ],
              ),
            ),
            if (_earlier) ...[
              for (final a in oldShown) _row(a),
              if (old.length > oldShown.length)
                Align(
                  alignment: Alignment.centerLeft,
                  child: AscentSmallButton.ghost(
                    key: const ValueKey('home_things_earlier_more'),
                    label: '${old.length - oldShown.length} more in Things',
                    onPressed: () => context.open('/things'),
                  ),
                ),
            ],
          ],
          if (_selecting)
            Container(
              key: const ValueKey('home_things_select_bar'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border.all(color: tk.separator),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${picked.length} selected',
                      style: AscentTextStyles.label.copyWith(
                        color: tk.labelSecondary,
                      ),
                    ),
                  ),
                  AscentSmallButton.filled(
                    label: 'Done',
                    onPressed: picked.isEmpty
                        ? null
                        : () => _completePicked(picked),
                  ),
                  const SizedBox(width: 6),
                  if (picked.length >= 2) ...[
                    AscentSmallButton(
                      key: const ValueKey('home_things_combine'),
                      label: 'Combine',
                      semanticLabel: 'Combine into one',
                      onPressed: () => _combinePicked(picked),
                    ),
                    const SizedBox(width: 6),
                  ],
                  AscentSmallButton(
                    label: 'Tomorrow',
                    semanticLabel: 'Move to tomorrow',
                    onPressed: picked.isEmpty
                        ? null
                        : () => _movePicked(picked),
                  ),
                  const SizedBox(width: 6),
                  AscentSmallButton(
                    label: 'Delete',
                    color: tk.danger,
                    onPressed: picked.isEmpty
                        ? null
                        : () => _deletePicked(picked),
                  ),
                ],
              ),
            ),
          if (!_selecting) const RoutineSuggestionRow(),
          const SizedBox(height: 12),
          const ActivityComposer(),
        ],
      ),
    );
  }

  Widget _row(TodayActivityItem a) => _ThingRow(
    key: ValueKey('home_thing_${a.id}'),
    item: a,
    // Overdue things say which day they were for.
    label: a.isOverdue && a.plannedDate != null
        ? DateFormat('EEE d MMM').format(a.plannedDate!)
        : null,
    selecting: _selecting,
    picked: _picked.contains(a.id),
    onCheck: () {
      if (_selecting) return _pick(a);
      if (a.status == TodayActivityStatus.done) return;
      AscentHaptics.lightImpact();
      completeActivityWithUndo(context, ref, a);
    },
    // Forward to the thing itself, lit in its day.
    onTap: () => _selecting
        ? _pick(a)
        : context.open(
            Uri(
              path: '/things',
              queryParameters: {'focus': '${a.linkedTaskId ?? a.id}'},
            ).toString(),
          ),
    onLongPress: _selecting ? null : () => _startSelect(a),
  );
}

class _ThingRow extends ConsumerWidget {
  const _ThingRow({
    super.key,
    required this.item,
    required this.selecting,
    required this.picked,
    required this.onCheck,
    required this.onTap,
    this.onLongPress,
    this.label,
  });

  final TodayActivityItem item;
  final bool selecting, picked;
  final VoidCallback onCheck, onTap;
  final VoidCallback? onLongPress;

  /// A day label shown before the time (Upcoming).
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final done = item.status == TodayActivityStatus.done;
    final at = item.scheduledTime;
    final minutes = item.targetMinutes ?? 0;
    final timed = isTimedActivity(item);
    final steps = RegExp(
      r'^\s*[☐☑]',
      multiLine: true,
    ).allMatches(item.notes ?? '').length;
    final meta = [
      // Late ones say only the day they were for: the title needs the room.
      ?label,
      if (label == null && at != null) DateFormat('h:mm a').format(at),
      if (label == null && minutes > 0) '$minutes min',
      if (steps > 0) '$steps ${steps == 1 ? 'step' : 'steps'}',
    ].join(' · ');
    final filled = selecting ? picked : done;
    // Large text with a button on the row: the title keeps the room.
    final crowded =
        MediaQuery.textScalerOf(context).scale(1) > 1.4 &&
        !selecting &&
        item.linkedTaskId != null &&
        (timed || thingActionFor(item.title, notes: item.notes) != null);
    // Hold: it lifts off and can be thrown; letting go starts selecting.
    return AscentThrowable(
      title: item.title,
      enabled: !selecting,
      targets: activityThrowTargets(context, ref, item),
      onHold: onLongPress,
      holdHint: 'to select',
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.lineFaint)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Semantics(
                  button: true,
                  checked: filled,
                  label: selecting
                      ? 'Select ${item.title}'
                      : done
                      ? '${item.title}, done'
                      : 'Complete ${item.title}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onCheck,
                    child: SizedBox(
                      width: 32,
                      height: 44,
                      child: Center(
                        child: selecting
                            ? SelectionTick(
                                selected: picked,
                                size: 20,
                                color: t.actionFill,
                              )
                            : AscentTick(done: done, size: 20),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(
                      color: done ? t.labelTertiary : t.label,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: t.labelTertiary,
                    ),
                  ),
                ),
                // The same one-tap action as in Things (call, watch, map...).
                if (!done && !selecting)
                  ThingActionButton(
                    key: ValueKey('home_open_${item.id}'),
                    taskId: item.linkedTaskId,
                    title: item.title,
                    notes: item.notes,
                  ),
                // Timed activities get a play button (to-dos never do).
                if (timed && !done && !selecting && item.linkedTaskId != null)
                  IconButton(
                    key: ValueKey('home_thing_play_${item.id}'),
                    tooltip: item.status == TodayActivityStatus.inProgress
                        ? 'Pause ${item.title}'
                        : 'Start ${item.title}',
                    icon: Icon(
                      item.status == TodayActivityStatus.inProgress
                          ? AppIcons.pauseCircleOutline
                          : AppIcons.playCircleOutline,
                      color: t.action,
                    ),
                    onPressed: () => toggleActivityTimer(context, ref, item),
                  ),
                if (meta.isNotEmpty && !crowded) ...[
                  const SizedBox(width: 8),
                  // As wide as its words and no wider, so it always sits at
                  // the right edge; it gives way before the title does.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .38,
                    ),
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AscentTextStyles.meta.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: item.isOverdue ? t.danger : t.labelTertiary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
