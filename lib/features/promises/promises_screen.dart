import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_card.dart';
import 'promise_copy.dart';
import 'promise_sheet.dart';
import 'widgets/promise_hero.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../core/providers/settings_provider.dart';
import 'widgets/promise_guide.dart';

/// All promises: active ones as full cards you can answer right here, then
/// Past (finished and released) as quiet rows you can start again.
class PromisesScreen extends ConsumerWidget {
  const PromisesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final all = ref.watch(promisesProvider);
    final active = ref.watch(activePromisesProvider).value ?? const [];
    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Promises',
        largeTitle: true,
        backgroundColor: Colors.transparent,
        actions: [
          AscentButton.icon(
            key: const ValueKey('promises_new'),
            icon: Icons.add_rounded,
            tooltip: 'New promise',
            semanticLabel: 'New promise',
            onPressed: () => showPromiseSheet(context),
          ),
        ],
        body: all.when(
          loading: () => const SizedBox.shrink(),
          error: (_, _) => EmptyState(
            icon: Icons.cloud_off_rounded,
            title: "Couldn't load your promises",
            subtitle: 'Something went wrong. Please try again.',
            actionLabel: 'Try again',
            onAction: () => ref.invalidate(promisesProvider),
          ),
          data: (list) {
            if (list.isEmpty) return _Empty(ref: ref);
            final past = list.where((p) => !p.isActive).toList().reversed;
            return ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s8,
                AppSpace.s16,
                AppSpace.s40,
              ),
              children: [
                if (_showGuide(ref, active))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s16),
                    child: PromiseGuide(
                      onDismiss: () => ref
                          .read(sharedPreferencesProvider)
                          .setBool(_guideKey, true)
                          .then((_) => ref.invalidate(promisesProvider)),
                    ),
                  ),
                for (final p in active)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s16),
                    child: GlassCard(
                      key: ValueKey('promise_card_${p.id}'),
                      padding: const EdgeInsets.all(AppSpace.s20),
                      child: PromiseHero(view: p),
                    ),
                  ),
                if (active.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s16),
                    child: GlassCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'No active promise. Ready for the next one?',
                              style: AscentTextStyles.body.copyWith(
                                color: g.ink,
                              ),
                            ),
                          ),
                          AscentButton.tonal(
                            label: 'Make one',
                            compact: true,
                            onPressed: () => showPromiseSheet(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (past.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.s12),
                  Text(
                    'Past',
                    style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
                  ),
                  const SizedBox(height: AppSpace.s8),
                  GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s16,
                      vertical: AppSpace.s4,
                    ),
                    child: Column(
                      children: [
                        for (final (i, p) in past.indexed) ...[
                          if (i > 0) Divider(height: 1, color: g.line),
                          _PastRow(key: ValueKey('past_${p.id}'), view: p),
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
    );
  }
}

class _PastRow extends ConsumerWidget {
  const _PastRow({super.key, required this.view});
  final PromiseView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final p = view.progress;
    final sub = view.promise.status == 'done'
        ? promiseFinishLine(p)
        : 'Released on day ${p.dayNumber} · kept ${p.kept}';
    return InkWell(
      onTap: () => showPromiseDetail(context, view.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.title,
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                  const SizedBox(height: AppSpace.s4),
                  Text(
                    sub,
                    style: AscentTextStyles.caption.copyWith(
                      color: g.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            AscentButton.ghost(
              label: 'Again',
              icon: Icons.replay_rounded,
              compact: true,
              onPressed: () async {
                HapticFeedback.lightImpact();
                final id = await ref
                    .read(promiseServiceProvider)
                    .renew(view.id);
                if (context.mounted) {
                  AscentSnackBar.undo(
                    context,
                    message: 'Started again from today',
                    onUndo: () => ref.read(promiseServiceProvider).delete(id),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.ref});
  final WidgetRef ref;

  Future<void> _start(BuildContext context, String s) async {
    HapticFeedback.lightImpact();
    final service = ref.read(promiseServiceProvider);
    final id = await service.create(title: s);
    if (context.mounted) {
      AscentSnackBar.undo(
        context,
        message: 'Promise made: $s, 21 days',
        onUndo: () => service.delete(id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s8,
        AppSpace.s16,
        AppSpace.s40,
      ),
      children: [
        Text(
          'Keep your word to yourself',
          style: AscentTextStyles.greeting.copyWith(
            color: t.label,
            fontSize: 24,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'One small daily promise builds trust in yourself, one evening '
          'at a time.',
          style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: AppSpace.s20),
        const PromiseGuide(),
        const SizedBox(height: AppSpace.s20),
        Text(
          'START WITH ONE OF THESE',
          style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
        ),
        const SizedBox(height: 8),
        for (final s in promiseStarters)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AscentButton.secondary(
              key: ValueKey('promise_starter_$s'),
              label: s,
              icon: Icons.add_rounded,
              expanded: true,
              onPressed: () => _start(context, s),
            ),
          ),
        const SizedBox(height: AppSpace.s12),
        AscentButton.primary(
          key: const ValueKey('promise_make'),
          label: 'Write my own promise',
          expanded: true,
          onPressed: () => showPromiseSheet(context),
        ),
      ],
    );
  }
}

const _guideKey = 'promise_guide_dismissed_v1';

/// The guide stays until it is dismissed or the promises have a few
/// answered days, by when the flow is familiar.
bool _showGuide(WidgetRef ref, List<PromiseView> active) {
  if (ref.watch(sharedPreferencesProvider).getBool(_guideKey) ?? false) {
    return false;
  }
  final answered = active.fold<int>(
    0,
    (n, p) => n + p.progress.kept + p.progress.missed,
  );
  return answered < 3;
}
