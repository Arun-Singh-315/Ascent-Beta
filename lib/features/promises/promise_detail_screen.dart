import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/borderless_input.dart';
import 'promise_composer_screen.dart';
import 'promise_format_widgets.dart';
import 'promise_night_review_screen.dart';
import 'promise_point_screen.dart';

/// Soft, personal detail page for a single promise or a multi-point cluster.
/// Keeps the canvas light and spacious while giving full point-by-point
/// micro-management, reordering, adding, merging points, and reflections.
class PromiseDetailScreen extends ConsumerStatefulWidget {
  const PromiseDetailScreen({
    super.key,
    required this.promiseId,
    this.initiallyRevealed = false,
  });

  final String promiseId;
  final bool initiallyRevealed;

  @override
  ConsumerState<PromiseDetailScreen> createState() =>
      _PromiseDetailScreenState();
}

class _PromiseDetailScreenState extends ConsumerState<PromiseDetailScreen> {
  final TextEditingController _addPointCtrl = TextEditingController();
  late bool _revealed;
  bool _addingPoint = false;

  @override
  void initState() {
    super.initState();
    _revealed = widget.initiallyRevealed;
  }

  @override
  void dispose() {
    _addPointCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final ok = await ensurePromiseUnlocked(context, ref);
    if (ok && mounted) setState(() => _revealed = true);
  }

  Future<void> _addPointInline() async {
    final text = _addPointCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _addingPoint = false);
      return;
    }
    AscentHaptics.lightImpact();
    await ref
        .read(promiseMetaProvider(widget.promiseId).notifier)
        .addPoint(text);
    _addPointCtrl.clear();
    if (mounted) setState(() => _addingPoint = false);
  }

  Future<void> _togglePointToday(PromiseView view, PromisePoint point) async {
    final today = dayOf(DateTime.now());
    final current = point.statusOn(today);
    final nextKept = current != 'kept';
    AscentHaptics.selectionClick();
    await ref
        .read(promiseMetaProvider(widget.promiseId).notifier)
        .setPointDayLog(
          point.id,
          today,
          status: nextKept ? 'kept' : null,
          clearStatus: !nextKept,
        );
    // Quietly keep the parent check-in synced when all due points are kept.
    final updatedMeta = ref.read(promiseMetaProvider(widget.promiseId));
    final due = updatedMeta.duePointsOn(today);
    if (due.isNotEmpty && due.every((p) => p.statusOn(today) == 'kept')) {
      await ref
          .read(promiseServiceProvider)
          .checkIn(view.id, 'kept', day: today);
    }
  }

  Future<void> _openPointMenu(PromisePoint point, int index, int total) async {
    final meta = ref.read(promiseMetaProvider(widget.promiseId));
    final others = meta.points.where((p) => p.id != point.id).toList();
    final action = await showAscentActionMenu<String>(
      context: context,
      title: point.text,
      actions: [
        if (index > 0) const AscentAction('up', 'Move up', AppIcons.expandLess),
        if (index < total - 1)
          const AscentAction('down', 'Move down', AppIcons.expandMore),
        if (others.isNotEmpty)
          const AscentAction(
            'merge',
            'Merge with another point',
            AppIcons.merge,
          ),
        const AscentAction(
          'delete',
          'Remove point',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    final notifier = ref.read(promiseMetaProvider(widget.promiseId).notifier);
    switch (action) {
      case 'up':
        await notifier.movePoint(point.id, -1);
      case 'down':
        await notifier.movePoint(point.id, 1);
      case 'merge':
        final target = await showAscentActionMenu<String>(
          context: context,
          title: 'Combine with…',
          actions: [
            for (final o in others) AscentAction(o.id, o.text, AppIcons.add),
          ],
        );
        if (target != null && mounted) {
          await notifier.mergeTwoPoints(target, point.id);
          if (mounted) {
            AscentSnackBar.show(context, message: 'Points combined');
          }
        }
      case 'delete':
        await notifier.removePoint(point.id);
        if (mounted) {
          AscentSnackBar.undo(
            context,
            message: 'Point removed',
            onUndo: () => notifier.restorePoint(point, index),
          );
        }
    }
  }

  Future<void> _openPromiseMenu(PromiseView view, PromiseMeta meta) async {
    final action = await showAscentActionMenu<String>(
      context: context,
      title: meta.hasCodeWord ? meta.codeWord!.trim() : view.title,
      actions: [
        const AscentAction('edit', 'Edit & customize', AppIcons.edit),
        const AscentAction(
          'style',
          'Display style',
          AppIcons.formatListBulleted,
        ),
        const AscentAction('review', 'Review tonight', AppIcons.nightsStay),
        if (meta.isLocked)
          const AscentAction('hide', 'Lock view again', AppIcons.lock),
        const AscentAction('release', 'End early', AppIcons.checkCircleOutline),
        const AscentAction(
          'delete',
          'Delete promise',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    final svc = ref.read(promiseServiceProvider);
    final metaStore = ref.read(promiseMetaStoreProvider);
    switch (action) {
      case 'edit':
        await showPromiseComposer(context, editing: view);
      case 'style':
        final chosen = await showAscentActionMenu<PromiseViewStyle>(
          context: context,
          title: 'How points appear',
          actions: [
            for (final s in PromiseViewStyle.values)
              AscentAction(
                s,
                s.label,
                meta.viewStyle == s ? AppIcons.check : AppIcons.remove,
              ),
          ],
        );
        if (chosen != null) {
          await ref
              .read(promiseMetaProvider(view.id).notifier)
              .save(meta.copyWith(viewStyle: chosen));
        }
      case 'review':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const PromiseNightReviewScreen(),
          ),
        );
      case 'hide':
        setState(() => _revealed = false);
      case 'release':
        await svc.release(view.id);
        if (mounted) {
          Navigator.of(context).pop();
          AscentSnackBar.undo(
            context,
            message: 'Promise ended',
            onUndo: () => svc.reopen(view.id),
          );
        }
      case 'delete':
        final savedMeta = metaStore.read(view.id);
        final at = await svc.delete(view.id);
        await metaStore.delete(view.id);
        if (mounted) {
          Navigator.of(context).pop();
          AscentSnackBar.undo(
            context,
            message: 'Promise deleted',
            onUndo: () async {
              await svc.restore(view.id, at);
              await metaStore.save(view.id, savedMeta);
            },
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final all = ref.watch(promisesProvider).value ?? const [];
    final view = all.cast<PromiseView?>().firstWhere(
      (p) => p?.id == widget.promiseId,
      orElse: () => null,
    );
    final meta = ref.watch(promiseMetaProvider(widget.promiseId));

    if (view == null) {
      return Scaffold(
        backgroundColor: t.canvas,
        body: SafeArea(
          child: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Promise not found. Go back'),
            ),
          ),
        ),
      );
    }

    final locked = meta.isLocked && !_revealed;
    final today = dayOf(DateTime.now());
    final start = dayOf(view.promise.startDay);
    final p = view.progress;
    final rangeLine = p.length == null
        ? 'Since ${DateFormat('d MMM').format(start)} · Ongoing'
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(start.add(Duration(days: p.length! - 1)))}';
    final clusterSummary = meta.progressSummaryOn(today);
    final notesSorted = meta.nightNotes.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    return Scaffold(
      backgroundColor: t.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              dark
                  ? t.actionFill.withValues(alpha: 0.22)
                  : CalmBluePalette.recessed,
              t.canvas,
              t.canvas,
            ],
            stops: const [0, 0.22, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(AppIcons.arrowBack, color: t.label),
                    ),
                    Expanded(
                      child: meta.hasCodeWord
                          ? Text(
                              '◈ ${meta.codeWord!.trim()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.commit,
                                fontSize: 12.6,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    if (!locked)
                      IconButton(
                        tooltip: 'More options',
                        onPressed: () => _openPromiseMenu(view, meta),
                        icon: Icon(AppIcons.moreHoriz, color: t.labelSecondary),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: locked
                    ? _LockedView(
                        label: meta.safeLabel(view.title),
                        onUnlock: _unlock,
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s24,
                          AppSpace.s12,
                          AppSpace.s24,
                          AppSpace.s32,
                        ),
                        children: [
                          if (meta.hasExplicitHeading ||
                              meta.points.isEmpty) ...[
                            Text(
                              view.title,
                              style:
                                  AscentTextStyles.thoughtBook(
                                    28,
                                    height: 1.22,
                                  ).copyWith(
                                    color: t.label,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            [
                              rangeLine,
                              ?clusterSummary,
                              '${p.kept} kept',
                              if (p.today == 'kept') 'Kept tonight',
                            ].join(' · '),
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontSize: 12.6,
                            ),
                          ),
                          if (meta.proseNote != null &&
                              meta.proseNote!.trim().isNotEmpty) ...[
                            const SizedBox(height: 18),
                            _QuietQuoteBlock(text: meta.proseNote!.trim()),
                          ],
                          if ((view.promise.why ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _QuietQuoteBlock(text: view.promise.why!.trim()),
                          ],
                          const SizedBox(height: 24),

                          // Cluster points or gentle invitation to break into points
                          if (meta.points.isNotEmpty) ...[
                            for (final (i, pt) in meta.points.indexed) ...[
                              _PointRow(
                                key: ValueKey('promise_pt_${pt.id}'),
                                point: pt,
                                index: i,
                                viewStyle: meta.viewStyle,
                                today: today,
                                onToggleToday: () =>
                                    _togglePointToday(view, pt),
                                onOpen: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PromisePointScreen(
                                      promiseView: view,
                                      pointId: pt.id,
                                    ),
                                  ),
                                ),
                                onLongPress: () =>
                                    _openPointMenu(pt, i, meta.points.length),
                              ),
                              SizedBox(
                                height:
                                    meta.viewStyle == PromiseViewStyle.compact
                                    ? 6
                                    : 10,
                              ),
                            ],
                          ] else ...[
                            // Single-line vow quiet today check + option to write more
                            Row(
                              children: [
                                Expanded(
                                  child: _QuietSingleCheck(
                                    label: 'Kept today',
                                    selected: p.today == 'kept',
                                    activeColor: t.success,
                                    onTap: () {
                                      AscentHaptics.selectionClick();
                                      ref
                                          .read(promiseServiceProvider)
                                          .checkIn(view.id, 'kept', day: today);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _QuietSingleCheck(
                                    label: 'Struggled',
                                    selected: p.today == 'missed',
                                    activeColor: t.warning,
                                    onTap: () {
                                      AscentHaptics.selectionClick();
                                      ref
                                          .read(promiseServiceProvider)
                                          .checkIn(
                                            view.id,
                                            'missed',
                                            day: today,
                                          );
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                          ],

                          // Inline soft "+ Add a point"
                          if (_addingPoint)
                            Container(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                10,
                                10,
                              ),
                              decoration: BoxDecoration(
                                color: t.surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: t.commit.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                        'promise_add_point_field',
                                      ),
                                      controller: _addPointCtrl,
                                      autofocus: true,
                                      textCapitalization:
                                          TextCapitalization.sentences,
                                      onSubmitted: (_) => _addPointInline(),
                                      style: AscentTextStyles.thoughtBook(
                                        15,
                                        height: 1.4,
                                      ).copyWith(color: t.label),
                                      decoration: borderlessInputDecoration(
                                        hintText:
                                            'Add a point to this promise…',
                                        hintStyle: AscentTextStyles.meta
                                            .copyWith(
                                              color: t.labelTertiary,
                                              fontSize: 13.5,
                                            ),
                                      ),
                                    ),
                                  ),
                                  FilledButton(
                                    onPressed: _addPointInline,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: t.actionFill,
                                      foregroundColor: t.onAction,
                                      minimumSize: const Size(0, 38),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                    ),
                                    child: const Text('Add'),
                                  ),
                                ],
                              ),
                            )
                          else
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                key: const ValueKey('promise_add_point_btn'),
                                onPressed: () =>
                                    setState(() => _addingPoint = true),
                                icon: Icon(
                                  AppIcons.add,
                                  size: 16,
                                  color: t.labelSecondary,
                                ),
                                label: Text(
                                  meta.points.isEmpty
                                      ? 'Break into points'
                                      : 'Add a point',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),

                          if (meta.points.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Tap any point to write about it or customize its rhythm. Long-press to reorder.',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                                fontSize: 11.6,
                                height: 1.38,
                              ),
                            ),
                          ],

                          // Upfront Schedule, Privacy & Display Style card (no hidden settings!)
                          const SizedBox(height: 22),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: t.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: t.action.withValues(
                                  alpha: dark ? 0.25 : 0.14,
                                ),
                              ),
                              boxShadow: dark
                                  ? null
                                  : const [
                                      BoxShadow(
                                        color: CalmBluePalette.cardShadow,
                                        blurRadius: 14,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'DETAILS & PRIVACY',
                                      style: AscentTextStyles.eyebrow.copyWith(
                                        color: t.action,
                                        fontSize: 10.8,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    const Spacer(),
                                    PromiseSelectPill(
                                      label: 'Edit',
                                      selected: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      onTap: () => showPromiseComposer(
                                        context,
                                        editing: view,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      key: const ValueKey(
                                        'promise_detail_delete',
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () async {
                                        final svc = ref.read(
                                          promiseServiceProvider,
                                        );
                                        final metaStore = ref.read(
                                          promiseMetaStoreProvider,
                                        );
                                        final savedMeta = metaStore.read(
                                          view.id,
                                        );
                                        final at = await svc.delete(view.id);
                                        await metaStore.delete(view.id);
                                        if (context.mounted) {
                                          Navigator.of(context).pop();
                                          AscentSnackBar.undo(
                                            context,
                                            message: 'Promise deleted',
                                            onUndo: () async {
                                              await svc.restore(view.id, at);
                                              await metaStore.save(
                                                view.id,
                                                savedMeta,
                                              );
                                            },
                                          );
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(
                                            color: t.danger.withValues(
                                              alpha: 0.45,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          'Delete',
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.danger,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12.6,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _DetailInfoRow(
                                  icon: AppIcons.calendarToday,
                                  label: 'Dates',
                                  value: rangeLine,
                                ),
                                const SizedBox(height: 10),
                                _DetailInfoRow(
                                  icon: meta.isLocked
                                      ? AppIcons.lock
                                      : AppIcons.visibility,
                                  label: 'Privacy',
                                  value: [
                                    if (meta.hasCodeWord)
                                      'Code: ${meta.codeWord!.trim()}'
                                    else
                                      'No code word',
                                    meta.isLocked ? 'Locked' : 'Unlocked',
                                  ].join(' · '),
                                ),
                                const SizedBox(height: 10),
                                _DetailInfoRow(
                                  icon: AppIcons.nightsStay,
                                  label: 'Night review',
                                  value: view.promise.nudgeMinute == null
                                      ? 'Off'
                                      : TimeOfDay(
                                          hour: view.promise.nudgeMinute! ~/ 60,
                                          minute:
                                              view.promise.nudgeMinute! % 60,
                                        ).format(context),
                                ),
                                const SizedBox(height: 14),
                                Divider(height: 1, color: t.separator),
                                const SizedBox(height: 12),
                                Text(
                                  'Display style',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    for (final s
                                        in PromiseViewStyle.values) ...[
                                      if (s != PromiseViewStyle.cleanList)
                                        const SizedBox(width: 8),
                                      Expanded(
                                        child: PromiseSelectPill(
                                          label: s.label,
                                          selected: meta.viewStyle == s,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          onTap: () {
                                            AscentHaptics.selectionClick();
                                            ref
                                                .read(
                                                  promiseMetaProvider(
                                                    view.id,
                                                  ).notifier,
                                                )
                                                .save(
                                                  meta.copyWith(viewStyle: s),
                                                );
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),

                          if (meta.mergedFrom.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            Text(
                              'Combined from ${meta.mergedFrom.join(' · ')}',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelTertiary,
                                fontSize: 11.6,
                              ),
                            ),
                          ],

                          if (notesSorted.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            Text(
                              'REFLECTIONS',
                              style: AscentTextStyles.eyebrow.copyWith(
                                color: t.labelTertiary,
                                fontSize: 10.8,
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 12),
                            for (final e in notesSorted.take(10)) ...[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 58,
                                      child: Text(
                                        _fmtKey(e.key),
                                        style: AscentTextStyles.meta.copyWith(
                                          color: t.labelTertiary,
                                          fontSize: 11.8,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        e.value,
                                        style: AscentTextStyles.thoughtBook(
                                          14.5,
                                          height: 1.5,
                                        ).copyWith(color: t.label),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmtKey(String key) {
    final d = DateTime.tryParse(key);
    if (d == null) return key;
    return DateFormat('d MMM').format(d);
  }
}

class _PointRow extends StatelessWidget {
  const _PointRow({
    super.key,
    required this.point,
    required this.index,
    required this.viewStyle,
    required this.today,
    required this.onToggleToday,
    required this.onOpen,
    required this.onLongPress,
  });

  final PromisePoint point;
  final int index;
  final PromiseViewStyle viewStyle;
  final DateTime today;
  final VoidCallback onToggleToday;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final todayStatus = point.statusOn(today);
    final isKept = todayStatus == 'kept';
    final isMissed = todayStatus == 'missed';
    final isPausedOrDone = point.state != PromisePointState.active;
    final rule = point.ruleSummary();
    final metaParts = <String>[
      if (point.isCore) 'Core',
      if (point.hasNote) 'Has note',
      ?rule,
      if (point.keptCount > 0) '${point.keptCount} kept',
    ];
    final isCompact = viewStyle == PromiseViewStyle.compact;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      onLongPress: onLongPress,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 12 : 16,
          vertical: isCompact ? 10 : 14,
        ),
        decoration: BoxDecoration(
          color: t.surface.withValues(alpha: isPausedOrDone ? 0.65 : 1),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isKept
                ? t.success.withValues(alpha: 0.42)
                : t.separator.withValues(alpha: dark ? 0.9 : 0.8),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggleToday,
              child: Padding(
                padding: const EdgeInsets.only(top: 1, right: 12),
                child:
                    viewStyle == PromiseViewStyle.cleanList &&
                        !isKept &&
                        !isMissed
                    ? Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: point.isCore
                                ? t.commit.withValues(alpha: 0.7)
                                : t.labelTertiary.withValues(alpha: 0.6),
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          '${index + 1}',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : Icon(
                        isKept
                            ? AppIcons.checkCircle
                            : isMissed
                            ? AppIcons.radioButtonUnchecked
                            : AppIcons.radioButtonUnchecked,
                        size: 20,
                        color: isKept
                            ? t.success
                            : isMissed
                            ? t.warning
                            : t.labelTertiary.withValues(alpha: 0.7),
                      ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    point.text,
                    style:
                        AscentTextStyles.thoughtBook(
                          isCompact ? 14.5 : 15.6,
                          height: 1.38,
                        ).copyWith(
                          color: isPausedOrDone ? t.labelSecondary : t.label,
                          decoration: point.state == PromisePointState.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                  ),
                  if (!isCompact && metaParts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      metaParts.join(' · '),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                        fontSize: 11.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 6),
              child: Icon(
                AppIcons.chevronRight,
                size: 16,
                color: t.labelTertiary.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuietQuoteBlock extends StatelessWidget {
  const _QuietQuoteBlock({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: t.commit.withValues(alpha: 0.4), width: 1.8),
        ),
      ),
      child: Text(
        text,
        style: AscentTextStyles.thoughtBook(
          14.8,
          height: 1.54,
        ).copyWith(color: t.labelSecondary, fontStyle: FontStyle.italic),
      ),
    );
  }
}

class _QuietSingleCheck extends StatelessWidget {
  const _QuietSingleCheck({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? activeColor : t.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? activeColor
                : t.action.withValues(alpha: dark ? 0.35 : 0.25),
            width: selected ? 1.4 : 1.1,
          ),
          boxShadow: dark
              ? null
              : const [
                  BoxShadow(
                    color: CalmBluePalette.cardShadow,
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
        ),
        child: Text(
          selected ? '$label ✓' : label,
          style: AscentTextStyles.meta.copyWith(
            color: selected ? Colors.white : t.label,
            fontWeight: FontWeight.w700,
            fontSize: 13.6,
          ),
        ),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Icon(icon, size: 16, color: t.action),
        const SizedBox(width: 10),
        Text(
          label,
          style: AscentTextStyles.meta.copyWith(
            color: t.labelSecondary,
            fontSize: 12.8,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: t.label,
              fontSize: 12.8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _LockedView extends StatelessWidget {
  const _LockedView({required this.label, required this.onUnlock});
  final String label;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(AppIcons.lock, size: 28, color: t.commit),
          const SizedBox(height: 16),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AscentTextStyles.thoughtBook(
              24,
              height: 1.25,
            ).copyWith(color: t.label),
          ),
          const SizedBox(height: 8),
          Text(
            'Your words, points, and reflections stay hidden until you unlock.',
            textAlign: TextAlign.center,
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontSize: 13.2,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          AscentButton.primary(label: 'Reveal privately', onPressed: onUnlock),
        ],
      ),
    );
  }
}
