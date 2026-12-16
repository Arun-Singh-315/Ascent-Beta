import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/travel_look.dart';
import 'plan_look.dart';

/// Trip screen: the next thing on the plan, or an invitation to make one.
class TripPlanCard extends ConsumerWidget {
  const TripPlanCard({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(tripPlanProvider(trip.id));
    if (v.isLoading && !v.hasValue) return const SizedBox.shrink();
    final p = v.value;
    // Nothing to plan once it's over.
    if (p == null && trip.ended) return const SizedBox.shrink();
    final now = DateTime.now();
    final next = p?.stops
        .where(
          (s) =>
              s.doneAt == null &&
              s.day != null &&
              s.startMin != null &&
              s.day!
                  .add(Duration(minutes: s.startMin! + (s.minutes ?? 60)))
                  .isAfter(now),
        )
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s8),
      child: Material(
        color: context.travel.leafTint,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TravelRow(
            key: const ValueKey('trip_plan'),
            line: false,
            leading: next?.photo == null
                ? const TravelIcon(AppIcons.mapFold, tone: TravelTone.leaf)
                : PhotoThumb(next!.photo, size: 42),
            title: p == null
                ? 'Plan your days'
                : next == null
                ? countOf(p.stops.length, 'place')
                : 'Next: ${next.name}',
            sub: p == null
                ? 'Places to see, in the best order'
                : next == null
                ? 'Your days'
                : '${planDay.format(next.day!)}, ${clock(next.startMin!)}',
            end: Icon(
              AppIcons.arrowForward,
              size: 20,
              color: context.travel.leafInk,
            ),
            onTap: () => context.open(
              p == null
                  ? '/travel/plan?trip=${trip.id}&q=${Uri.encodeComponent(trip.trip.name)}'
                  : '/travel/plan/days?id=${trip.id}',
            ),
          ),
        ),
      ),
    );
  }
}
