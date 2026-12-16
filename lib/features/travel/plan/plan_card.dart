import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/travel_look.dart';
import '../ready/ready_screen.dart' show readyCount;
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
    // On the road the page itself says what's next.
    final live = trip.isLive(now);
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
    final days = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: TravelRow(
        key: const ValueKey('trip_plan'),
        line: p != null && !trip.ended,
        leading: next?.photo == null
            ? const TravelIcon(AppIcons.mapFold, tone: TravelTone.leaf)
            : PhotoThumb(next!.photo, size: 42),
        title: p == null
            ? 'Plan your days'
            : next == null || live
            ? countOf(p.stops.length, 'place')
            : 'Next: ${next.name}',
        sub: p == null
            ? 'Places to see, in the best order'
            : next == null || live
            ? 'Your days, one by one'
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
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s8),
      child: Material(
        color: context.travel.leafTint,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            days,
            // On the road Lists has its own button.
            if (p != null && !trip.ended && !live) _Ready(plan: p),
          ],
        ),
      ),
    );
  }
}

/// What's left before leaving; once there, the day's small list.
class _Ready extends ConsumerWidget {
  const _Ready({required this.plan});
  final TripPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final before = DateTime.now().isBefore(plan.start);
    final checks = ref.watch(tripChecksProvider(plan.id)).value ?? const [];
    final (done, all) = readyCount(plan, checks);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: TravelRow(
        key: const ValueKey('trip_ready'),
        line: false,
        leading: const TravelIcon(AppIcons.checkCircle, tone: TravelTone.honey),
        title: before ? 'Get ready' : 'Lists',
        sub: before
            ? all == 0
                  ? 'Tickets, bags and home'
                  : '$done of $all done'
            : 'Small things for today and going home',
        end: Icon(
          AppIcons.arrowForward,
          size: 20,
          color: context.travel.leafInk,
        ),
        onTap: () => context.open(
          '/travel/plan/${before ? 'ready' : 'lists'}?id=${plan.id}',
        ),
      ),
    );
  }
}
