import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../booking/travel_look.dart';
import '../travel_ui.dart' show tripDates;
import 'trip_at_hand.dart';
import 'trip_journey.dart';

/// What was just finished.
enum TripDone { saved, planned, packed, settled, closed }

/// Every ending in Travel comes here: it says what is done, what happens
/// next, and shows all your trips. The pages that led here are gone, so
/// there is nothing to press Back through.
void openTripDone(BuildContext context, String id, TripDone what) {
  context.go(AscentTabs.home);
  context.open('/travel/plan/done?id=$id&what=${what.name}');
}

class TripDoneScreen extends ConsumerWidget {
  const TripDoneScreen({super.key, required this.id, required this.what});
  final String id;
  final TripDone what;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final trips = ref.watch(tripsProvider).value ?? const <TripView>[];
    final t = trips.where((t) => t.id == id).firstOrNull;
    final j = t == null ? null : ref.watch(tripJourneyProvider(id));
    final ahead = tripsInPlay(trips, DateTime.now());
    final past = [
      for (final x in trips)
        if (!ahead.contains(x)) x,
    ];
    final name = t?.trip.name ?? 'Your trip';
    // Said as it is: a step put off is not "all set".
    final open =
        j != null &&
        j.steps
            .take(TripStep.see.index + 1)
            .any((s) => s.state != StepMark.done);
    final owed = t != null && t.settlements.isNotEmpty;
    void to(String route) => context.open(route);
    final next = switch (what) {
      TripDone.saved when open => (
        'Want to sort it now? A few quick taps',
        'Do it now',
        '/travel/plan/guide?id=$id',
      ),
      TripDone.closed || TripDone.settled when owed => (
        'Still open: who owes whom',
        'Settle up',
        '/travel/plan/settle?id=$id',
      ),
      TripDone.settled when t?.ended == false && j != null => (
        tripNextLine(j),
        'Open the trip',
        '/travel/trip?id=$id',
      ),
      TripDone.planned || TripDone.packed when j != null => (
        tripNextLine(j),
        'Open the trip',
        '/travel/trip?id=$id',
      ),
      _ => null,
    };
    Widget head(String s) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s28, bottom: AppSpace.s8),
      child: Semantics(
        header: true,
        child: Text(s, style: travelHead(context, size: 22)),
      ),
    );
    return TravelPage(
      back: false,
      footer: TravelButtons([
        TravelButton(
          'Plan another',
          key: const ValueKey('done_another'),
          look: TravelButtonLook.honey,
          onTap: () => to('/travel/plan'),
        ),
        TravelButton(
          'Go to Home',
          key: const ValueKey('done_home'),
          onTap: () => to(AscentTabs.home),
        ),
      ]),
      children: [
        const SizedBox(height: AppSpace.s28),
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: p.leaf, shape: BoxShape.circle),
            child: Icon(AppIcons.check, size: 40, color: TravelPalette.onLeaf),
          ),
        ),
        const SizedBox(height: AppSpace.s16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            switch (what) {
              TripDone.saved => '$name is saved',
              TripDone.planned => open ? '$name is saved' : '$name is planned',
              TripDone.packed => 'Your check is done',
              TripDone.settled => owed ? 'Saved' : 'Everyone is even',
              TripDone.closed => '$name is finished',
            },
            key: const ValueKey('done_title'),
            textAlign: TextAlign.center,
            style: travelTitle(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          switch (what) {
            TripDone.saved =>
              'That’s all for now. I’ll ask about getting there and a room when it’s time.',
            TripDone.planned =>
              'You’re done here. I’ll remind you when something is due.',
            TripDone.packed =>
              'You’re done here. $name is ${t == null ? 'saved' : tripWhen(t, DateTime.now()).toLowerCase()}.',
            TripDone.settled => 'You’re done here. Every bill is kept.',
            TripDone.closed =>
              'You’re done here. Its report card and photos are kept.',
          },
          textAlign: TextAlign.center,
          style: travelBody(context),
        ),
        if (next case (final line, final button, final route)) ...[
          const SizedBox(height: AppSpace.s20),
          TravelNote(
            key: const ValueKey('done_next'),
            tone: TravelTone.leaf,
            onTap: () => to(route),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line, style: travelStrong(context)),
                      Text(
                        button,
                        style: travelSmall(context).copyWith(color: p.leafInk),
                      ),
                    ],
                  ),
                ),
                const TravelArrow(),
              ],
            ),
          ),
        ],
        head('All your trips'),
        for (final x in ahead) ...[
          TripCard(
            x,
            key: ValueKey('done_trip_${x.id}'),
            tone: x.id == id ? TravelTone.honey : TravelTone.sky,
            onTap: () => to('/travel/trip?id=${x.id}'),
          ),
          const SizedBox(height: 10),
        ],
        if (ahead.isEmpty)
          Text('No trip ahead right now.', style: travelBody(context)),
        if (past.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s12),
          Text('Finished', style: travelSmall(context)),
          for (final x in past.take(4))
            TravelRow(
              key: ValueKey('done_trip_${x.id}'),
              leading: const TravelTick(true),
              title: x.trip.name,
              sub: tripDates(x.trip.startDay, x.trip.endDay),
              end: const TravelArrow(),
              onTap: () => to('/travel/trip?id=${x.id}'),
            ),
          if (past.length > 4)
            Align(
              alignment: Alignment.centerLeft,
              child: TravelChip(
                'All ${past.length} finished trips',
                onTap: () => to('/travel'),
              ),
            ),
        ],
      ],
    );
  }
}
