import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/notifications/reminder_alert_sync.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/habit_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/services/routine_from_habit.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_small_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';

/// One quiet line under Today when a to-do keeps landing on the same
/// weekdays: "You do Gym on Mon and Wed, usually 7 am", with Make it a
/// routine (Undo) and Not now (hidden for 30 days). Nothing otherwise.
class RoutineSuggestionRow extends ConsumerStatefulWidget {
  const RoutineSuggestionRow({super.key});

  @override
  ConsumerState<RoutineSuggestionRow> createState() =>
      _RoutineSuggestionRowState();
}

class _RoutineSuggestionRowState extends ConsumerState<RoutineSuggestionRow> {
  bool _busy = false;

  Future<void> _make(RoutineSuggestion s) async {
    if (_busy) return;
    setState(() => _busy = true);
    final db = ref.read(databaseProvider);
    final service = RoutineFromHabit(db);
    try {
      final receipt = await service.create(s);
      AscentHaptics.lightImpact();
      if (receipt.reminderIds.isNotEmpty) {
        ReminderAlertSync.device(
          db,
        ).sync(ids: receipt.reminderIds, onlyPending: true).ignore();
      }
      ref.invalidate(routineSuggestionProvider);
      if (!mounted) return;
      AscentSnackBar.show(
        context,
        message: '${s.title} is now a routine ${s.daysLabel}',
        actionLabel: 'Undo',
        onAction: () async {
          await service.undo(receipt);
          for (final id in receipt.reminderIds) {
            NotificationService.instance.cancelChecked(id).ignore();
          }
          ref.invalidate(routineSuggestionProvider);
        },
      );
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not make that a routine. Nothing changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(routineSuggestionProvider).value;
    if (s == null) return const SizedBox.shrink();
    final t = context.tokens;
    return Container(
      key: const ValueKey('routine_suggestion'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
      decoration: BoxDecoration(
        color: t.actionTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(AppIcons.repeat, size: 16, color: t.action),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'You do ${s.title} ${s.daysLabel}, usually ${s.timeLabel}.',
                  style: AscentTextStyles.row.copyWith(color: t.label),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              AscentSmallButton.ghost(
                key: const ValueKey('routine_suggestion_skip'),
                label: 'Not now',
                onPressed: _busy
                    ? null
                    : () => skipRoutineSuggestion(ref, s.title),
              ),
              AscentSmallButton.filled(
                key: const ValueKey('routine_suggestion_make'),
                label: 'Make it a routine',
                onPressed: _busy ? null : () => _make(s),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
