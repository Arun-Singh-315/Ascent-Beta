import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_parser.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/borderless_input.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import 'promise_composer_screen.dart';
import 'promise_detail_screen.dart';
import 'promise_format_widgets.dart';
import 'promise_merge_screen.dart';
import 'promise_night_review_screen.dart';

/// Promises screen styled strictly in Ascent's Harbor Navy palette:
/// - Crisp light canvas (`#F1F5FB`), lifted white cards, deep Harbor Navy
///   (`#13325C` / `actionFill`) primary buttons, active badges, and controls.
/// - Zero double-bordered text fields (`borderlessInputDecoration`).
/// - **First visit (0 promises):** cascading serif quote + borderless writing
///   box + live `• Bullet / ☐ Check / 1. List` toolbar + live preview →
///   **`Continue →`** opens full upfront details BEFORE saving (never
///   silently assumes dates, lock, or reminder time!).
/// - **Established (1+ promises):** crisp cards showing single vows and
///   multi-point clusters (locked promises reveal only `◈ <codeWord>`).
class PromisesScreen extends ConsumerStatefulWidget {
  const PromisesScreen({super.key});

  @override
  ConsumerState<PromisesScreen> createState() => _PromisesScreenState();
}

class _PromisesScreenState extends ConsumerState<PromisesScreen> {
  final TextEditingController _composerCtrl = TextEditingController();
  final FocusNode _composerFocus = FocusNode();

  bool _mergeMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _composerFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _composerCtrl.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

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

  Future<void> _continueToSetup() async {
    final raw = _composerCtrl.text.trim();
    if (raw.isEmpty) return;
    AscentHaptics.lightImpact();
    _composerFocus.unfocus();
    final createdId = await showPromiseComposer(context, initial: raw);
    if (createdId != null && mounted) {
      _composerCtrl.clear();
      setState(() {});
    }
  }

  void _splitInlineInComposer() {
    final parts = splitInlinePromiseClauses(_composerCtrl.text);
    if (parts.length < 2) return;
    AscentHaptics.selectionClick();
    setState(() {
      _composerCtrl.text = parts.map((p) => '• $p').join('\n');
      _composerCtrl.selection = TextSelection.collapsed(
        offset: _composerCtrl.text.length,
      );
    });
  }

  Future<void> _openDetail(PromiseView p, PromiseMeta meta) async {
    var revealed = false;
    if (meta.isLocked) {
      final ok = await ensurePromiseUnlocked(context, ref);
      if (!ok || !mounted) return;
      revealed = true;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PromiseDetailScreen(promiseId: p.id, initiallyRevealed: revealed),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final allAsync = ref.watch(promisesProvider);
    final active = ref.watch(activePromisesProvider).value ?? const [];
    final all = allAsync.value ?? const [];
    final past = all.where((p) => !p.isActive).toList().reversed.toList();
    final isEmpty = allAsync.hasValue && active.isEmpty && past.isEmpty;
    final openTonight = active.where((p) => !p.progress.answeredToday).length;
    final today = dayOf(DateTime.now());
    final currentDraft = parsePromiseDraft(_composerCtrl.text);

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
              // Crisp header bar
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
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
                      PromiseSelectPill(
                        key: const ValueKey('promises_merge_toggle'),
                        label: _mergeMode ? 'Cancel' : 'Merge',
                        selected: _mergeMode,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        onTap: _toggleMergeMode,
                      ),
                    if (!_mergeMode && !isEmpty) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('promises_new'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => showPromiseComposer(context),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: t.actionFill,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            AppIcons.add,
                            color: t.onAction,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              Expanded(
                child: allAsync.when(
                  loading: () => const ListSkeleton(),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(promisesProvider),
                      child: const Text(
                        'Couldn’t load promises. Tap to retry.',
                      ),
                    ),
                  ),
                  data: (_) {
                    if (isEmpty) {
                      return ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.s24,
                          36,
                          AppSpace.s24,
                          AppSpace.s32,
                        ),
                        children: [
                          Text(
                            'Some vows',
                            style:
                                AscentTextStyles.thoughtBook(
                                  38,
                                  height: 1.06,
                                ).copyWith(
                                  color: t.label,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.7,
                                ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'are meant only for you.',
                            style:
                                AscentTextStyles.thoughtBook(
                                  25,
                                  height: 1.18,
                                ).copyWith(
                                  color: t.action,
                                  fontStyle: FontStyle.italic,
                                ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Write one honest line or a few points. Next step lets you choose dates, code word, lock, and night review before saving.',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                              fontSize: 13.4,
                              height: 1.44,
                            ),
                          ),
                          const SizedBox(height: 30),

                          // Single crisp outer card — ZERO inner TextField border!
                          Container(
                            padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
                            decoration: BoxDecoration(
                              color: t.surface,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: _composerFocus.hasFocus
                                    ? t.actionFill
                                    : t.action.withValues(
                                        alpha: dark ? 0.35 : 0.22,
                                      ),
                                width: _composerFocus.hasFocus ? 1.5 : 1.1,
                              ),
                              boxShadow: dark
                                  ? null
                                  : const [
                                      BoxShadow(
                                        color: CalmBluePalette.cardShadow,
                                        blurRadius: 18,
                                        offset: Offset(0, 6),
                                      ),
                                    ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  key: const ValueKey('promise_empty_input'),
                                  controller: _composerCtrl,
                                  focusNode: _composerFocus,
                                  minLines: 4,
                                  maxLines: 9,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  onChanged: (_) => setState(() {}),
                                  style: AscentTextStyles.thoughtBook(
                                    17,
                                    height: 1.5,
                                  ).copyWith(color: t.label),
                                  decoration: borderlessInputDecoration(
                                    hintText: 'Write your promise here…',
                                    hintStyle:
                                        AscentTextStyles.thoughtBook(
                                          16.5,
                                          height: 1.5,
                                        ).copyWith(
                                          color: t.labelTertiary,
                                          fontStyle: FontStyle.italic,
                                        ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Divider(height: 1, color: t.separator),
                                const SizedBox(height: 12),
                                PromiseFormatToolbar(
                                  controller: _composerCtrl,
                                  showSplit: currentDraft.canSplitInline,
                                  onSplit: _splitInlineInComposer,
                                  onChanged: () => setState(() {}),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  key: const ValueKey('promise_empty_continue'),
                                  onPressed: _composerCtrl.text.trim().isEmpty
                                      ? null
                                      : _continueToSetup,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: t.actionFill,
                                    foregroundColor: t.onAction,
                                    disabledBackgroundColor: dark
                                        ? t.recessed
                                        : t.separator,
                                    disabledForegroundColor: t.labelTertiary,
                                    minimumSize: const Size.fromHeight(48),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(
                                    AppIcons.arrowForward,
                                    size: 18,
                                  ),
                                  label: Text(
                                    'Continue to details',
                                    style: AscentTextStyles.button.copyWith(
                                      color: _composerCtrl.text.trim().isEmpty
                                          ? t.labelTertiary
                                          : t.onAction,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PromiseLivePreviewCard(rawText: _composerCtrl.text),
                        ],
                      );
                    }

                    // Established state (1+ promises)
                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        AppSpace.s20,
                        AppSpace.s10,
                        AppSpace.s20,
                        _mergeMode ? 24 : 24,
                      ),
                      children: [
                        if (active.isNotEmpty && !_mergeMode) ...[
                          _NightReviewBanner(
                            openTonight: openTonight,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const PromiseNightReviewScreen(),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        for (final p in active) ...[
                          Builder(
                            builder: (_) {
                              final meta = ref.watch(promiseMetaProvider(p.id));
                              final selected = _selectedIds.contains(p.id);
                              return _PromiseCard(
                                key: ValueKey('promise_card_${p.id}'),
                                view: p,
                                meta: meta,
                                today: today,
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
                                    _openDetail(p, meta);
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
                                FilledButton(
                                  onPressed: () => showPromiseComposer(context),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: t.actionFill,
                                    foregroundColor: t.onAction,
                                  ),
                                  child: const Text('Write one'),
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
                                  if (i > 0)
                                    Divider(height: 1, color: t.separator),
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
                                        trailing: PromiseSelectPill(
                                          label: 'Again',
                                          selected: false,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          onTap: () => showPromiseComposer(
                                            context,
                                            initial: m.isLocked
                                                ? ''
                                                : m.toEditableRawText(p.title),
                                          ),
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

              // Bottom quick-draft bar (always routes to full details before saving!)
              if (!_mergeMode && !isEmpty && allAsync.hasValue)
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s16,
                    10,
                    AppSpace.s16,
                    12,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface,
                    border: Border(top: BorderSide(color: t.separator)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                        decoration: BoxDecoration(
                          color: dark ? t.recessed : t.canvas,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _composerFocus.hasFocus
                                ? t.actionFill
                                : t.separator,
                            width: _composerFocus.hasFocus ? 1.4 : 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                key: const ValueKey('promise_bottom_input'),
                                controller: _composerCtrl,
                                focusNode: _composerFocus,
                                minLines: 1,
                                maxLines: 4,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onChanged: (_) => setState(() {}),
                                style: AscentTextStyles.thoughtBook(
                                  15.2,
                                  height: 1.4,
                                ).copyWith(color: t.label),
                                decoration: borderlessInputDecoration(
                                  hintText: 'Write a new promise…',
                                  hintStyle: AscentTextStyles.meta.copyWith(
                                    color: t.labelTertiary,
                                    fontSize: 13.8,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              key: const ValueKey('promise_bottom_continue'),
                              borderRadius: BorderRadius.circular(16),
                              onTap: _composerCtrl.text.trim().isEmpty
                                  ? null
                                  : _continueToSetup,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  color: _composerCtrl.text.trim().isNotEmpty
                                      ? t.actionFill
                                      : (dark ? t.surface : t.separator),
                                ),
                                child: Icon(
                                  AppIcons.arrowForward,
                                  size: 19,
                                  color: _composerCtrl.text.trim().isNotEmpty
                                      ? t.onAction
                                      : t.labelTertiary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_composerFocus.hasFocus ||
                          _composerCtrl.text.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        PromiseFormatToolbar(
                          controller: _composerCtrl,
                          showSplit: currentDraft.canSplitInline,
                          onSplit: _splitInlineInComposer,
                          onChanged: () => setState(() {}),
                        ),
                      ],
                    ],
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
                    color: t.surface,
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

class _NightReviewBanner extends StatelessWidget {
  const _NightReviewBanner({required this.openTonight, required this.onTap});

  final int openTonight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      key: const ValueKey('promises_night_review'),
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: dark ? t.actionFill.withValues(alpha: 0.25) : t.actionFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: dark ? t.action.withValues(alpha: 0.35) : t.actionFill,
          ),
          boxShadow: dark
              ? null
              : const [
                  BoxShadow(
                    color: CalmBluePalette.cardShadow,
                    blurRadius: 14,
                    offset: Offset(0, 5),
                  ),
                ],
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark
                    ? t.action.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                AppIcons.nightsStay,
                size: 19,
                color: dark ? t.action : t.onAction,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    openTonight == 0 ? 'Night review complete' : 'Night review',
                    style: AscentTextStyles.cardTitle.copyWith(
                      color: dark ? t.label : t.onAction,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    openTonight == 0
                        ? 'All reviewed · tap to edit reflection'
                        : '$openTonight waiting for tonight’s honest check',
                    style: AscentTextStyles.meta.copyWith(
                      color: dark
                          ? t.labelSecondary
                          : t.onAction.withValues(alpha: 0.82),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: dark
                  ? t.labelSecondary
                  : t.onAction.withValues(alpha: 0.82),
            ),
          ],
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
    required this.today,
    required this.mergeMode,
    required this.selected,
    required this.onTap,
  });

  final PromiseView view;
  final PromiseMeta meta;
  final DateTime today;
  final bool mergeMode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = view.progress;
    final start = dayOf(view.promise.startDay);
    final rangeLine = p.length == null
        ? 'Since ${DateFormat('d MMM').format(start)} · Ongoing'
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(start.add(Duration(days: p.length! - 1)))}';
    final hidden = meta.isLocked;
    final displayTitle = hidden ? meta.safeLabel(view.title) : view.title;
    final clusterSummary = hidden ? null : meta.progressSummaryOn(today);
    final visiblePoints = hidden ? const <PromisePoint>[] : meta.points;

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
                ? t.actionFill
                : t.action.withValues(alpha: dark ? 0.25 : 0.14),
            width: selected ? 1.8 : 1,
          ),
          boxShadow: dark
              ? null
              : const [
                  BoxShadow(
                    color: CalmBluePalette.cardShadow,
                    blurRadius: 16,
                    offset: Offset(0, 5),
                  ),
                ],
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
                  color: selected ? t.actionFill : t.labelTertiary,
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
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dark ? t.recessed : t.actionTint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (meta.isLocked) ...[
                              Icon(AppIcons.lock, size: 12, color: t.action),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              meta.hasCodeWord
                                  ? '◈ ${meta.codeWord!.trim()}'
                                  : 'Private promise',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.action,
                                fontSize: 11.4,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (hidden ||
                      meta.hasExplicitHeading ||
                      visiblePoints.isEmpty)
                    Text(
                      displayTitle,
                      style: AscentTextStyles.thoughtBook(
                        18.5,
                        height: 1.28,
                      ).copyWith(color: t.label, fontWeight: FontWeight.w700),
                    ),
                  if (visiblePoints.isNotEmpty) ...[
                    if (meta.hasExplicitHeading) const SizedBox(height: 10),
                    for (final pt in visiblePoints.take(4)) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 5, right: 9),
                              child: Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: pt.statusOn(today) == 'kept'
                                      ? t.success
                                      : t.actionFill,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                pt.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AscentTextStyles.thoughtBook(
                                      14.6,
                                      height: 1.32,
                                    ).copyWith(
                                      color: pt.state == PromisePointState.done
                                          ? t.labelTertiary
                                          : t.label,
                                      decoration:
                                          pt.state == PromisePointState.done
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (visiblePoints.length > 4)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, left: 15),
                        child: Text(
                          '+${visiblePoints.length - 4} more',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.action,
                            fontSize: 11.6,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _MetaBadge(label: rangeLine),
                      if (clusterSummary != null)
                        _MetaBadge(label: clusterSummary, accent: true),
                      _MetaBadge(
                        label: '${p.kept} kept',
                        success: p.today == 'kept',
                      ),
                      if (p.today == 'kept')
                        const _MetaBadge(
                          label: 'Kept tonight ✓',
                          success: true,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (!mergeMode)
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 8),
                child: Icon(
                  hidden ? AppIcons.lock : AppIcons.chevronRight,
                  size: 20,
                  color: t.action.withValues(alpha: 0.7),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({
    required this.label,
    this.accent = false,
    this.success = false,
  });

  final String label;
  final bool accent;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = success
        ? (dark ? CalmBluePalette.darkSuccessTint : CalmBluePalette.successTint)
        : accent
        ? (dark ? t.recessed : t.actionTint)
        : (dark ? t.recessed : CalmBluePalette.recessed);
    final fg = success
        ? t.success
        : accent
        ? t.action
        : t.labelSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: AscentTextStyles.meta.copyWith(
          color: fg,
          fontSize: 11.4,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
