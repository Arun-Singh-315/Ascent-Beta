import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/utils/time_groups.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/calm_groups.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/skeleton_shimmer.dart';

final _allWaterProvider = StreamProvider.autoDispose<List<WaterLog>>(
  (ref) => ref.watch(waterDaoProvider).watchAllWaterLogs(),
);

String _ml(num n) => '${NumberFormat.decimalPattern().format(n.round())} ml';

/// One day's water.
typedef WaterDay = ({DateTime day, int ml, List<WaterLog> drinks});

/// [logs] as days, newest first, only the last [days] when given.
List<WaterDay> waterDays(List<WaterLog> logs, DateTime now, {int? days}) {
  final from = days == null
      ? null
      : DateTime(now.year, now.month, now.day - days + 1);
  final by = <DateTime, List<WaterLog>>{};
  for (final l in logs) {
    final d = DateTime(l.date.year, l.date.month, l.date.day);
    if (from != null && d.isBefore(from)) continue;
    (by[d] ??= []).add(l);
  }
  return [
    for (final e in by.entries)
      (
        day: e.key,
        ml: e.value.fold(0, (a, l) => a + l.amountMl),
        drinks: e.value..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
      ),
  ]..sort((a, b) => b.day.compareTo(a.day));
}

enum _Span {
  week('Last 7 days', 7),
  month('Last 30 days', 30),
  all('All', null);

  const _Span(this.label, this.days);
  final String label;
  final int? days;
}

/// Every day of water: average, best and how many days, then a row a day.
class WaterHistoryScreen extends ConsumerStatefulWidget {
  const WaterHistoryScreen({super.key});

  @override
  ConsumerState<WaterHistoryScreen> createState() => _WaterHistoryScreenState();
}

class _WaterHistoryScreenState extends ConsumerState<WaterHistoryScreen> {
  _Span _span = _Span.month;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final now = DateTime.now();
    return AscentScaffold(
      title: 'Water history',
      showFeatureHelp: false,
      body: ref
          .watch(_allWaterProvider)
          .when(
            loading: () => const ListSkeleton(),
            error: (_, _) => Center(
              child: AscentButton.ghost(
                label: 'Couldn’t load your water. Try again',
                onPressed: () => ref.invalidate(_allWaterProvider),
              ),
            ),
            data: (logs) {
              final days = waterDays(logs, now, days: _span.days);
              final total = days.fold(0, (a, d) => a + d.ml);
              final best = days.fold(0, (a, d) => d.ml > a ? d.ml : a);
              return CustomScrollView(
                key: const ValueKey('water_history'),
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(AppSpace.s16),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: CalmSummary(
                            numbers: [
                              (
                                days.isEmpty ? '–' : _ml(total / days.length),
                                'A day, on average',
                              ),
                              (days.isEmpty ? '–' : _ml(best), 'Best day'),
                              ('${days.length}', 'Days logged'),
                            ],
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpace.s12,
                            ),
                            child: Wrap(
                              spacing: AppSpace.s8,
                              runSpacing: AppSpace.s8,
                              children: [
                                for (final s in _Span.values)
                                  AppChip(
                                    key: ValueKey('water_span_${s.name}'),
                                    label: s.label,
                                    height: 44,
                                    isSelected: _span == s,
                                    onTap: () {
                                      AscentHaptics.selectionClick();
                                      setState(() => _span = s);
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (days.isEmpty)
                          const SliverToBoxAdapter(
                            child: EmptyState.inline(
                              icon: AppIcons.waterDrop,
                              title: 'No water logged in this time',
                            ),
                          ),
                        CalmGroups(
                          groups: [
                            for (final g in groupByTime(
                              days,
                              (d) => d.day,
                              now,
                            ))
                              CalmGroup(
                                id: g.id,
                                title: g.title,
                                count: g.items.length,
                                row: (context, i) {
                                  final d = g.items[i];
                                  final n = d.drinks.length;
                                  return GroupedRow(
                                    key: ValueKey(
                                      'water_day_${DateFormat('yyyy-MM-dd').format(d.day)}',
                                    ),
                                    title: DateFormat(
                                      'EEE d MMM',
                                    ).format(d.day),
                                    subtitle: n == 1 ? '1 drink' : '$n drinks',
                                    trailing: GroupedRow.value(
                                      context,
                                      _ml(d.ml),
                                      color: t.water,
                                    ),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            WaterDayScreen(day: d.day),
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }
}

/// One day: every drink, each with Delete (and Undo).
class WaterDayScreen extends ConsumerWidget {
  const WaterDayScreen({super.key, required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final found = waterDays(
      ref.watch(_allWaterProvider).value ?? const [],
      DateTime.now(),
    ).where((d) => d.day == day).firstOrNull;
    final drinks = found?.drinks ?? const <WaterLog>[];
    return AscentScaffold(
      title: DateFormat('EEEE d MMMM').format(day),
      showFeatureHelp: false,
      body: CustomScrollView(
        key: const ValueKey('water_day'),
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(AppSpace.s16),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: CalmSummary(
                    numbers: [
                      (_ml(found?.ml ?? 0), 'In all'),
                      ('${drinks.length}', 'Drinks'),
                    ],
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s12)),
                CalmGroups(
                  limit: 12,
                  groups: [
                    CalmGroup(
                      id: 'drinks',
                      title: 'Drinks',
                      count: drinks.length,
                      row: (context, i) {
                        final l = drinks[i];
                        return GroupedRow(
                          key: ValueKey('water_drink_${l.id}'),
                          title: _ml(l.amountMl),
                          subtitle: DateFormat(
                            'h:mm a',
                          ).format(l.timestamp).toLowerCase(),
                          trailing: IconButton(
                            key: ValueKey('water_delete_${l.id}'),
                            tooltip: 'Delete',
                            icon: Icon(AppIcons.deleteOutline, color: t.danger),
                            onPressed: () => deleteDrink(context, ref, l),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                if (drinks.isEmpty)
                  SliverToBoxAdapter(
                    child: Text(
                      'Nothing logged this day.',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Removes one drink, with Undo.
Future<void> deleteDrink(
  BuildContext context,
  WidgetRef ref,
  WaterLog log,
) async {
  AscentHaptics.lightImpact();
  final dao = ref.read(waterDaoProvider);
  await dao.deleteWater(log.id);
  if (!context.mounted) return;
  AscentSnackBar.undo(
    context,
    message: '${log.amountMl} ml removed',
    onUndo: () => dao.addWaterForDate(log.amountMl, log.timestamp),
  );
}
