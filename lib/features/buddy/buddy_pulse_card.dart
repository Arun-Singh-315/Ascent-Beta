import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/router.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/buddy_follow_ups.dart';
import '../../core/buddy/buddy_pulse.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// How today is going, read from the device. Works offline and with no key.
final buddyPulseProvider = FutureProvider.autoDispose<BuddyPulse>(
  (ref) => BuddyBrain(ref.watch(databaseProvider)).pulse(),
);

/// "Right now": the buddy's few nudges for this moment, each with one action
/// that works on the spot (Done / Not yet, Find a time, Add 250 ml), all with
/// Undo. [onPlan] asks the buddy to plan the day; without it the button
/// opens Things.
class BuddyPulseCard extends ConsumerWidget {
  const BuddyPulseCard({super.key, this.onPlan, this.quietWhenEmpty = false});
  final VoidCallback? onPlan;

  /// Shows nothing when there is nothing to nudge about.
  final bool quietWhenEmpty;

  static IconData _icon(NudgeKind k) => switch (k) {
    NudgeKind.followUp => AppIcons.checklist,
    NudgeKind.slipped || NudgeKind.late => AppIcons.eventRepeat,
    NudgeKind.dose => AppIcons.medication,
    NudgeKind.water => AppIcons.waterDrop,
    NudgeKind.allDone => AppIcons.checkCircle,
    NudgeKind.nextUp || NudgeKind.empty => AppIcons.schedule,
  };

  static Color _tint(AscentTokens t, NudgeKind k) => switch (k) {
    NudgeKind.followUp || NudgeKind.slipped || NudgeKind.late => t.warning,
    NudgeKind.dose => t.care,
    NudgeKind.water => t.water,
    NudgeKind.allDone => t.success,
    NudgeKind.nextUp || NudgeKind.empty => t.action,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final pulse = ref.watch(buddyPulseProvider).value;
    if (pulse == null) return const SizedBox.shrink();
    final nudges = nudgesFor(pulse);
    if (quietWhenEmpty && nudges.every((n) => n.kind == NudgeKind.empty)) {
      return const SizedBox.shrink();
    }
    return Container(
      key: const ValueKey('buddy_pulse'),
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'RIGHT NOW',
            style: AscentTextStyles.eyebrow.copyWith(color: t.labelTertiary),
          ),
          for (final (i, n) in nudges.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: t.separator),
            _Row(
              nudge: n,
              icon: _icon(n.kind),
              tint: _tint(t, n.kind),
              onAct: n.action == null ? null : () => _act(context, ref, n),
              onLater: n.kind == NudgeKind.followUp
                  ? () => _later(context, ref, n)
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _act(BuildContext context, WidgetRef ref, BuddyNudge n) async {
    final db = ref.read(databaseProvider);
    final brain = BuddyBrain(db);
    AscentHaptics.lightImpact();
    void refresh() => ref.invalidate(buddyPulseProvider);
    switch (n.kind) {
      case NudgeKind.followUp:
        final before = await brain.followUps.answer(
          n.followUpId!,
          FollowUpStatus.done,
        );
        refresh();
        if (!context.mounted || before == null) return;
        AscentSnackBar.undo(
          context,
          message: 'Nice, that’s done',
          onUndo: () async {
            await brain.followUps.restore(before);
            refresh();
          },
        );
      case NudgeKind.slipped || NudgeKind.late:
        final times = await brain.proposeTimes(n.taskIds);
        if (times.isEmpty) return;
        final old = await brain.applyTimes(times);
        refresh();
        if (!context.mounted) return;
        final first = times.values.reduce((a, b) => a.isBefore(b) ? a : b);
        AscentSnackBar.undo(
          context,
          message:
              'Moved ${times.length} ${times.length == 1 ? 'to-do' : 'to-dos'}'
              ', first at ${DateFormat('h:mm a').format(first)}',
          onUndo: () async {
            await brain.undoTimes(old);
            refresh();
          },
        );
      case NudgeKind.water:
        final id = await db.waterDao.addWater(250);
        refresh();
        if (!context.mounted) return;
        AscentSnackBar.undo(
          context,
          message: 'Added 250 ml',
          onUndo: () async {
            await db.waterDao.deleteWater(id);
            refresh();
          },
        );
      case NudgeKind.dose:
        await context.push(AscentRoutes.medicine);
        refresh();
      case NudgeKind.empty:
        if (onPlan != null) {
          onPlan!();
        } else {
          context.go(AscentRoutes.things);
        }
      case NudgeKind.nextUp || NudgeKind.allDone:
        break;
    }
  }

  /// "Not yet": ask again in two hours.
  Future<void> _later(BuildContext context, WidgetRef ref, BuddyNudge n) async {
    AscentHaptics.selectionClick();
    final f = BuddyFollowUps(ref.read(databaseProvider));
    final again = DateTime.now().add(const Duration(hours: 2));
    final before = await f.answer(
      n.followUpId!,
      FollowUpStatus.notYet,
      askAgainAt: again,
    );
    ref.invalidate(buddyPulseProvider);
    if (!context.mounted || before == null) return;
    AscentSnackBar.undo(
      context,
      message: 'I’ll ask again at ${DateFormat('h:mm a').format(again)}',
      onUndo: () async {
        await f.restore(before);
        ref.invalidate(buddyPulseProvider);
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.nudge,
    required this.icon,
    required this.tint,
    this.onAct,
    this.onLater,
  });
  final BuddyNudge nudge;
  final IconData icon;
  final Color tint;
  final VoidCallback? onAct, onLater;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: tint),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nudge.title,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nudge.detail,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (onAct != null || onLater != null)
            Padding(
              padding: const EdgeInsets.only(left: 34, top: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  if (onAct != null)
                    AscentButton.tonal(
                      key: ValueKey('buddy_nudge_${nudge.kind.name}'),
                      label: nudge.action!,
                      compact: true,
                      onPressed: onAct,
                    ),
                  if (onLater != null)
                    AscentButton.ghost(
                      key: const ValueKey('buddy_nudge_later'),
                      label: 'Not yet',
                      compact: true,
                      onPressed: onLater,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
