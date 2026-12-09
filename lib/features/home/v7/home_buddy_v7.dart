import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/buddy/buddy_invite.dart';
import '../../../core/providers/local_day_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../../shared/widgets/panel_origin.dart';
import '../../buddy/buddy_pulse_card.dart';
import 'home_region.dart';

/// Buddy on Home: one line about the day, a question, and two ways to start
/// planning together. The chat grows out of this card.
class HomeBuddySection extends ConsumerWidget {
  const HomeBuddySection({super.key});

  /// Opens Buddy from [context]'s card, sending [prompt] when given.
  static void open(BuildContext context, {String? prompt}) {
    AscentHaptics.lightImpact();
    final origin = panelOriginOf(context);
    context.push(
      Uri(
        path: '/buddy',
        queryParameters: prompt == null ? null : {'prompt': prompt},
      ).toString(),
      extra: origin,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(localHourProvider);
    final t = context.tokens;
    final name = ref.watch(assistantNameProvider);
    final pulse = ref.watch(buddyPulseProvider).value;
    final invite = pulse == null ? null : buddyInvite(pulse);
    return HomeRegion(
      key: const ValueKey('home_buddy'),
      child: Builder(
        builder: (card) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              label: 'Open $name',
              excludeSemantics: true,
              child: AscentPressFeedback(
                child: GestureDetector(
                  key: const ValueKey('home_buddy_open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => open(card),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: t.label,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            AppIcons.autoAwesome,
                            size: 18,
                            color: t.surface,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: AscentTextStyles.label.copyWith(
                                  color: t.label,
                                ),
                              ),
                              Text(
                                invite?.line ?? 'Your buddy',
                                key: const ValueKey('home_buddy_line'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 20,
                          color: t.labelTertiary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              invite?.ask ?? 'Want to plan your day together?',
              style: AscentTextStyles.row.copyWith(color: t.label),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, (label, prompt))
                    in (invite?.starts ??
                            const [('Plan my day', 'Plan my day')])
                        .indexed)
                  i == 0
                      ? AscentButton.tonal(
                          key: ValueKey('home_buddy_start_$label'),
                          compact: true,
                          icon: AppIcons.autoAwesome,
                          label: label,
                          onPressed: () => open(card, prompt: prompt),
                        )
                      : AscentButton.ghost(
                          key: ValueKey('home_buddy_start_$label'),
                          compact: true,
                          label: label,
                          onPressed: () => open(card, prompt: prompt),
                        ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
