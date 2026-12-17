import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../booking/travel_look.dart';
import '../plan/plan_look.dart';
import '../travel_ui.dart' show tripDates;
import 'trip_journey.dart';

/// The trip on now or coming next, if Travel is on.
final tripAtHandProvider = Provider.autoDispose<TripView?>((ref) {
  if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)) {
    return null;
  }
  return tripsInPlay(
    ref.watch(tripsProvider).value ?? const [],
    DateTime.now(),
  ).firstOrNull;
});

/// That trip in one card: its photo, when it is and what it needs next.
/// Opens Travel, where everything about it is.
class TripAtHand extends ConsumerWidget {
  const TripAtHand({super.key, this.withinDays});

  /// Only when it is on or this close.
  final int? withinDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(tripAtHandProvider);
    if (t == null) return const SizedBox.shrink();
    final now = DateTime.now(), start = t.trip.startDay;
    if (withinDays case final n?
        when start == null || start.isAfter(now.add(Duration(days: n)))) {
      return const SizedBox.shrink();
    }
    final j = ref.watch(tripJourneyProvider(t.id));
    return TravelNote(
      key: const ValueKey('trip_at_hand'),
      tone: TravelTone.honey,
      onTap: () => context.open('/travel'),
      child: Row(
        children: [
          PhotoThumb(j?.plan?.row.photo, size: 54),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tripWhen(t, now), style: travelSmall(context)),
                Text(t.trip.name, style: travelHead(context, size: 18)),
                Text(
                  j == null
                      ? tripDates(t.trip.startDay, t.trip.endDay) ?? ''
                      : tripNextLine(j),
                  style: travelSmall(
                    context,
                  ).copyWith(color: TravelTone.honey.of(context).$2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const TravelArrow(),
        ],
      ),
    );
  }
}
