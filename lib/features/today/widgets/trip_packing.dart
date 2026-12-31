import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';

/// The trip whose bags are worth packing now: the soonest one leaving within
/// three days.
TripView? tripToPack(List<TripView> trips, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final soon = [
    for (final t in trips)
      if (t.trip.startDay case final s?)
        if (!t.ended &&
            s.isAfter(today) &&
            !s.isAfter(DateTime(today.year, today.month, today.day + 3)))
          t,
  ]..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
  return soon.firstOrNull;
}

/// A trip's bags in Things, in the days before it leaves. The same list as
/// in Travel: ticking here ticks there.
class TripPacking extends ConsumerWidget {
  const TripPacking({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bags = [
      for (final c
          in ref.watch(tripChecksProvider(trip.id)).value ??
              const <TripCheckRow>[])
        if (c.phase == CheckPhase.bags.name) c,
    ];
    final open = bags.where((c) => c.doneAt == null).toList();
    if (open.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    return Padding(
      key: const ValueKey('things_packing'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Material(
        color: t.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: t.separator),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const ValueKey('things_packing_all'),
                onTap: () =>
                    context.open('/travel/checklist?id=${trip.id}&tab=pack'),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pack for ${trip.trip.name}',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${bags.length - open.length} of ${bags.length}',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                      Icon(
                        AppIcons.chevronRight,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                ),
              ),
              for (final c in open.take(3))
                MergeSemantics(
                  child: Semantics(
                    checked: false,
                    child: InkWell(
                      key: ValueKey('things_pack_${c.id}'),
                      onTap: () => _tick(context, ref, c),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Icon(
                              AppIcons.radioButtonUnchecked,
                              size: 22,
                              color: t.labelTertiary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                c.title,
                                style: AscentTextStyles.body.copyWith(
                                  color: t.label,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _tick(
    BuildContext context,
    WidgetRef ref,
    TripCheckRow c,
  ) async {
    AscentHaptics.lightImpact();
    final s = ref.read(tripCheckServiceProvider);
    await s.tick(c.id, done: true);
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: '${c.title}, packed',
      onUndo: () => s.tick(c.id, done: false),
    );
  }
}
