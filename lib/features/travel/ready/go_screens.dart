import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../plan/book_box.dart';
import '../plan/plan_look.dart';
import '../plan/plan_steps.dart';

/// When to leave for the first ride, and a way to get there.
class LeaveScreen extends ConsumerWidget {
  const LeaveScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanBuilder(
    id: id,
    builder: (context, p) {
      final l = leaveBy(p);
      if (l == null) {
        return PhotoPage(
          photo: p.row.photo,
          children: [
            Text('Add your ticket first', style: onPhotoTitle(context)),
            const SizedBox(height: 8),
            Text(
              'Then this shows when to leave home.',
              style: onPhotoBody(context),
            ),
            const SizedBox(height: 18),
            TravelButton(
              'Add a ticket',
              look: TravelButtonLook.photo,
              onTap: () => context.open('/travel/add-booking?trip=${p.id}'),
            ),
          ],
        );
      }
      final ride = l.ride;
      return PhotoPage(
        photo: p.row.photo,
        children: [
          Text(planDay.format(l.at), style: onPhotoSmall(context)),
          const SizedBox(height: 6),
          Text(
            'Leave by ${clock(l.at.hour * 60 + l.at.minute)}',
            style: onPhotoTitle(context, 42),
          ),
          const SizedBox(height: 8),
          Text(
            '${l.hub == null ? 'Allows' : 'About'} ${spell(l.road)} to ${l.to}, and ${spell(l.spare)} to spare. '
            '${ride.headline} leaves at ${clock(ride.row.startAt.hour * 60 + ride.row.startAt.minute)}.',
            style: onPhotoBody(context),
          ),
          const SizedBox(height: 18),
          PhotoGlass(
            onTap: null,
            child: Column(
              children: [
                for (final (i, a) in bookingApps(
                  BookFor.cab,
                  place: l.hub?.name ?? l.to,
                  start: p.start,
                  end: p.start,
                  india: p.india,
                  lat: l.hub?.lat,
                  lon: l.hub?.lon,
                ).indexed)
                  InkWell(
                    key: ValueKey('cab_$i'),
                    onTap: () => openBookingApp(context, ref, a),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 50),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Get a ride on ${a.name}',
                              style: travelStrong(
                                context,
                              ).copyWith(color: TravelPalette.onPhoto),
                            ),
                          ),
                          const Icon(
                            AppIcons.openInNew,
                            size: 19,
                            color: TravelPalette.onPhoto,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TravelButton(
            'Open the ticket',
            key: const ValueKey('leave_ticket'),
            look: TravelButtonLook.photo,
            onTap: () => context.open('/travel/booking?id=${ride.id}'),
          ),
        ],
      );
    },
  );
}

/// Back from a booking app: did it go through?
class BookedScreen extends ConsumerWidget {
  const BookedScreen({
    super.key,
    required this.id,
    required this.what,
    required this.app,
  });
  final String id, app;
  final BookFor what;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanBuilder(
    id: id,
    builder: (context, p) {
      final thing = switch (what) {
        BookFor.train => 'the train',
        BookFor.fly => 'the flight',
        BookFor.bus => 'the bus',
        BookFor.cab => 'the ride',
        BookFor.stay => 'a room',
        BookFor.events => 'tickets',
      };
      final add =
          '/travel/add-booking?trip=$id&next=1${what == BookFor.stay ? '&kind=stay' : ''}';
      void go(String to) {
        // Takes this question's place, so Back never asks it again.
        Navigator.of(context).pop();
        context.open(to);
      }

      return TravelPage(
        title: 'Welcome back. Did it go through?',
        lead: 'You opened $app for $thing.',
        children: [
          const SizedBox(height: 12),
          TravelButton(
            what == BookFor.stay ? 'Yes, add the room' : 'Yes, add the ticket',
            key: const ValueKey('booked_yes'),
            onTap: () => go(add),
          ),
          const SizedBox(height: 10),
          if (what == BookFor.train) ...[
            TravelButton(
              'Only a waiting list. Show other ways',
              key: const ValueKey('booked_wait'),
              look: TravelButtonLook.honey,
              onTap: () => go('/travel/plan/way?id=$id'),
            ),
            const SizedBox(height: 10),
          ],
          TravelButton(
            'Not yet, remind me later',
            key: const ValueKey('booked_later'),
            look: TravelButtonLook.honey,
            onTap: () async {
              final at = await ref
                  .read(tripCheckServiceProvider)
                  .askLater(id, thing);
              final rings = await ref.read(travelAskAlertsProvider)();
              if (!context.mounted) return;
              Navigator.of(context).pop();
              AscentSnackBar.show(
                context,
                message: rings
                    ? 'I’ll ask ${planDay.format(at)}, ${clock(at.hour * 60 + at.minute)}.'
                    : 'Saved. Notifications are off, so it can’t ring yet.',
              );
            },
          ),
          const SizedBox(height: 24),
          const TravelNote(
            tone: TravelTone.sky,
            child: Text(
              'A screenshot, the PDF or the SMS is enough. Coach, seat and PNR are read on this phone.',
            ),
          ),
        ],
      );
    },
  );
}
