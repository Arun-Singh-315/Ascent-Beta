import '../../core/services/haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/health/health_providers.dart';
import '../../core/insights/weekly_insights.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../money/money_format.dart';

final weekServiceProvider = Provider<WeekService>(
  (ref) => WeekService(
    ref.watch(databaseProvider),
    health: ref.watch(healthOnProvider)
        ? ref.watch(healthConnectProvider)
        : null,
  ),
);

/// The numbers for a week [offset] weeks back (0 = this week so far) and
/// the matching stretch of the week before it.
final weekNumbersProvider = FutureProvider.autoDispose
    .family<(WeekWindow, WeekNumbers, WeekNumbers), int>((ref, offset) async {
      final service = ref.watch(weekServiceProvider);
      final w = WeekWindow.of(service.clock(), offset: offset);
      final (now, before) = await service.load(w);
      return (w, now, before);
    });

/// Your week: one calm line per area (to-dos, medicine, water, focus,
/// money, promises), each next to last week. Only areas with data show.
class YourWeekScreen extends ConsumerStatefulWidget {
  const YourWeekScreen({super.key});

  @override
  ConsumerState<YourWeekScreen> createState() => _YourWeekScreenState();
}

class _YourWeekScreenState extends ConsumerState<YourWeekScreen> {
  int _offset = 0;

  static (IconData, Color, String, String) _look(WeekArea a) => switch (a) {
    WeekArea.things => (
      AppIcons.taskAlt,
      PillarTints.plan,
      'To-dos',
      AscentTabs.things,
    ),
    WeekArea.medicine => (
      AppIcons.medication,
      PillarTints.live,
      'Medicine',
      '/medicine',
    ),
    WeekArea.water => (
      AppIcons.waterDrop,
      PillarTints.water,
      'Water',
      '/hydration',
    ),
    WeekArea.steps => (
      AppIcons.directionsWalk,
      PillarTints.live,
      'Steps',
      '/health',
    ),
    WeekArea.sleep => (AppIcons.bedtime, PillarTints.plan, 'Sleep', '/health'),
    WeekArea.focus => (AppIcons.timer, PillarTints.grow, 'Focus', '/focus'),
    WeekArea.money => (AppIcons.payments, PillarTints.money, 'Money', '/money'),
    WeekArea.promises => (
      AppIcons.handshake,
      PillarTints.promise,
      'Promises',
      '/promises',
    ),
  };

  void _move(int by) {
    AscentHaptics.selectionClick();
    setState(() => _offset = (_offset + by).clamp(0, 52));
  }

  String _title(WeekWindow w) => switch (_offset) {
    0 => 'This week so far',
    1 => 'Last week',
    _ =>
      '${DateFormat('d MMM').format(w.from)} – '
          '${DateFormat('d MMM').format(w.to.subtract(const Duration(days: 1)))}',
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final data = ref.watch(weekNumbersProvider(_offset));
    final bottom = MediaQuery.paddingOf(context).bottom;

    Widget header(WeekWindow? w) => Row(
      children: [
        AscentButton.icon(
          key: const ValueKey('your_week_previous'),
          icon: AppIcons.chevronLeft,
          tooltip: 'Previous week',
          onPressed: _offset >= 52 ? null : () => _move(1),
        ),
        Expanded(
          child: Text(
            w == null ? '' : _title(w),
            key: const ValueKey('your_week_title'),
            textAlign: TextAlign.center,
            style: AscentTextStyles.section.copyWith(color: t.label),
          ),
        ),
        AscentButton.icon(
          key: const ValueKey('your_week_next'),
          icon: AppIcons.chevronRight,
          tooltip: 'Next week',
          onPressed: _offset == 0 ? null : () => _move(-1),
        ),
      ],
    );

    return AscentBackdrop(
      child: AscentScaffold(
        title: 'Your week',
        backgroundColor: Colors.transparent,
        body: data.when(
          loading: () => const ListSkeleton(),
          error: (_, _) => const Center(
            child: EmptyState(
              icon: AppIcons.insights,
              title: 'Could not add up this week',
              subtitle: 'Your data is fine. Try again in a moment.',
            ),
          ),
          data: (d) {
            final (w, now, before) = d;
            final lines = weekLines(now, before, money: (m) => inr(m / 100));
            return ListView(
              key: const ValueKey('your_week_list'),
              padding: EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s8,
                AppSpace.s16,
                AppSpace.s24 + bottom,
              ),
              children: [
                header(w),
                const SizedBox(height: AppSpace.s12),
                if (lines.isEmpty)
                  const EmptyState(
                    key: ValueKey('your_week_empty'),
                    icon: AppIcons.insights,
                    title: 'Your week will show here',
                    subtitle:
                        'Finish a to-do, log water or take a dose, and '
                        'this page sums up your week next to the last one.',
                  )
                else
                  GroupedList(
                    rows: [
                      for (final l in lines)
                        () {
                          final (icon, tint, name, route) = _look(l.area);
                          return GroupedRow(
                            key: ValueKey('your_week_${l.area.name}'),
                            leading: GroupedRow.tile(
                              context,
                              icon,
                              color: PillarTints.adapt(tint, dark: dark),
                            ),
                            title: l.value,
                            subtitle: [name, ?l.detail, ?l.before].join(' · '),
                            onTap: () {
                              AscentHaptics.selectionClick();
                              if (route == AscentTabs.things) {
                                context.go(route);
                              } else {
                                context.push(route);
                              }
                            },
                          );
                        }(),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
