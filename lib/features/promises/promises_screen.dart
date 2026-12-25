import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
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
import 'promise_composer_screen.dart';
import 'promise_merge_screen.dart';
import 'promise_night_review_screen.dart';

/// Fresh, calm, personal Promises screen:
/// - Zero useless starter chips or daytime nagging.
/// - Shows ALL active promises clearly with code word / lock protection.
/// - Supports selecting 2–3 promises to **Merge** into one sorted promise.
/// - Evening **Night review** prompt (and always accessible anytime).
/// - Quiet `Past` section for finished / released promises.
class PromisesScreen extends ConsumerStatefulWidget {
  const PromisesScreen({super.key});

  @override
  ConsumerState<PromisesScreen> createState() => _PromisesScreenState();
}

class _PromisesScreenState extends ConsumerState<PromisesScreen> {
  bool _mergeMode = false;
  final Set<String> _selectedIds = {};
  final Set<String> _revealed = {};

  void _toggleMergeMode() {
    AscentHaptics.selectionClick();
    setState(() {
      _mergeMode = !_mergeMode;
      _selectedIds.clear();
    });
  }

  Future<void> _openMerge(List<PromiseView> active) async {
    final chosen = active.where((p) => _selectedIds.contains(p.id)).toList();
    if (chosen.length < 2) return;
    final merged = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PromiseMergeScreen(selected: chosen),
      ),
    );
    if (merged == true && mounted) {
      setState(() {
        _mergeMode = false;
        _selectedIds.clear();
      });
    }
  }

  Future<void> _openActions(PromiseView p, PromiseMeta meta) async {
    final locked = meta.isLocked && !_revealed.contains(p.id);
    if (locked) {
      final ok = await ensurePromiseUnlocked(context, ref);
      if (!ok || !mounted) return;
      setState(() => _revealed.add(p.id));
    }
    if (!mounted) return;
    final action = await showAscentActionMenu<String>(
      context: context,
      title: p.title,
      actions: [
        const AscentAction('edit', 'Edit promise & privacy', AppIcons.edit),
        const AscentAction('review', 'Review tonight', AppIcons.nightsStay),
        if (meta.isLocked)
          const AscentAction('hide', 'Hide behind lock again', AppIcons.lock),
        const AscentAction(
          'release',
          'End early',
          AppIcons.checkCircleOutline,
        ),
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
        await showPromiseComposer(context, editing: p);
      case 'review':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const PromiseNightReviewScreen(),
          ),
        );
      case 'hide':
        setState(() => _revealed.remove(p.id));
      case 'release':
        await svc.release(p.id);
        if (mounted) {
          AscentSnackBar.undo(
            context,
            message: 'Promise ended',
            onUndo: () => svc.reopen(p.id),
          );
        }
      case 'delete':
        final savedMeta = metaStore.read(p.id);
        final at = await svc.delete(p.id);
        await metaStore.delete(p.id);
        if (mounted) {
          AscentSnackBar.undo(
            context,
            message: 'Promise deleted',
            onUndo: () async {
              await svc.restore(p.id, at);
              await metaStore.save(p.id, savedMeta);
            },
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final allAsync = ref.watch(promisesProvider);
    final active = ref.watch(activePromisesProvider).value ?? const [];
    final all = allAsync.value ?? const [];
    final past = all.where((p) => !p.isActive).toList().reversed.toList();
    final isEvening = DateTime.now().hour >= 19;
    final openTonight = active.where((p) => !p.progress.answeredToday).length;

    return Scaffold(
      backgroundColor: t.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              t.commit.withValues(alpha: dark ? 0.14 : 0.08),
              t.canvas,
              t.canvas,
            ],
            stops: const [0, 0.34, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(AppIcons.arrowBack, color: t.label),
                    ),
                    Expanded(
                      child: Text(
                        _mergeMode ? 'Select 2–3 to merge' : 'Promises',
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: t.label,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (active.length >= 2)
                      TextButton(
                        key: const ValueKey('promises_merge_toggle'),
                        onPressed: _toggleMergeMode,
                        child: Text(_mergeMode ? 'Cancel' : 'Merge'),
                      ),
                    if (!_mergeMode)
                      IconButton(
                        key: const ValueKey('promises_new'),
                        tooltip: 'Make a promise',
                        onPressed: () => showPromiseComposer(context),
                        icon: Icon(AppIcons.add, color: t.label),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: allAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(promisesProvider),
                      child: const Text('Couldn’t load promises. Tap to retry.'),
                    ),
                  ),
                  data: (_) {
                    if (active.isEmpty && past.isEmpty) {
                      return _EmptyPromises(
                        onMake: () => showPromiseComposer(context),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.s20,
                        AppSpace.s12,
                        AppSpace.s20,
                        AppSpace.s32,
                      ),
                      children: [
                        if (active.isNotEmpty && !_mergeMode && (isEvening || openTonight > 0)) ...[
                          InkWell(
                            key: const ValueKey('promises_night_review'),
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const PromiseNightReviewScreen(),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: t.commit.withValues(
                                  alpha: dark ? 0.16 : 0.10,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: t.commit.withValues(alpha: 0.42),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    AppIcons.nightsStay,
                                    size: 20,
                                    color: t.commit,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          openTonight == 0
                                              ? 'Night review complete'
                                              : 'Night review',
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.label,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          openTonight == 0
                                              ? 'All reviewed tonight · tap to edit note'
                                              : '$openTonight ${openTonight == 1 ? 'promise' : 'promises'} waiting for tonight’s honest check',
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.labelSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    AppIcons.chevronRight,
                                    size: 18,
                                    color: t.labelSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        for (final p in active) ...[
                          Builder(
                            builder: (_) {
                              final meta = ref.watch(promiseMetaProvider(p.id));
                              final isHidden =
                                  meta.isLocked && !_revealed.contains(p.id);
                              final selected = _selectedIds.contains(p.id);
                              return _PromiseCard(
                                key: ValueKey('promise_card_${p.id}'),
                                view: p,
                                meta: meta,
                                hidden: isHidden,
                                mergeMode: _mergeMode,
                                selected: selected,
                                onTap: () {
                                  if (_mergeMode) {
                                    AscentHaptics.selectionClick();
                                    setState(() {
                                      if (!selected) {
                                        if (_selectedIds.length < 3) {
                                          _selectedIds.add(p.id);
                                        }
                                      } else {
                                        _selectedIds.remove(p.id);
                                      }
                                    });
                                  } else {
                                    _openActions(p, meta);
                                  }
                                },
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (active.isEmpty && past.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: t.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: t.separator),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'No active promises right now.',
                                    style: AscentTextStyles.body.copyWith(
                                      color: t.labelSecondary,
                                    ),
                                  ),
                                ),
                                AscentButton.tonal(
                                  compact: true,
                                  label: 'Write one',
                                  onPressed: () => showPromiseComposer(context),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (past.isNotEmpty && !_mergeMode) ...[
                          const SizedBox(height: 10),
                          Text(
                            'PAST',
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: t.labelTertiary,
                              letterSpacing: 1.0,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: t.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: t.separator),
                            ),
                            child: Column(
                              children: [
                                for (final (i, p) in past.indexed) ...[
                                  if (i > 0) Divider(height: 1, color: t.separator),
                                  Builder(
                                    builder: (_) {
                                      final m = ref.watch(
                                        promiseMetaProvider(p.id),
                                      );
                                      return ListTile(
                                        title: Text(
                                          m.safeLabel(p.title),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.label,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        subtitle: Text(
                                          p.promise.status == 'done'
                                              ? 'Completed · ${p.progress.kept} kept'
                                              : 'Ended early · ${p.progress.kept} kept',
                                          style: AscentTextStyles.meta.copyWith(
                                            color: t.labelSecondary,
                                            fontSize: 11.6,
                                          ),
                                        ),
                                        trailing: TextButton(
                                          onPressed: () => showPromiseComposer(
                                            context,
                                            initial: m.isLocked ? '' : p.title,
                                          ),
                                          child: const Text('Again'),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              if (_mergeMode)
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s20,
                    12,
                    AppSpace.s20,
                    16,
                  ),
                  decoration: BoxDecoration(
                    color: t.canvas,
                    border: Border(top: BorderSide(color: t.separator)),
                  ),
                  child: AscentButton.primary(
                    key: const ValueKey('promises_merge_continue'),
                    expanded: true,
                    label: _selectedIds.length < 2
                        ? 'Select at least 2 promises'
                        : 'Merge ${_selectedIds.length} promises ›',
                    onPressed: _selectedIds.length < 2
                        ? null
                        : () => _openMerge(active),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromiseCard extends StatelessWidget {
  const _PromiseCard({
    super.key,
    required this.view,
    required this.meta,
    required this.hidden,
    required this.mergeMode,
    required this.selected,
    required this.onTap,
  });

  final PromiseView view;
  final PromiseMeta meta;
  final bool hidden;
  final bool mergeMode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = view.progress;
    final start = dayOf(view.promise.startDay);
    final rangeLine = p.length == null
        ? 'Since ${DateFormat('d MMM').format(start)} · Ongoing'
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(start.add(Duration(days: p.length! - 1)))}';
    final displayTitle = hidden ? meta.safeLabel(view.title) : view.title;

    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected
                ? t.commit
                : t.separator,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mergeMode) ...[
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 12),
                child: Icon(
                  selected
                      ? AppIcons.checkCircle
                      : AppIcons.radioButtonUnchecked,
                  color: selected ? t.commit : t.labelTertiary,
                  size: 22,
                ),
              ),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (meta.hasCodeWord || meta.isLocked)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          if (meta.isLocked) ...[
                            Icon(AppIcons.lock, size: 13, color: t.commit),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            meta.hasCodeWord
                                ? '◈ ${meta.codeWord!.trim()}'
                                : 'Private promise',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.commit,
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text(
                    displayTitle,
                    style: AscentTextStyles.thought.copyWith(
                      color: t.label,
                      fontSize: 16.5,
                      height: 1.38,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      rangeLine,
                      '${p.kept} kept',
                      if (p.today == 'kept') 'Kept tonight ✓',
                    ].join(' · '),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontSize: 12,
                    ),
                  ),
                  if (meta.mergedFrom.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Merged from ${meta.mergedFrom.length} promises',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                        fontSize: 11.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!mergeMode)
              Icon(
                hidden ? AppIcons.lock : AppIcons.chevronRight,
                size: 18,
                color: t.labelTertiary,
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPromises extends StatelessWidget {
  const _EmptyPromises({required this.onMake});
  final VoidCallback onMake;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '◈',
            style: TextStyle(fontSize: 36, color: t.commit),
          ),
          const SizedBox(height: 14),
          Text(
            'No promises yet',
            style: AscentTextStyles.screenTitle.copyWith(
              color: t.label,
              fontSize: 24,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Write one honest promise to yourself. Keep it hidden under a code word, and review it quietly at night.',
            textAlign: TextAlign.center,
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          AscentButton.primary(
            key: const ValueKey('promise_make_first'),
            label: 'Write a promise',
            onPressed: onMake,
          ),
        ],
      ),
    );
  }
}
