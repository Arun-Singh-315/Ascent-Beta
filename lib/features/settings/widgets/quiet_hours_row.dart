import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/notifications/notification_copy.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_switch_row.dart';

/// Quiet hours: on or off, and from when to when.
class QuietHoursRow extends ConsumerWidget {
  const QuietHoursRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final quiet = ref.watch(quietHoursProvider);
    final set = ref.read(quietHoursProvider.notifier).set;

    Future<void> pick(bool start) async {
      final now = start ? quiet.from : quiet.to;
      final picked = await showAscentTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60),
        helpText: start ? 'Quiet from' : 'Quiet until',
      );
      if (picked == null) return;
      final minute = picked.hour * 60 + picked.minute;
      await set(
        start ? quiet.copyWith(from: minute) : quiet.copyWith(to: minute),
      );
    }

    Widget time(String key, int minute, bool start) => AscentButton.ghost(
      key: ValueKey(key),
      compact: true,
      label: notifyClock(DateTime(2000, 1, 1, 0, minute)),
      onPressed: () => pick(start),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AscentSwitchRow(
          key: const ValueKey('quiet_hours_on'),
          title: 'Quiet hours',
          helper: 'Only medicine and alarms ring. The rest arrives silently.',
          value: quiet.on,
          onChanged: (on) => set(quiet.copyWith(on: on)),
        ),
        if (quiet.on)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              time('quiet_from', quiet.from, true),
              Text(
                'to',
                style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
              ),
              time('quiet_to', quiet.to, false),
            ],
          ),
      ],
    );
  }
}
