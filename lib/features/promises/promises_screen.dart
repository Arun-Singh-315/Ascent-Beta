import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_meta.dart';
import '../../core/promises/promise_parser.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'promise_composer_screen.dart';
import 'promise_detail_screen.dart';
import 'promise_merge_screen.dart';
import 'promise_night_review_screen.dart';

/// Soft, serene, personal Promises screen:
/// - **First visit (0 promises):** cascading serif quote (big → medium → small)
///   down to mid-screen followed by ONE spacious bordered writing box.
/// - **On sealing:** quote drifts softly upward while the promise establishes on
///   the canvas and the input box glides smoothly to the bottom composer bar.
/// - **Established (1+ promises):** clean light cards showing single vows and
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
  bool _savingQuick = false;
  bool _justEstablishedFirst = false;
  String? _newestId;
  final Set<String> _selectedIds = {};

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

  Future<void> _sealQuick({required bool wasEmpty}) async {
    final raw = _composerCtrl.text.trim();
    if (raw.isEmpty || _savingQuick) return;
    final draft = parsePromiseDraft(raw);
    if (draft.heading.isEmpty) return;

    setState(() => _savingQuick = true);
    try {
      final svc = ref.read(promiseServiceProvider);
      final metaStore = ref.read(promiseMetaStoreProvider);
      final today = dayOf(DateTime.now());
      final id = await svc.create(
        title: draft.heading,
        startDay: today,
        lengthDays: 21,
        nudgeMinute: null,
      );
      final meta = buildMetaFromDraft(rawInput: raw, draft: draft);
      await metaStore.save(id, meta);
      // Schedule quiet default 9:30 PM night review reminder.
      await svc.edit(id, nudgeMinute: const Value(21 * 60 + 30));
      ref.invalidate(promiseMetaProvider(id));

      _composerCtrl.clear();
      _composerFocus.unfocus();
      AscentHaptics.mediumImpact();
      if (mounted) {
        setState(() {
          _newestId = id;
          if (wasEmpty) _justEstablishedFirst = true;
        });
      }
    } on ArgumentError catch (e) {
      if (mounted) {
        AscentSnackBar.show(context, message: '${e.message}');
      }
    } finally {
      if (mounted) setState(() => _savingQuick = false);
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
        builder: (_) => PromiseDetailScreen(
          promiseId: p.id,
          initiallyRevealed: revealed,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 520);

    final allAsync = ref.watch(promisesProvider);
    final active = ref.watch(activePromisesProvider).value ?? const [];
    final all = allAsync.value ?? const [];
    final past = all.where((p) => !p.isActive).toList().reversed.toList();
    final isEmpty = allAsync.hasValue && active.isEmpty && past.isEmpty;
    final isEvening = DateTime.now().hour >= 19;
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
              t.commit.withValues(alpha: dark ? 0.13 : 0.06),
              t.canvas,
              t.canvas,
            ],
            stops: const [0, 0.34, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Quiet top header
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
                          fontSize: 17.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (active.length >= 2)
                      TextButton(
                        key: const ValueKey('promises_merge_toggle'),
                        onPressed: _toggleMergeMode,
                        child: Text(_mergeMode ? 'Cancel' : 'Merge'),
                      ),
                    if (!_mergeMode && !isEmpty)
                      IconButton(
                        key: const ValueKey('promises_new'),
                        tooltip: 'Write with options',
                        onPressed: () => showPromiseComposer(context),
                        icon: Icon(AppIcons.add, color: t.label),
                      ),
                  ],
                ),
              ),

              // Main animated body
              Expanded(
                child: allAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(promisesProvider),
                      child: const Text('Couldn’t load promises. Tap to retry.'),
                    ),
                  ),
                  data: (_) {
                    return Stack(
                      children: [
                        // 1. Cascading editorial quote (drifts upward & fades when first promise is sealed)
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: !isEmpty,
                            child: AnimatedOpacity(
                              duration: animDuration,
                              curve: Curves.easeOutCubic,
                              opacity: isEmpty ? 1 : 0,
                              child: AnimatedSlide(
                                duration: animDuration,
                                curve: Curves.easeOutCubic,
                                offset: isEmpty
                                    ? Offset.zero
                                    : const Offset(0, -0.08),
                                child: _CascadingEmptyQuote(
                                  visible: isEmpty,
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 2. Established promises list (fades & settles onto the canvas)
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: isEmpty,
                            child: AnimatedOpacity(
                              duration: animDuration,
                              curve: Curves.easeOutCubic,
                              opacity: isEmpty ? 0 : 1,
                              child: ListView(
                                padding: EdgeInsets.fromLTRB(
                                  AppSpace.s20,
                                  AppSpace.s12,
                                  AppSpace.s20,
                                  _mergeMode ? 24 : 96,
                                ),
                                children: [
                                  if (active.isNotEmpty &&
                                      !_mergeMode &&
                                      (isEvening || openTonight > 0)) ...[
                                    _NightReviewBanner(
                                      openTonight: openTonight,
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              const PromiseNightReviewScreen(),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                  ],
                                  for (final p in active) ...[
                                    Builder(
                                      builder: (_) {
                                        final meta = ref.watch(
                                          promiseMetaProvider(p.id),
                                        );
                                        final selected = _selectedIds.contains(
                                          p.id,
                                        );
                                        final isNew =
                                            _justEstablishedFirst &&
                                            p.id == _newestId;
                                        return TweenAnimationBuilder<double>(
                                          key: ValueKey('anim_${p.id}'),
                                          duration: isNew
                                              ? animDuration
                                              : Duration.zero,
                                          curve: Curves.easeOutCubic,
                                          tween: Tween<double>(
                                            begin: isNew ? 0.96 : 1,
                                            end: 1,
                                          ),
                                          builder: (_, scale, child) =>
                                              Transform.scale(
                                                scale: scale,
                                                child: child,
                                              ),
                                          child: _PromiseCard(
                                            key: ValueKey(
                                              'promise_card_${p.id}',
                                            ),
                                            view: p,
                                            meta: meta,
                                            today: today,
                                            mergeMode: _mergeMode,
                                            selected: selected,
                                            showSetupHint: p.id == _newestId &&
                                                !meta.isLocked &&
                                                !meta.hasCodeWord,
                                            onTap: () {
                                              if (_mergeMode) {
                                                AscentHaptics.selectionClick();
                                                setState(() {
                                                  if (!selected) {
                                                    if (_selectedIds.length <
                                                        3) {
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
                                          ),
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
                                              style: AscentTextStyles.body
                                                  .copyWith(
                                                    color: t.labelSecondary,
                                                  ),
                                            ),
                                          ),
                                          AscentButton.tonal(
                                            compact: true,
                                            label: 'Write one',
                                            onPressed: () =>
                                                showPromiseComposer(context),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                  ],
                                  if (past.isNotEmpty && !_mergeMode) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      'PAST',
                                      style: AscentTextStyles.eyebrow.copyWith(
                                        color: t.labelTertiary,
                                        letterSpacing: 1.0,
                                        fontSize: 10.8,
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
                                              Divider(
                                                height: 1,
                                                color: t.separator,
                                              ),
                                            Builder(
                                              builder: (_) {
                                                final m = ref.watch(
                                                  promiseMetaProvider(p.id),
                                                );
                                                return ListTile(
                                                  title: Text(
                                                    m.safeLabel(p.title),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AscentTextStyles.meta
                                                        .copyWith(
                                                          color: t.label,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                  subtitle: Text(
                                                    p.promise.status == 'done'
                                                        ? 'Completed · ${p.progress.kept} kept'
                                                        : 'Ended early · ${p.progress.kept} kept',
                                                    style: AscentTextStyles.meta
                                                        .copyWith(
                                                          color:
                                                              t.labelSecondary,
                                                          fontSize: 11.6,
                                                        ),
                                                  ),
                                                  trailing: TextButton(
                                                    onPressed: () =>
                                                        showPromiseComposer(
                                                          context,
                                                          initial: m.isLocked
                                                              ? ''
                                                              : m.toEditableRawText(
                                                                  p.title,
                                                                ),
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
                              ),
                            ),
                          ),
                        ),

                        // 3. ONE raw bordered composer that glides from mid-screen (empty)
                        //    down to its resting bottom position (established)!
                        if (!_mergeMode)
                          AnimatedAlign(
                            duration: animDuration,
                            curve: Curves.easeOutCubic,
                            alignment: isEmpty
                                ? const Alignment(0, 0.22)
                                : Alignment.bottomCenter,
                            child: _GlidingComposer(
                              controller: _composerCtrl,
                              focusNode: _composerFocus,
                              expanded: isEmpty,
                              saving: _savingQuick,
                              canSplitInline: currentDraft.canSplitInline,
                              detectedPoints: currentDraft.points.length,
                              onChanged: () => setState(() {}),
                              onSplitInline: _splitInlineInComposer,
                              onSubmit: () => _sealQuick(wasEmpty: isEmpty),
                            ),
                          ),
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

class _CascadingEmptyQuote extends StatelessWidget {
  const _CascadingEmptyQuote({required this.visible});
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Align(
      alignment: const Alignment(0, -0.42),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.s24),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Some vows',
                style: AscentTextStyles.thoughtBook(36, height: 1.08).copyWith(
                  color: t.label,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'are meant only for you.',
                style: AscentTextStyles.thoughtBook(25, height: 1.18).copyWith(
                  color: t.label.withValues(alpha: 0.86),
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Write one honest thing, or a few quiet points. Nobody else sees it.',
                style: AscentTextStyles.thoughtBook(14.5, height: 1.48).copyWith(
                  color: t.labelSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlidingComposer extends StatelessWidget {
  const _GlidingComposer({
    required this.controller,
    required this.focusNode,
    required this.expanded,
    required this.saving,
    required this.canSplitInline,
    required this.detectedPoints,
    required this.onChanged,
    required this.onSplitInline,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool expanded;
  final bool saving;
  final bool canSplitInline;
  final int detectedPoints;
  final VoidCallback onChanged;
  final VoidCallback onSplitInline;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hasText = controller.text.trim().isNotEmpty;

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      padding: expanded
          ? const EdgeInsets.symmetric(horizontal: AppSpace.s24)
          : const EdgeInsets.fromLTRB(
              AppSpace.s16,
              10,
              AppSpace.s16,
              12,
            ),
      decoration: expanded
          ? null
          : BoxDecoration(
              color: t.canvas.withValues(alpha: 0.96),
              border: Border(
                top: BorderSide(color: t.separator.withValues(alpha: 0.8)),
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            padding: expanded
                ? const EdgeInsets.fromLTRB(18, 16, 14, 14)
                : const EdgeInsets.fromLTRB(16, 10, 8, 10),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(expanded ? 24 : 26),
              border: Border.all(
                color: focusNode.hasFocus
                    ? t.commit.withValues(alpha: 0.55)
                    : t.separator.withValues(alpha: dark ? 0.95 : 0.9),
                width: focusNode.hasFocus ? 1.2 : 1,
              ),
              boxShadow: expanded
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: dark ? 0.24 : 0.045,
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ]
                  : null,
            ),
            child: expanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('promise_empty_input'),
                        controller: controller,
                        focusNode: focusNode,
                        minLines: 4,
                        maxLines: 8,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => onChanged(),
                        style: AscentTextStyles.thoughtBook(
                          16.5,
                          height: 1.52,
                        ).copyWith(color: t.label),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          hintText: 'Write your promise here…',
                          hintStyle: AscentTextStyles.thoughtBook(
                            16,
                            height: 1.5,
                          ).copyWith(
                            color: t.labelTertiary,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (detectedPoints >= 2)
                            Expanded(
                              child: Text(
                                '$detectedPoints points ready to tap & reflect on',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelTertiary,
                                  fontSize: 11.4,
                                ),
                              ),
                            )
                          else if (canSplitInline)
                            TextButton(
                              onPressed: onSplitInline,
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                'Split into points',
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.commit,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          else
                            const Spacer(),
                          FilledButton(
                            key: const ValueKey('promise_empty_seal'),
                            onPressed: (!hasText || saving) ? null : onSubmit,
                            style: FilledButton.styleFrom(
                              backgroundColor: t.label,
                              foregroundColor: t.canvas,
                              disabledBackgroundColor: t.separator,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            child: Text(
                              saving ? 'Sealing…' : 'Seal',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.canvas,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('promise_bottom_input'),
                          controller: controller,
                          focusNode: focusNode,
                          minLines: 1,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => onChanged(),
                          style: AscentTextStyles.thoughtBook(
                            15,
                            height: 1.4,
                          ).copyWith(color: t.label),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 4,
                            ),
                            hintText: 'Add another promise…',
                            hintStyle: AscentTextStyles.meta.copyWith(
                              color: t.labelTertiary,
                              fontSize: 13.8,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        key: const ValueKey('promise_bottom_seal'),
                        borderRadius: BorderRadius.circular(18),
                        onTap: (!hasText || saving) ? null : onSubmit,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasText
                                ? t.label
                                : t.labelTertiary.withValues(alpha: 0.25),
                          ),
                          child: Icon(
                            AppIcons.arrowUpward,
                            size: 18,
                            color: t.canvas,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (!expanded && canSplitInline)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, left: 6),
                child: TextButton(
                  onPressed: onSplitInline,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Split into points',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.commit,
                      fontSize: 11.6,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NightReviewBanner extends StatelessWidget {
  const _NightReviewBanner({
    required this.openTonight,
    required this.onTap,
  });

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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: t.commit.withValues(alpha: dark ? 0.35 : 0.26),
          ),
        ),
        child: Row(
          children: [
            Icon(
              AppIcons.nightsStay,
              size: 19,
              color: t.commit,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    openTonight == 0
                        ? 'Night review complete'
                        : 'Night review',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.label,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.8,
                    ),
                  ),
                  Text(
                    openTonight == 0
                        ? 'All reviewed tonight · tap to edit reflection'
                        : 'Reflect quietly on tonight’s promise',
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
              color: t.labelTertiary,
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
    required this.showSetupHint,
    required this.onTap,
  });

  final PromiseView view;
  final PromiseMeta meta;
  final DateTime today;
  final bool mergeMode;
  final bool selected;
  final bool showSetupHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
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
                ? t.commit
                : t.separator.withValues(alpha: 0.9),
            width: selected ? 1.5 : 1,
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
                  size: 21,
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
                            Icon(AppIcons.lock, size: 12.5, color: t.commit),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            meta.hasCodeWord
                                ? '◈ ${meta.codeWord!.trim()}'
                                : 'Private promise',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.commit,
                              fontSize: 11.6,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (hidden || meta.hasExplicitHeading || visiblePoints.isEmpty)
                    Text(
                      displayTitle,
                      style: AscentTextStyles.thoughtBook(
                        17.5,
                        height: 1.32,
                      ).copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (visiblePoints.isNotEmpty) ...[
                    if (meta.hasExplicitHeading) const SizedBox(height: 8),
                    for (final pt in visiblePoints.take(4)) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 5, right: 9),
                              child: Container(
                                width: 5.5,
                                height: 5.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: pt.statusOn(today) == 'kept'
                                      ? t.success
                                      : pt.isCore
                                      ? t.commit.withValues(alpha: 0.85)
                                      : t.labelTertiary.withValues(alpha: 0.55),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                pt.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.thoughtBook(
                                  14.2,
                                  height: 1.34,
                                ).copyWith(
                                  color: pt.state == PromisePointState.done
                                      ? t.labelTertiary
                                      : t.label.withValues(alpha: 0.84),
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
                        padding: const EdgeInsets.only(top: 2, left: 14),
                        child: Text(
                          '+${visiblePoints.length - 4} more',
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 11.4,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    [
                      rangeLine,
                      ?clusterSummary,
                      '${p.kept} kept',
                      if (p.today == 'kept') 'Kept tonight',
                    ].join(' · '),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontSize: 11.8,
                    ),
                  ),
                  if (showSetupHint) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Tap to lock, set dates, or write more',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.commit.withValues(alpha: 0.85),
                        fontSize: 11.6,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (meta.mergedFrom.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Combined from ${meta.mergedFrom.length} promises',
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
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 6),
                child: Icon(
                  hidden ? AppIcons.lock : AppIcons.chevronRight,
                  size: 17,
                  color: t.labelTertiary.withValues(alpha: 0.75),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
