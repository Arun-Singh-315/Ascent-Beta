import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/color_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/history/history_provider.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../core/utils/time_groups.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../app/theme/ascent_tokens.dart';
import 'package:ascent/shared/widgets/skeleton_shimmer.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';
import 'package:ascent/shared/widgets/ascent_popup_menu.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.module, this.entity});
  final String? module, entity;
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  String _query = '', _outcome = 'all', _domainCategory = 'all';
  String? _module;
  DateTimeRange? _range;
  String _getDomainForModule(String module) {
    final mod = historyModule(module);
    switch (mod) {
      case 'tasks':
      case 'focus':
        return 'focus_tasks';
      case 'hydration':
      case 'routines':
      case 'medicines':
        return 'health_rhythm';
      case 'thoughts':
      case 'money':
      case 'vault':
        return 'mind_promises';
      default:
        return 'focus_tasks';
    }
  }

  String _getDomainBadgeLabel(String module) {
    final mod = historyModule(module);
    switch (mod) {
      case 'tasks':
        return 'Task';
      case 'focus':
        return 'Focus';
      case 'hydration':
        return 'Water';
      case 'routines':
        return 'Routine';
      case 'medicines':
        return 'Medicine';
      case 'thoughts':
        return 'Thought';
      case 'money':
        return 'Money';
      case 'vault':
        return 'Vault';
      default:
        return historyModules[mod] ?? 'Activity';
    }
  }

  @override
  void initState() {
    super.initState();
    _module = widget.module == null ? null : historyModule(widget.module!);
  }

  bool _matches(HistoryEvent e) =>
      (_domainCategory == 'all' ||
          _getDomainForModule(e.module) == _domainCategory) &&
      (_module == null ||
          historyModule(e.module) == _module ||
          (widget.module == 'tasks' &&
              widget.entity != null &&
              e.module == 'focus' &&
              e.parentEntityId == widget.entity)) &&
      (widget.entity == null ||
          (e.module == widget.module && e.entityId == widget.entity) ||
          (widget.module == 'tasks' &&
              e.module == 'focus' &&
              e.parentEntityId == widget.entity)) &&
      (_outcome == 'all' ||
          (_outcome == 'done'
              ? ['completed', 'taken', 'completion', 'done'].contains(e.action)
              : [
                  'archived',
                  'removed',
                  'skipped',
                  'not_confirmed',
                  'cancelled',
                ].contains(e.action))) &&
      (_range == null ||
          (!e.occurredAt.isBefore(_range!.start) &&
              e.occurredAt.isBefore(
                DateTime(
                  _range!.end.year,
                  _range!.end.month,
                  _range!.end.day + 1,
                ),
              ))) &&
      (_query.isEmpty ||
          '${e.title} ${e.detail} ${historyAction(e.action)}'
              .toLowerCase()
              .contains(_query));

  Future<void> _detail(HistoryEvent event) async {
    final sessions = event.module == 'tasks'
        ? (ref.read(historyEventsProvider).value ?? <HistoryEvent>[])
              .where(
                (e) =>
                    e.module == 'focus' &&
                    e.parentEntityId == event.entityId &&
                    e.action == 'completed',
              )
              .toList()
        : <HistoryEvent>[];
    await showAscentSheet<void>(
      context: context,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(event.title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              '${historyAction(event.action)} · ${DateFormat.yMMMd().add_jm().format(event.occurredAt)}',
            ),
            if (event.detail.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(event.detail),
            ],
            if (sessions.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Focus sessions'),
              for (final session in sessions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(session.detail),
                  subtitle: Text(
                    DateFormat.yMMMd().add_jm().format(session.occurredAt),
                  ),
                ),
            ],
            if (event.imported) ...[
              const SizedBox(height: 16),
              const Text(
                'Imported from saved records. Earlier changes are unknown.',
              ),
            ],
            const SizedBox(height: 16),
            if (event.module == 'tasks' && event.action == 'archived')
              TextButton.icon(
                icon: const Icon(AppIcons.unarchive),
                label: const Text('Restore archived task'),
                onPressed: () async {
                  final id = int.tryParse(event.entityId);
                  if (id == null) return;
                  final restored = await ref
                      .read(taskDaoProvider)
                      .restoreArchivedTask(id);
                  if (!ctx.mounted || !mounted) return;
                  Navigator.pop(ctx);
                  AscentSnackBar.show(
                    context,
                    message: restored
                        ? 'Task restored. Past activity is unchanged.'
                        : 'This task is already active or no longer exists.',
                  );
                },
              ),
            TextButton.icon(
              icon: const Icon(AppIcons.timeline),
              label: const Text('This item’s history'),
              onPressed: () {
                Navigator.pop(ctx);
                context.push(
                  Uri(
                    path: '/history',
                    queryParameters: {
                      'module':
                          event.module == 'focus' &&
                              event.parentEntityId != null
                          ? 'tasks'
                          : event.module,
                      'entity':
                          event.module == 'focus' &&
                              event.parentEntityId != null
                          ? event.parentEntityId!
                          : event.entityId,
                    },
                  ).toString(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  IconData _moduleIcon(String module) => switch (historyModule(module)) {
    'tasks' => AppIcons.checkCircleOutline,
    'focus' => AppIcons.timer,
    'thoughts' => AppIcons.bubbleChart,
    'promises' => AppIcons.handshake,
    'medicines' => AppIcons.medication,
    'hydration' => AppIcons.waterDrop,
    'walks' => AppIcons.directionsWalk,
    'routines' => AppIcons.repeat,
    'money' => AppIcons.accountBalanceWallet,
    'learning' => AppIcons.menuBook,
    'breaks' => AppIcons.coffee,
    _ => AppIcons.history,
  };

  Color _moduleTint(BuildContext context, String module) {
    final t = context.tokens;
    return switch (historyModule(module)) {
      'tasks' || 'routines' => t.action,
      'thoughts' => t.think,
      'money' => t.money,
      'medicines' || 'walks' => t.care,
      'hydration' => t.water,
      'focus' || 'learning' => t.focus,
      'promises' || 'breaks' => t.warning,
      _ => t.labelSecondary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return AscentScaffold(
      title: widget.entity == null ? 'History' : 'Item history',
      subtitle: 'Your activity, kept in one place',
      backgroundColor: context.bgSurface,
      actions: [
        if (widget.entity != null)
          IconButton(
            tooltip: 'All history',
            icon: const Icon(AppIcons.history),
            onPressed: () => context.push('/history'),
          ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                AppTextField(
                  key: const ValueKey('history_search'),
                  hintText: 'Search your history',
                  prefixIcon: const Icon(AppIcons.search),
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() {
                    _query = v.trim().toLowerCase();
                  }),
                ),
                const SizedBox(height: 12),
                AscentSegmentedControl<String>(
                  key: const ValueKey('history_domain_segments'),
                  segments: const [
                    AscentSegment(value: 'all', label: 'All'),
                    AscentSegment(value: 'focus_tasks', label: 'Tasks'),
                    AscentSegment(value: 'health_rhythm', label: 'Health'),
                    AscentSegment(value: 'mind_promises', label: 'Mind'),
                  ],
                  selected: _domainCategory,
                  onChanged: (v) => setState(() {
                    _domainCategory = v;
                  }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AscentSelectField<String>(
                        label: 'Activity',
                        value: _module ?? 'all',
                        options: [
                          const AscentSelectOption('all', 'All activities'),
                          for (final entry in historyModules.entries)
                            AscentSelectOption(entry.key, entry.value),
                        ],
                        onChanged: widget.entity != null
                            ? null
                            : (v) => setState(() {
                                _module = v == 'all' ? null : v;
                              }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: _range == null
                          ? 'Choose date range'
                          : 'Change date range',
                      icon: Icon(
                        AppIcons.dateRange,
                        color: _range == null ? g.inkMuted : g.primaryButtonBg,
                      ),
                      onPressed: () async {
                        final now = DateTime.now();
                        final result = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(now.year + 1, 12, 31),
                          initialDateRange: _range,
                        );
                        if (result != null && mounted) {
                          setState(() {
                            _range = result;
                          });
                        }
                      },
                    ),
                    if (_range != null)
                      IconButton(
                        tooltip: 'Clear dates',
                        icon: const Icon(AppIcons.close),
                        onPressed: () => setState(() => _range = null),
                      ),
                  ],
                ),
                if (_range != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${DateFormat.yMMMd().format(_range!.start)} – ${DateFormat.yMMMd().format(_range!.end)}',
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                AscentSegmentedControl<String>(
                  segments: const [
                    AscentSegment(value: 'all', label: 'All'),
                    AscentSegment(value: 'done', label: 'Done'),
                    AscentSegment(value: 'other', label: 'Missed'),
                  ],
                  selected: _outcome,
                  onChanged: (v) => setState(() {
                    _outcome = v;
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: ref
                .watch(historyEventsProvider)
                .when(
                  loading: () => const ListSkeleton(),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(historyEventsProvider),
                      child: const Text('Retry history'),
                    ),
                  ),
                  data: (all) {
                    String onDay(String? id, DateTime at) =>
                        '$id/${at.year}-${at.month}-${at.day}';
                    // A focus session that finished its task the same day
                    // is already told by the task.
                    final doneTasks = {
                      for (final e in all)
                        if (e.module == 'tasks' && e.action == 'completed')
                          onDay(e.entityId, e.occurredAt),
                    };
                    final together = _module == null && widget.entity == null;
                    final matches = [
                      for (final e in all)
                        if (_matches(e) &&
                            !(together &&
                                e.module == 'focus' &&
                                e.action == 'completed' &&
                                e.parentEntityId != null &&
                                doneTasks.contains(
                                  onDay(e.parentEntityId, e.occurredAt),
                                )))
                          e,
                    ];
                    if (matches.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No history in this view. Try another activity or date range.',
                          ),
                        ),
                      );
                    }
                    final groups = groupByTime(
                      matches,
                      (e) => e.occurredAt,
                      DateTime.now(),
                    );
                    int count(Set<String> ids) => groups
                        .where((g) => ids.contains(g.id))
                        .fold(0, (a, g) => a + g.items.length);
                    return CustomScrollView(
                      key: const ValueKey('history_timeline'),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              SliverToBoxAdapter(
                                child: CalmSummary(
                                  numbers: [
                                    ('${count({'today'})}', 'Today'),
                                    (
                                      '${count({'today', 'yesterday', 'week'})}',
                                      'Last 7 days',
                                    ),
                                    ('${matches.length}', 'In all'),
                                  ],
                                ),
                              ),
                              CalmGroups(
                                groups: [
                                  for (final (i, g) in groups.indexed)
                                    CalmGroup(
                                      id: g.id,
                                      title: g.title,
                                      count: g.items.length,
                                      // Older months wait folded, unless
                                      // searched for.
                                      folded: i > 3 && _query.isEmpty,
                                      row: (ctx, i) => _row(
                                        ctx,
                                        g.items[i],
                                        dated:
                                            g.id != 'today' &&
                                            g.id != 'yesterday',
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, HistoryEvent e, {required bool dated}) =>
      GroupedRow(
        key: ValueKey('history_event_${e.id}'),
        leading: GroupedRow.tile(
          context,
          _moduleIcon(e.module),
          color: _moduleTint(context, e.module),
        ),
        title: e.title,
        subtitle: [
          _getDomainBadgeLabel(e.module),
          historyAction(e.action),
          DateFormat(dated ? 'd MMM, h:mm a' : 'h:mm a').format(e.occurredAt),
          if (e.imported) 'Imported',
        ].join(' · '),
        onTap: () => _detail(e),
      );
}
