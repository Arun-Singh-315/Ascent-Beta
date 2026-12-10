import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/health/health_connect.dart';
import '../../core/health/health_providers.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';

/// Health Connect: off until the person turns it on here. Then Ascent
/// reads steps and sleep, and adds the water you log, so other health
/// apps see it. Health Connect also opens this page to explain why.
class HealthConnectScreen extends ConsumerWidget {
  const HealthConnectScreen({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool on) async {
    final health = ref.read(healthConnectProvider);
    if (!on) {
      await ref.read(healthOnProvider.notifier).set(false);
      try {
        await health.revoke();
      } catch (_) {
        /* Already gone. */
      }
      return;
    }
    final given = await health.request();
    if (given.isEmpty) {
      if (context.mounted) {
        AscentSnackBar.show(
          context,
          message: 'Nothing was allowed. You can try again any time.',
        );
      }
      return;
    }
    await ref.read(healthOnProvider.notifier).set(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final on = ref.watch(healthOnProvider);
    final today = ref.watch(healthTodayProvider);
    final bottom = MediaQuery.paddingOf(context).bottom;
    Color tint(Color c) => PillarTints.adapt(c, dark: dark);

    Widget body(HealthToday h) {
      if (h.status == HealthStatus.unavailable) {
        return const Center(
          child: EmptyState(
            key: ValueKey('health_unavailable'),
            icon: AppIcons.favoriteOutline,
            title: 'Health Connect isn’t on this phone',
            subtitle:
                'It needs Android 8 or later. Everything in Ascent works '
                'the same without it.',
          ),
        );
      }
      final access = h.access;
      String allowed(HealthAccess a, String yes) =>
          access.contains(a) ? yes : 'Not allowed';
      return ListView(
        key: const ValueKey('health_list'),
        padding: EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s24 + bottom,
        ),
        children: [
          Text(
            'Ascent reads your steps and sleep, and adds the water you log '
            'so your other health apps see it. Nothing leaves this phone.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          ),
          const SizedBox(height: AppSpace.s16),
          if (h.status == HealthStatus.needsInstall)
            AscentButton.primary(
              key: const ValueKey('health_install'),
              label: 'Get Health Connect',
              expanded: true,
              onPressed: () => ref.read(healthConnectProvider).open(),
            )
          else ...[
            GroupedList(
              rows: [
                AscentSwitchRow(
                  key: const ValueKey('health_switch'),
                  title: 'Use Health Connect',
                  helper: on ? null : 'You choose what to share next',
                  value: on,
                  onChanged: (v) => _toggle(context, ref, v),
                ),
              ],
            ),
            if (on) ...[
              const SizedBox(height: AppSpace.s24),
              GroupedList(
                rows: [
                  GroupedRow(
                    key: const ValueKey('health_steps'),
                    leading: GroupedRow.tile(
                      context,
                      AppIcons.directionsWalk,
                      color: tint(PillarTints.live),
                    ),
                    title: 'Steps today',
                    subtitle: allowed(
                      HealthAccess.steps,
                      h.steps == null || h.steps == 0
                          ? '–'
                          : NumberFormat.decimalPattern(
                              'en_IN',
                            ).format(h.steps),
                    ),
                  ),
                  GroupedRow(
                    key: const ValueKey('health_sleep'),
                    leading: GroupedRow.tile(
                      context,
                      AppIcons.bedtime,
                      color: tint(PillarTints.plan),
                    ),
                    title: 'Last night',
                    subtitle: allowed(
                      HealthAccess.sleep,
                      h.sleepMinutes == null || h.sleepMinutes == 0
                          ? '–'
                          : '${sleepText(h.sleepMinutes!)} asleep',
                    ),
                  ),
                  GroupedRow(
                    key: const ValueKey('health_water'),
                    leading: GroupedRow.tile(
                      context,
                      AppIcons.waterDrop,
                      color: tint(PillarTints.water),
                    ),
                    title: 'Water',
                    subtitle: allowed(
                      HealthAccess.water,
                      'What you log here is added',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              AscentButton.ghost(
                key: const ValueKey('health_open'),
                label: 'Choose what to share',
                icon: AppIcons.openInNew,
                expanded: true,
                onPressed: () {
                  AscentHaptics.selectionClick();
                  ref.read(healthConnectProvider).open();
                },
              ),
            ],
          ],
        ],
      );
    }

    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Health Connect',
        backgroundColor: Colors.transparent,
        body: today.when(
          skipLoadingOnReload: true,
          loading: () => const ListSkeleton(),
          error: (_, _) => body(
            const HealthToday(status: HealthStatus.unavailable, access: {}),
          ),
          data: body,
        ),
      ),
    );
  }
}
