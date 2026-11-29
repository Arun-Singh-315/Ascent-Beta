import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/promises/promise_providers.dart';
import '../../../core/promises/promise_service.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../promises/promise_copy.dart';
import '../../promises/promise_sheet.dart';
import '../../promises/widgets/promise_hero.dart' show answerPromise;
import 'home_region.dart';

/// Home's promise section, on its own below Life: one light row per
/// promise (what it is, how far along, today's answer) and nothing else.
/// Streaks, grace days and the calendar live in the promise's own page.
class HomePromiseSection extends ConsumerWidget {
  const HomePromiseSection({super.key});

  static const _max = 3;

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
    final open = promises.where((v) => !v.progress.answeredToday).length;
    return HomeRegion(
      key: const ValueKey('home_promise_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.promise,
            title: 'Promise',
            subtitle: 'Keep your word',
            tint: t.commit,
            count: promises.isEmpty || open == 0 ? null : '$open to answer',
            trailing: AscentSmallButton.ghost(
              label: 'All',
              semanticLabel: 'Open promises',
              onPressed: () => context.open('/promises'),
            ),
          ),
          const SizedBox(height: 10),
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
          ] else
            for (final (i, v) in promises.take(_max).indexed) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: t.lineFaint),
                ),
              _PromiseRow(view: v),
            ],
          if (promises.length > _max)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AscentSmallButton.ghost(
                label: '${promises.length - _max} more',
                onPressed: () => context.open('/promises'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Title, a thin progress line with "Day 5 of 21 · 4-day streak", and
/// today's answer as two small buttons (or one quiet line once answered).
class _PromiseRow extends ConsumerWidget {
  const _PromiseRow({required this.view});
  final PromiseView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final finished = view.promise.status == 'done';
    final facts = [
      finished ? 'Kept' : promiseDayLabel(p),
      if (!finished && p.streak > 1) '${p.streak}-day streak',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: 'Open promise ${view.title}',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('promise_open_${view.id}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => showPromiseDetail(context, view.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    view.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(color: t.label),
                  ),
                  const SizedBox(height: 6),
                  if (p.length != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: SizedBox(
                        height: 4,
                        child: LinearProgressIndicator(
                          value: (p.dayNumber / p.length!).clamp(0.0, 1.0),
                          color: t.commit,
                          backgroundColor: t.lineFaint,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    facts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        _Answer(view: view),
      ],
    );
  }
}

class _Answer extends ConsumerWidget {
  const _Answer({required this.view});
  final PromiseView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = view.progress;
    final service = ref.read(promiseServiceProvider);
    if (view.promise.status == 'done') {
      return Align(
        alignment: Alignment.centerLeft,
        child: AscentSmallButton(
          key: const ValueKey('promise_again'),
          label: 'Promise again',
          onPressed: () => service.renew(view.id),
        ),
      );
    }
    Widget ask(String question, DateTime? day, Key kept, Key missed) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 2,
      children: [
        Text(
          question,
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        AscentSmallButton.filled(
          key: kept,
          label: 'Kept it',
          onPressed: () => answerPromise(context, ref, view, 'kept', day: day),
        ),
        AscentSmallButton(
          key: missed,
          label: day == null ? 'Not today' : 'Missed',
          onPressed: () =>
              answerPromise(context, ref, view, 'missed', day: day),
        ),
      ],
    );
    if (p.yesterdayOpen) {
      return ask(
        'Yesterday?',
        DateTime.now().subtract(const Duration(days: 1)),
        const ValueKey('promise_yesterday_kept'),
        const ValueKey('promise_yesterday_missed'),
      );
    }
    if (!p.answeredToday) {
      return ask(
        'Today?',
        null,
        const ValueKey('promise_kept'),
        const ValueKey('promise_missed'),
      );
    }
    // Answered: one quiet line, no big tick.
    return Row(
      children: [
        Expanded(
          child: Text(
            p.keptToday ? 'Kept today' : 'Not today · tomorrow is fresh',
            key: const ValueKey('promise_answered'),
            style: AscentTextStyles.meta.copyWith(
              color: p.keptToday ? t.success : t.labelSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        AscentSmallButton.ghost(
          key: const ValueKey('promise_undo'),
          label: 'Undo',
          onPressed: () {
            HapticFeedback.selectionClick();
            service.clearCheckIn(view.id, DateTime.now());
          },
        ),
      ],
    );
  }
}
