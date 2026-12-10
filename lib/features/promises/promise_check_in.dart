import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/promises/promise_providers.dart';
import '../../core/promises/promise_service.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_small_button.dart';
import 'promise_copy.dart';
import 'widgets/promise_hero.dart' show answerPromise;

/// Answers a promise for today. A missed day then asks, in one tap and
/// never required, what got in the way, so patterns can show later.
Future<void> answerPromiseWithReason(
  BuildContext context,
  WidgetRef ref,
  PromiseView view,
  String result,
) async {
  // The card that was tapped re-orders (answered cards move to the end) and
  // may be gone by the time the answer is saved, so the reason panel opens
  // from the app's root navigator instead.
  final host = Navigator.of(context, rootNavigator: true).context;
  final service = ref.read(promiseServiceProvider);
  await answerPromise(context, ref, view, result);
  if (result != 'missed' || !host.mounted) return;
  final reason = await showAscentSheet<String>(
    context: host,
    builder: (ctx) => _ReasonPanel(title: view.title),
  );
  if (reason == null) return;
  await service.setMissReason(view.id, DateTime.now(), reason);
}

class _ReasonPanel extends StatelessWidget {
  const _ReasonPanel({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'What got in the way?',
            style: AscentTextStyles.homeTitle.copyWith(color: t.label),
          ),
          const SizedBox(height: 4),
          Text(
            'Optional. It helps you spot patterns. No judgement.',
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s12),
          Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              for (final r in missReasons)
                AppChip(
                  key: ValueKey('miss_reason_$r'),
                  label: r,
                  onTap: () {
                    AscentHaptics.selectionClick();
                    Navigator.of(context).pop(r);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          AscentButton.ghost(
            key: const ValueKey('miss_reason_skip'),
            label: 'Skip',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Every promise still open today on one screen, each with its buttons.
Future<void> showCheckInAll(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const CheckInAll(),
      ),
    );

class CheckInAll extends ConsumerWidget {
  const CheckInAll({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final all = (ref.watch(homePromisesProvider).value ?? const [])
        .where((v) => v.isActive)
        .toList();
    final open = all.where((v) => !v.progress.answeredToday).length;
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: Row(
                children: [
                  AscentButton.icon(
                    icon: AppIcons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Check in',
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                  ),
                  Text(
                    open == 0 ? 'All answered' : '$open left',
                    key: const ValueKey('check_all_left'),
                    style: AscentTextStyles.meta.copyWith(
                      color: open == 0 ? t.success : t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  for (final v in all)
                    Container(
                      key: ValueKey('check_all_${v.id}'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: t.separator),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            v.title,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            '${promiseKindCopy(v.kind).question} · '
                            '${promiseDayLabel(v.progress)}',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _Answer(view: v),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: AscentButton.primary(
                key: const ValueKey('check_all_done'),
                label: 'Done',
                expanded: true,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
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
    final copy = promiseKindCopy(view.kind);
    if (p.answeredToday) {
      return Row(
        children: [
          Icon(
            p.keptToday ? AppIcons.checkCircle : AppIcons.nightsStay,
            size: 18,
            color: p.keptToday ? t.success : t.labelSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              p.keptToday ? copy.kept : 'Not today',
              style: AscentTextStyles.meta.copyWith(color: t.label),
            ),
          ),
          AscentSmallButton.ghost(
            label: 'Undo',
            onPressed: () => ref
                .read(promiseServiceProvider)
                .clearCheckIn(view.id, DateTime.now()),
          ),
        ],
      );
    }
    if (view.kind == PromiseKind.weekly) {
      return AscentSmallButton.filled(
        key: ValueKey('check_all_plus_${view.id}'),
        label: '+1 today',
        wide: true,
        onPressed: () => answerPromiseWithReason(context, ref, view, 'kept'),
      );
    }
    return Row(
      children: [
        Expanded(
          child: AscentSmallButton.filled(
            key: ValueKey('check_all_kept_${view.id}'),
            label: copy.kept,
            onPressed: () =>
                answerPromiseWithReason(context, ref, view, 'kept'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: AscentSmallButton(
            key: ValueKey('check_all_missed_${view.id}'),
            label: copy.missed,
            onPressed: () =>
                answerPromiseWithReason(context, ref, view, 'missed'),
          ),
        ),
      ],
    );
  }
}
