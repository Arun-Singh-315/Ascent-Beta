import '../../../shared/icons/app_icons.dart';
import '../../../core/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/scroll_card.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/undo_snackbar.dart';
import '../../today/models/things_sections.dart';
import '../../today/things_providers.dart';
import '../model/home_things.dart';
import '../widgets/activity_actions.dart';
import '../widgets/activity_composer.dart';
import 'home_region.dart';

enum _View { today, upcoming, anytime }

/// Home v7 Things: Today / Upcoming / Anytime, today split into Morning,
/// Afternoon and Evening groups that open and close, a red line for
/// overdue things, multi-select, and a quick add at the bottom.
class HomeThingsSection extends ConsumerStatefulWidget {
  const HomeThingsSection({super.key});

  @override
  ConsumerState<HomeThingsSection> createState() => _HomeThingsSectionState();
}

class _HomeThingsSectionState extends ConsumerState<HomeThingsSection> {
  _View _view = _View.today;
  Set<DayPart>? _open;
  bool _selecting = false;
  final _picked = <String>{};

  void _toggleSelect() {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = !_selecting;
      _picked.clear();
    });
  }

  void _pick(TodayActivityItem a) {
    HapticFeedback.selectionClick();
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
    HapticFeedback.mediumImpact();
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

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.things)) {
      return const SizedBox.shrink();
    }
    final tk = context.tokens;
    final items = ref.watch(todayActivitiesProvider).value ?? const [];
    final today = buildHomeThingsToday(items);
    final open = _open ?? {?defaultOpenPart(today.parts, DateTime.now())};

    final List<TodayActivityItem> shown;
    final Widget body;
    switch (_view) {
      case _View.today:
        shown = [for (final p in today.parts) ...p.$2];
        body = _TodayBody(
          today: today,
          open: open,
          onToggle: (p) {
            HapticFeedback.selectionClick();
            setState(() {
              final next = {...open};
              next.contains(p) ? next.remove(p) : next.add(p);
              _open = next;
            });
          },
          onMoveOverdue: () => _moveOverdue(today),
          row: _row,
        );
      case _View.upcoming:
        final up = ref.watch(upcomingThingsProvider).value ?? const [];
        shown = up;
        final now = DateTime.now();
        body = _ListBody(
          entries: [
            for (final d in groupUpcoming(up, now)) ...[
              _Entry.header(upcomingDayLabel(d.day, now), d.items.length),
              for (final a in d.items) _Entry.item(a),
            ],
          ],
          empty: 'Nothing planned after today',
          row: _row,
        );
      case _View.anytime:
        final any = anytimeThings(items);
        shown = any;
        body = _ListBody(
          entries: [for (final a in any) _Entry.item(a)],
          empty: 'To-dos with no date wait here',
          row: _row,
        );
    }
    final picked = _pickedItems(shown);

    return HomeRegion(
      key: const ValueKey('home_things_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.things,
            title: 'Things',
            subtitle: 'Today’s to-dos',
            count: today.total == 0 ? null : '${today.done} of ${today.total}',
            trailing: AscentSmallButton.ghost(
              key: const ValueKey('home_things_select'),
              label: _selecting ? 'Cancel' : 'Select',
              onPressed: shown.isEmpty && !_selecting ? null : _toggleSelect,
            ),
          ),
          const SizedBox(height: 4),
          AscentSegmentedControl<_View>(
            segments: const [
              AscentSegment(value: _View.today, label: 'Today'),
              AscentSegment(value: _View.upcoming, label: 'Upcoming'),
              AscentSegment(value: _View.anytime, label: 'Anytime'),
            ],
            selected: _view,
            slim: true,
            onChanged: (v) => setState(() {
              _view = v;
              _picked.clear();
            }),
          ),
          const SizedBox(height: 4),
          body,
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
          const SizedBox(height: 10),
          ActivityComposer(
            defaultDay: _view == _View.upcoming
                ? DateTime(
                    DateTime.now().year,
                    DateTime.now().month,
                    DateTime.now().day + 1,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _row(TodayActivityItem a, {String? label}) => _ThingRow(
    key: ValueKey('home_thing_${a.id}'),
    item: a,
    // Overdue things say which day they were for.
    label:
        label ??
        (a.isOverdue && a.plannedDate != null
            ? DateFormat('EEE d MMM').format(a.plannedDate!)
            : null),
    selecting: _selecting,
    picked: _picked.contains(a.id),
    onCheck: () {
      if (_selecting) return _pick(a);
      if (a.status == TodayActivityStatus.done) return;
      HapticFeedback.lightImpact();
      completeActivityWithUndo(context, ref, a);
    },
    onTap: () => _selecting ? _pick(a) : showActivityActions(context, ref, a),
  );
}

typedef _RowBuilder = Widget Function(TodayActivityItem item, {String? label});

class _TodayBody extends StatefulWidget {
  const _TodayBody({
    required this.today,
    required this.open,
    required this.onToggle,
    required this.onMoveOverdue,
    required this.row,
  });

  final HomeThingsToday today;
  final Set<DayPart> open;
  final ValueChanged<DayPart> onToggle;
  final VoidCallback onMoveOverdue;
  final _RowBuilder row;

  @override
  State<_TodayBody> createState() => _TodayBodyState();
}

/// Today, cleanly: what slipped (red, open), then what is left by part of
/// the day, then what is done (folded away).
class _TodayBodyState extends State<_TodayBody> {
  bool _overdueOpen = true;
  bool _doneOpen = false;

  Widget _list(String key, List<TodayActivityItem> items) => ScrollCard(
    key: ValueKey(key),
    bare: true,
    divider: false,
    scrollAfter: 6,
    maxHeight: _listHeight,
    fadeColor: HomeRegion.solid(context),
    itemCount: items.length,
    itemBuilder: (context, i) => widget.row(items[i]),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final today = widget.today;
    final n = today.overdue.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (n > 0)
          _Group(
            key: const ValueKey('home_things_overdue'),
            title: 'Overdue',
            color: t.danger,
            summary: '$n',
            count: n,
            done: 0,
            open: _overdueOpen,
            onToggle: () => setState(() => _overdueOpen = !_overdueOpen),
            trailing: AscentSmallButton.ghost(
              label: today.movableOverdue.isNotEmpty
                  ? 'Move to today'
                  : 'Review',
              onPressed: today.movableOverdue.isNotEmpty
                  ? widget.onMoveOverdue
                  : () => context.open('/things'),
            ),
            children: [_list('home_things_scroll_overdue', today.overdue)],
          ),
        if (today.parts.isEmpty && today.doneItems.isEmpty && n == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Nothing planned yet.',
              key: const ValueKey('home_things_empty'),
              style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
            ),
          )
        else if (today.parts.isEmpty && n == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Everything for today is done.',
              style: AscentTextStyles.row.copyWith(
                color: t.success,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        for (final (part, list) in today.parts)
          _Group(
            key: ValueKey('home_things_group_${part.name}'),
            title: part == DayPart.anytime ? 'No set time' : part.label,
            summary: '${list.length}',
            count: list.length,
            done: 0,
            open: widget.open.contains(part),
            onToggle: () => widget.onToggle(part),
            children: [_list('home_things_scroll_${part.name}', list)],
          ),
        if (today.doneItems.isNotEmpty)
          _Group(
            key: const ValueKey('home_things_done'),
            title: 'Done',
            color: t.success,
            summary: '${today.doneItems.length}',
            count: today.doneItems.length,
            done: today.doneItems.length,
            open: _doneOpen,
            onToggle: () => setState(() => _doneOpen = !_doneOpen),
            children: [_list('home_things_scroll_done', today.doneItems)],
          ),
      ],
    );
  }
}

/// A row in a scrolling list: a day header or a thing.
class _Entry {
  const _Entry.header(this.header, this.count) : item = null;
  const _Entry.item(this.item) : header = null, count = 0;
  final String? header;
  final int count;
  final TodayActivityItem? item;
}

/// How tall a list gets before it scrolls inside the section (about six
/// rows), so the page never grows with the data.
const _listHeight = 6 * 44.0 + 8;

class _ListBody extends StatelessWidget {
  const _ListBody({
    required this.entries,
    required this.empty,
    required this.row,
  });

  final List<_Entry> entries;
  final String empty;
  final _RowBuilder row;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          empty,
          style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
        ),
      );
    }
    return ScrollCard(
      key: const ValueKey('home_things_list'),
      bare: true,
      divider: false,
      scrollAfter: 6,
      maxHeight: _listHeight,
      fadeColor: HomeRegion.solid(context),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        if (e.item != null) return row(e.item!);
        return Padding(
          padding: EdgeInsets.only(top: i == 0 ? 4 : 12, bottom: 4),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: e.header!.toUpperCase()),
                TextSpan(
                  text: '  ${e.count}',
                  style: TextStyle(color: t.labelTertiary),
                ),
              ],
            ),
            style: AscentTextStyles.eyebrow.copyWith(color: t.action),
          ),
        );
      },
    );
  }
}

/// A part of the day that opens and closes with a spring-like ease.
class _Group extends StatelessWidget {
  const _Group({
    super.key,
    required this.title,
    required this.count,
    required this.done,
    required this.open,
    required this.onToggle,
    required this.children,
    this.color,
    this.summary,
    this.trailing,
  });

  final String title;
  final int count, done;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  /// Title colour (red for Overdue); the label colour when null.
  final Color? color;

  /// Replaces "2 of 5" ("3", "4 done").
  final String? summary;

  /// An action on the header row ("Move all to today").
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduce ? 0 : 300);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    // The part's name keeps priority; the count gives way.
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            flex: 3,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.label.copyWith(
                                color: color ?? t.label,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            flex: 2,
                            child: Text(
                              summary ??
                                  (done == count
                                      ? 'All done'
                                      : '$done of $count'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: done == count
                                    ? t.success
                                    : t.labelTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trailing != null)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: trailing,
                        ),
                      ),
                    const SizedBox(width: 8),
                    // Open / close, at the row's end in a small circle.
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.actionTint,
                        shape: BoxShape.circle,
                      ),
                      child: AnimatedRotation(
                        turns: open ? -0.25 : 0.25,
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        child: AscentIcon(
                          AscentGlyph.chevron,
                          size: 14,
                          color: t.action,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _ThingRow extends ConsumerWidget {
  const _ThingRow({
    super.key,
    required this.item,
    required this.selecting,
    required this.picked,
    required this.onCheck,
    required this.onTap,
    this.label,
  });

  final TodayActivityItem item;
  final bool selecting, picked;
  final VoidCallback onCheck, onTap;

  /// A day label shown before the time (Upcoming).
  final String? label;

  Future<void> _toggleTimer(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    try {
      final tracker = ref.read(timeTrackingProvider.notifier);
      if (item.status == TodayActivityStatus.inProgress) {
        await tracker.pauseSession();
      } else {
        await tracker.switchToTask(
          title: item.title,
          taskId: item.linkedTaskId,
          sourceType: item.sourceType,
          autoStart: true,
        );
      }
    } catch (_) {
      if (context.mounted) {
        AscentSnackBar.error(context, message: 'Could not start the timer.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final done = item.status == TodayActivityStatus.done;
    final at = item.scheduledTime;
    final minutes = item.targetMinutes ?? 0;
    final timed = item.kind != ActivityKind.todo || minutes > 0;
    final steps = RegExp(
      r'^\s*[☐☑]',
      multiLine: true,
    ).allMatches(item.notes ?? '').length;
    final meta = [
      ?label,
      if (at != null) DateFormat('h:mm a').format(at),
      if (minutes > 0) '$minutes min',
      if (steps > 0) '$steps ${steps == 1 ? 'step' : 'steps'}',
    ].join(' · ');
    final filled = selecting ? picked : done;
    final fill = selecting ? t.actionFill : t.success;
    return InkWell(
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
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 19,
                        height: 19,
                        decoration: BoxDecoration(
                          color: filled ? fill : Colors.transparent,
                          borderRadius: BorderRadius.circular(
                            selecting ? 5 : 10,
                          ),
                          border: Border.all(
                            color: filled ? fill : t.labelTertiary,
                            width: 2,
                          ),
                        ),
                        child: filled
                            ? AscentIcon(
                                AscentGlyph.check,
                                size: 11,
                                color: t.onAction,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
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
              if (meta.isNotEmpty) ...[
                const SizedBox(width: 8),
                // The date or time gives way before the title does.
                Flexible(
                  flex: 2,
                  child: Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AscentTextStyles.meta.copyWith(
                      color: item.isOverdue ? t.danger : t.labelTertiary,
                    ),
                  ),
                ),
              ],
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
                  onPressed: () => _toggleTimer(context, ref),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
