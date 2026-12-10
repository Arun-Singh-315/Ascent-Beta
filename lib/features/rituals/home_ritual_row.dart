import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../core/health/health_connect.dart';
import '../../core/health/health_providers.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/grouped_list.dart';
import 'day_ritual.dart';

/// One quiet row under Now: the morning brief before noon, the evening
/// review after six. Opening or dismissing it hides it until tomorrow.
class HomeRitualRow extends ConsumerWidget {
  const HomeRitualRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ritual = ref.watch(dayRitualProvider);
    if (ritual == null) return const SizedBox.shrink();
    final t = context.tokens;
    final morning = ritual == DayRitual.morningBrief;
    // With Health Connect on, the brief opens with last night's sleep.
    final slept = morning && ref.watch(healthOnProvider)
        ? ref.watch(healthTodayProvider).value?.sleepMinutes
        : null;
    void seen() => ref.read(ritualSeenProvider.notifier).mark(ritual);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: GroupedList(
        rows: [
          GroupedRow(
            key: ValueKey(morning ? 'home_ritual_brief' : 'home_ritual_review'),
            leading: GroupedRow.tile(
              context,
              morning ? AppIcons.wbSunny : AppIcons.nightlightRound,
              color: morning ? t.warning : t.action,
            ),
            title: morning ? 'Your morning brief' : 'Review your day',
            subtitle: morning
                ? (slept != null && slept > 0
                      ? 'You slept ${sleepText(slept)} · hear your day'
                      : 'Hear your day in 30 seconds')
                : 'What got done, what moves to tomorrow',
            trailing: AscentButton.icon(
              icon: AppIcons.close,
              tooltip: 'Not today',
              semanticLabel: 'Not today',
              onPressed: () {
                AscentHaptics.selectionClick();
                seen();
              },
            ),
            onTap: () {
              AscentHaptics.selectionClick();
              seen();
              context.push(morning ? '/briefing' : '/review');
            },
          ),
        ],
      ),
    );
  }
}
