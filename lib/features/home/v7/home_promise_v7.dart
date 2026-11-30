import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/promises/promise_providers.dart';
import '../../../core/promises/promise_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../promises/promise_check_in.dart';
import '../../promises/promise_copy.dart';
import '../../promises/promise_sheet.dart';
import 'home_region.dart';

/// Home's promises: a row of journey cards, one per promise (no limit),
/// each with its progress ring, streak and today's answer as buttons; the
/// last card makes a new one. "Check in all" answers every open promise in
/// one place.
class HomePromiseSection extends ConsumerWidget {
  const HomePromiseSection({super.key});

  Future<void> _start(BuildContext context, WidgetRef ref, String title) async {
    HapticFeedback.lightImpact();
    final service = ref.read(promiseServiceProvider);
    final id = await service.create(title: title);
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Promise made: $title, 21 days',
      onUndo: () => service.delete(id),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.things)) {
      return const SizedBox.shrink();
    }
    final promises = ref.watch(homePromisesProvider).value;
    if (promises == null) return const SizedBox.shrink();
    final t = context.tokens;
    final active = promises.where((v) => v.isActive).toList();
    final open = active.where((v) => !v.progress.answeredToday).length;
    // Answered cards move to the end, so what's left today comes first.
    final ordered = [
      ...promises.where((v) => !v.progress.answeredToday),
      ...promises.where((v) => v.progress.answeredToday),
    ];
    return HomeRegion(
      key: const ValueKey('home_promise_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.promise,
            title: 'Promises',
            subtitle: 'Keep your word',
            tint: t.commit,
            count: active.isEmpty
                ? null
                : '${active.length - open} of ${active.length} answered',
            trailing: AscentSmallButton.ghost(
              label: 'All',
              semanticLabel: 'Open promises',
              onPressed: () => context.open('/promises'),
            ),
          ),
          const SizedBox(height: 12),
          if (promises.isEmpty) ...[
            Text(
              'One small thing, every day.',
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in promiseStarters.take(2))
                  AscentSmallButton(
                    key: ValueKey('promise_starter_$s'),
                    label: s,
                    glyph: AscentGlyph.plus,
                    onPressed: () => _start(context, ref, s),
                  ),
                AscentSmallButton.filled(
                  key: const ValueKey('promise_make'),
                  label: 'Make a promise',
                  onPressed: () => showPromiseSheet(context),
                ),
              ],
            ),
          ] else ...[
            // The row scrolls inside the section's border (never over it);
            // a soft fade at the right edge hints there are more cards.
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                colors: [Colors.black, Colors.black, Colors.transparent],
                stops: [0, .9, 1],
              ).createShader(rect),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: SingleChildScrollView(
                  key: const ValueKey('home_promise_cards'),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.only(right: 24),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final v in ordered) ...[
                        PromiseJourneyCard(view: v),
                        const SizedBox(width: 10),
                      ],
                      _NewCard(onTap: () => showPromiseSheet(context)),
                    ],
                  ),
                ),
              ),
            ),
            if (open >= 2) ...[
              const SizedBox(height: 12),
              AscentButton.tonal(
                key: const ValueKey('promise_check_all'),
                label: 'Check in all $open',
                icon: AppIcons.doneAll,
                expanded: true,
                onPressed: () => showCheckInAll(context),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// One promise as a card: ring, day, title, streak and today's buttons.
class PromiseJourneyCard extends ConsumerWidget {
  const PromiseJourneyCard({super.key, required this.view});
  final PromiseView view;

  static const width = 216.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final answered = p.answeredToday;
    final finished = view.promise.status == 'done';
    final ring = p.weekly
        ? p.weekDone / p.weekTarget!
        : p.length == null
        ? (p.streak % 7) / 7
        : p.dayNumber / p.length!;
    final big = p.weekly ? '${p.weekDone}/${p.weekTarget}' : '${p.dayNumber}';
    final small = p.weekly
        ? 'this week'
        : p.length == null
        ? 'day'
        : 'of ${p.length}';
    return Semantics(
      container: true,
      label: '${view.title}, ${promiseDayLabel(p)}',
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: answered ? .78 : 1,
        child: Container(
          key: ValueKey('promise_card_${view.id}'),
          width: width,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: answered ? t.separator : t.commit.withValues(alpha: .45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: ValueKey('promise_open_${view.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => showPromiseDetail(context, view.id),
                child: Row(
                  children: [
                    _Ring(
                      value: ring.clamp(0.0, 1.0),
                      color: t.commit,
                      track: t.lineFaint,
                      label: big,
                      sub: small,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            view.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          if (p.streak > 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Row(
                                children: [
                                  Icon(
                                    AppIcons.localFireDepartment,
                                    size: 14,
                                    color: t.warning,
                                  ),
                                  const SizedBox(width: 2),
                                  Flexible(
                                    child: Text(
                                      p.weekly
                                          ? '${p.streak} weeks'
                                          : '${p.streak} days',
                                      style: AscentTextStyles.meta.copyWith(
                                        color: t.warning,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (finished)
                AscentSmallButton(
                  key: ValueKey('promise_again_${view.id}'),
                  label: 'Promise again',
                  onPressed: () =>
                      ref.read(promiseServiceProvider).renew(view.id),
                )
              else
                PromiseAnswer(view: view),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's answer for a promise, worded for its kind: two buttons, a +1
/// for weekly promises, or one quiet line with Undo once answered.
class PromiseAnswer extends ConsumerWidget {
  const PromiseAnswer({super.key, required this.view});
  final PromiseView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final copy = promiseKindCopy(view.kind);
    final service = ref.read(promiseServiceProvider);
    if (p.answeredToday) {
      return Row(
        children: [
          Expanded(
            child: Text(
              p.keptToday ? '${copy.kept} today' : 'Not today',
              key: ValueKey('promise_answered_${view.id}'),
              maxLines: 2,
              style: AscentTextStyles.meta.copyWith(
                color: p.keptToday ? t.success : t.labelSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          AscentSmallButton.ghost(
            key: ValueKey('promise_undo_${view.id}'),
            label: 'Undo',
            onPressed: () {
              HapticFeedback.selectionClick();
              service.clearCheckIn(view.id, DateTime.now());
            },
          ),
        ],
      );
    }
    if (view.kind == PromiseKind.weekly) {
      return AscentSmallButton.filled(
        key: ValueKey('promise_plus_${view.id}'),
        label: '+1 today',
        wide: true,
        onPressed: () => answerPromiseWithReason(context, ref, view, 'kept'),
      );
    }
    // Stacked, full width: labels like "Stayed clean" never get cut.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AscentSmallButton.filled(
          key: ValueKey('promise_kept_${view.id}'),
          label: copy.kept,
          wide: true,
          onPressed: () => answerPromiseWithReason(context, ref, view, 'kept'),
        ),
        AscentSmallButton(
          key: ValueKey('promise_missed_${view.id}'),
          label: copy.missed,
          wide: true,
          onPressed: () =>
              answerPromiseWithReason(context, ref, view, 'missed'),
        ),
      ],
    );
  }
}

class _NewCard extends StatelessWidget {
  const _NewCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: 'New promise',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('promise_new_card'),
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          width: 120,
          constraints: const BoxConstraints(minHeight: 140),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.commit.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: t.commit.withValues(alpha: .3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.commit.withValues(alpha: .15),
                  shape: BoxShape.circle,
                ),
                child: Icon(AppIcons.add, color: t.commit),
              ),
              const SizedBox(height: 8),
              Text(
                'New promise',
                textAlign: TextAlign.center,
                style: AscentTextStyles.meta.copyWith(
                  color: t.commit,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small progress ring with its number in the middle.
class _Ring extends StatelessWidget {
  const _Ring({
    required this.value,
    required this.color,
    required this.track,
    required this.label,
    required this.sub,
  });
  final double value;
  final Color color, track;
  final String label, sub;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 58,
    height: 58,
    child: CustomPaint(
      painter: _RingPainter(value, color, track),
      child: Padding(
        padding: const EdgeInsets.all(9),
        // Scales down as one block, so large text never overflows the ring.
        child: FittedBox(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AscentTextStyles.value.copyWith(
                  color: context.tokens.label,
                  fontSize: 16,
                ),
              ),
              Text(
                sub,
                style: AscentTextStyles.meta.copyWith(
                  color: context.tokens.labelTertiary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(3, 3, size.width - 6, size.height - 6);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = track;
    canvas.drawArc(r, 0, math.pi * 2, false, base);
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      base
        ..color = color
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}
