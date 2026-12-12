import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/medicine_moments.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/occurrences/dose_alarm_sync.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_snack_bar.dart';

/// When to be reminded to buy more: 6 pm today, or 10 am tomorrow once
/// 6 pm has passed.
DateTime buyReminderTime(DateTime now) => now.hour < 17
    ? DateTime(now.year, now.month, now.day, 18)
    : DateTime(now.year, now.month, now.day + 1, 10);

/// Only what needs a hand, above today's doses: a medicine running low
/// (with "Remind me to buy") and a course ending soon. Nothing at all when
/// all is well.
class MedicineHeadsUp extends ConsumerWidget {
  const MedicineHeadsUp({super.key, required this.medicines, this.clock});
  final List<Medicine> medicines;

  /// For tests; the real time otherwise.
  final DateTime? clock;

  Future<void> _remindToBuy(
    BuildContext context,
    WidgetRef ref,
    Medicine m,
  ) async {
    final db = ref.read(databaseProvider);
    final at = buyReminderTime(clock ?? DateTime.now());
    final id = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: 'Buy ${m.name}',
        scheduledAt: at,
        alertSyncPending: const Value(true),
      ),
    );
    final r = await db.reminderDao.getReminderById(id);
    if (r != null) {
      try {
        await scheduleReminderOnDevice(db, r);
      } catch (_) {
        // Saved; it is scheduled on the next sync.
      }
    }
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message:
          'I’ll remind you to buy ${m.name} ${DateFormat('EEE h:mm a').format(at).replaceAll('AM', 'am').replaceAll('PM', 'pm')}',
      onUndo: () => db.reminderDao.deleteReminder(id),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final now = clock ?? DateTime.now();
    final low = runningLow(medicines, now);
    final ending = endingSoon(medicines, now);
    if (low.isEmpty && ending.isEmpty) return const SizedBox.shrink();
    final today = DateTime(now.year, now.month, now.day);
    String endsOn(DateTime d) => switch (d.difference(today).inDays) {
      0 => 'ends today',
      1 => 'ends tomorrow',
      _ => 'ends ${DateFormat('EEE').format(d)}',
    };
    Widget line({
      required Key key,
      required IconData icon,
      required Color tint,
      required String text,
      Widget? action,
    }) => ConstrainedBox(
      key: key,
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AscentTextStyles.meta.copyWith(color: t.label),
            ),
          ),
          ?action,
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AscentCard.solid(
        key: const ValueKey('medicine_heads_up'),
        padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
        child: Column(
          children: [
            for (final (m, left) in low.take(3))
              line(
                key: ValueKey('medicine_low_${m.id}'),
                icon: AppIcons.warningAmber,
                tint: t.warning,
                text: left <= 0
                    ? '${m.name} has run out'
                    : '${m.name} runs out in $left ${left == 1 ? 'day' : 'days'}',
                action: AscentButton.ghost(
                  key: ValueKey('medicine_buy_${m.id}'),
                  compact: true,
                  label: 'Remind me to buy',
                  onPressed: () => _remindToBuy(context, ref, m),
                ),
              ),
            for (final (m, end) in ending.take(3))
              line(
                key: ValueKey('medicine_ending_${m.id}'),
                icon: AppIcons.eventAvailable,
                tint: t.labelSecondary,
                text: '${m.name} ${endsOn(end)}',
              ),
          ],
        ),
      ),
    );
  }
}

/// "Keep reminding until taken": a dose not marked taken reminds again 15
/// and 30 minutes later. On unless turned off here.
class KeepRemindingSwitch extends ConsumerStatefulWidget {
  const KeepRemindingSwitch({super.key});

  @override
  ConsumerState<KeepRemindingSwitch> createState() =>
      _KeepRemindingSwitchState();
}

class _KeepRemindingSwitchState extends ConsumerState<KeepRemindingSwitch> {
  late bool _on =
      ref
          .read(sharedPreferencesProvider)
          .getBool(DoseAlarmSync.keepRemindingKey) ??
      true;

  Future<void> _set(bool on) async {
    setState(() => _on = on);
    await ref
        .read(sharedPreferencesProvider)
        .setBool(DoseAlarmSync.keepRemindingKey, on);
    try {
      await DoseAlarmSync.device(ref.read(databaseProvider)).sync();
    } catch (_) {
      // Saved; the next sync applies it.
    }
  }

  @override
  Widget build(BuildContext context) => AscentSwitchRow(
    key: const ValueKey('medicine_keep_reminding'),
    title: 'Keep reminding until taken',
    helper: 'Again 15 and 30 min later if a dose isn’t marked',
    value: _on,
    onChanged: _set,
  );
}
