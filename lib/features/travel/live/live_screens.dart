import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/bookings_screen.dart' show openMaps;
import '../booking/travel_look.dart';
import '../plan/plan_look.dart';
import '../plan/plan_steps.dart';

String _when(DateTime t) => clock(t.hour * 60 + t.minute);

/// A late train: what moves, before anything does.
class LateScreen extends ConsumerWidget {
  const LateScreen({
    super.key,
    required this.id,
    required this.booking,
    required this.arrives,
  });
  final String id, booking;
  final DateTime arrives;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlanBuilder(
    id: id,
    builder: (context, p) {
      final ride = p.bookings.where((b) => b.id == booking).firstOrNull;
      final due = ride?.row.endAt;
      if (ride == null || due == null) {
        return const TravelPage(
          title: 'This ticket isn’t here any more',
          children: [],
        );
      }
      final late = arrives.difference(due).inMinutes;
      final after = p.arriving({booking: arrives});
      final day = DateTime(arrives.year, arrives.month, arrives.day);
      final was = p.on(day);
      final times = TripPlanService.timesFor(after, day, now: DateTime.now());
      final rows = <(String, String, String)>[
        (ride.row.toPlace ?? 'Arrival', _when(due), _when(arrives)),
        for (final (i, s)
            in was.where((s) => s.lat != null && s.lon != null).indexed)
          if (i < times.length && s.startMin != null)
            (s.name, clock(s.startMin!), clock(times[i].start)),
      ];
      // Some of the day no longer fits; those places move to another one.
      final tight = times.any((t) => t.late);
      return PhotoPage(
        photo: p.row.photo,
        children: [
          Text(
            'You’re running about ${spell((late / 5).round() * 5)} late',
            style: onPhotoTitle(context),
          ),
          const SizedBox(height: 8),
          Text(
            tight
                ? 'Not all of the day fits now. The rest moves to another day.'
                : rows.length == 1
                ? 'Nothing else in your plan moves.'
                : 'The day still works. Here is what moves.',
            style: onPhotoBody(context),
          ),
          const SizedBox(height: 16),
          PhotoGlass(
            onTap: null,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                for (final (name, before, now) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text(
                          name,
                          style: travelStrong(
                            context,
                          ).copyWith(color: TravelPalette.onPhoto),
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              if (before != now)
                                TextSpan(
                                  text: '$before  ',
                                  style: const TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    decorationColor: TravelPalette.onPhoto,
                                  ),
                                ),
                              TextSpan(
                                text: now,
                                style: travelHead(
                                  context,
                                ).copyWith(color: TravelPalette.onPhoto),
                              ),
                            ],
                          ),
                          style: onPhotoSmall(context),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TravelButtons([
            TravelButton(
              'Change it myself',
              look: TravelButtonLook.honey,
              onTap: () {
                Navigator.of(context).pop();
                context.open('/travel/plan/days?id=$id');
              },
            ),
            TravelButton(
              'Use the new plan',
              key: const ValueKey('late_use'),
              look: TravelButtonLook.photo,
              onTap: () async {
                AscentHaptics.lightImpact();
                await ref
                    .read(tripPlanServiceProvider)
                    .refit(id, arrivals: {booking: arrives});
                if (!context.mounted) return;
                Navigator.of(context).pop();
                AscentSnackBar.show(context, message: 'Your day is moved.');
              },
            ),
          ]),
        ],
      );
    },
  );
}

/// What you need fast, all of it saved on the phone: tickets, the hotel's
/// address to show a driver, your ID, and help.
class PapersScreen extends ConsumerWidget {
  const PapersScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(id)).value;
    final all = ref.watch(tripBookingsProvider(id)).value ?? const [];
    final stay = all
        .where((b) => b.kind == BookingKind.stay && !b.cancelled)
        .firstOrNull;
    final tickets = all.where((b) => !b.cancelled && !isDocBooking(b)).length;
    final docsCount = all.where((b) => !b.cancelled && isDocBooking(b)).length;
    final it = ref.watch(tripItineraryProvider(id));
    final emergency = it.resolvedEmergencyNumber(trip?.trip.name ?? '');
    final countryInfo = it.isInternational
        ? it.countryInfo(trip?.trip.name ?? '')
        : null;
    Future<void> dial(String n) async {
      final ok = await ref
          .read(openAppsProvider)
          .view(Uri(scheme: 'tel', path: n));
      if (!ok && context.mounted) {
        AscentSnackBar.error(context, message: 'Dial $n on this phone.');
      }
    }

    return TravelPage(
      title: 'If you need it fast',
      lead: 'Tickets, the address and $emergency need no internet.',
      footer: TravelButton(
        'Send where I am',
        key: const ValueKey('papers_where'),
        look: TravelButtonLook.honey,
        onTap: () => shareWhereIAm(context, ref),
      ),
      children: [
        TravelRow(
          key: const ValueKey('papers_tickets'),
          leading: const TravelIcon(AppIcons.ticket, tone: TravelTone.leaf),
          title: 'Tickets and bookings',
          sub: tickets == 0
              ? (docsCount > 0
                    ? '${countOf(docsCount, 'document')} saved offline'
                    : 'None added yet')
              : '${countOf(tickets, 'booking')}, with coach, seat and PNR',
          end: const TravelArrow(),
          onTap: () => context.open('/travel/v2/bookings?id=$id'),
        ),
        if (stay != null)
          TravelRow(
            key: const ValueKey('papers_address'),
            leading: const TravelIcon(AppIcons.hotel, tone: TravelTone.honey),
            title: 'Hotel address',
            sub: 'In big letters, to show a driver',
            end: const TravelArrow(),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _Address(
                  name: stay.row.title,
                  address: stay.row.address,
                  town: trip?.trip.name,
                  phone: stay.row.phone,
                ),
              ),
            ),
          ),
        TravelRow(
          leading: const TravelIcon(AppIcons.badge, tone: TravelTone.sky),
          title: 'Your ID',
          sub: 'Locked in your Vault',
          end: const TravelArrow(),
          onTap: () => context.open('/vault'),
        ),
        const SizedBox(height: 14),
        TravelNote(
          key: const ValueKey('papers_112'),
          tone: TravelTone.clay,
          onTap: () => dial(emergency),
          child: Row(
            children: [
              const Icon(AppIcons.phoneCall, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      countryInfo != null
                          ? 'Emergency (${countryInfo.country}), $emergency'
                          : 'Emergency, $emergency',
                      style: travelStrong(context),
                    ),
                    Text(
                      'Police, ambulance, fire. Opens your dialer',
                      style: travelSmall(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        TravelRow(
          key: const ValueKey('papers_hospital'),
          leading: const TravelIcon(
            AppIcons.medicalServices,
            tone: TravelTone.clay,
          ),
          title: 'Nearest hospital',
          sub: 'On Maps, from where you are',
          end: const TravelArrow(),
          onTap: () => openMaps(context, ref, search: 'hospital near me'),
        ),
        TravelRow(
          line: false,
          leading: const TravelIcon(AppIcons.medication, tone: TravelTone.leaf),
          title: 'Nearest medicine shop',
          end: const TravelArrow(),
          onTap: () => openMaps(context, ref, search: 'pharmacy near me'),
        ),
      ],
    );
  }
}

class _Address extends ConsumerWidget {
  const _Address({required this.name, this.address, this.town, this.phone});
  final String name;
  final String? address, town, phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TravelPage(
    footer: TravelButtons([
      if (phone != null)
        TravelButton(
          'Call',
          look: TravelButtonLook.honey,
          icon: AppIcons.phoneCall,
          onTap: () =>
              ref.read(openAppsProvider).view(Uri(scheme: 'tel', path: phone)),
        ),
      TravelButton(
        'Take me there',
        onTap: () => openMaps(context, ref, to: address ?? '$name, $town'),
      ),
    ]),
    children: [
      const SizedBox(height: AppSpace.s24),
      Text(name, style: travelTitle(context).copyWith(fontSize: 38)),
      const SizedBox(height: AppSpace.s16),
      Text(
        address ?? town ?? '',
        style: travelHead(context, size: 27).copyWith(height: 1.4),
      ),
    ],
  );
}

/// One reading of where you are, as a Maps link to send.
Future<void> shareWhereIAm(BuildContext context, WidgetRef ref) async {
  AscentHaptics.lightImpact();
  final got = await ref.read(hereLocatorProvider).locate();
  if (!context.mounted) return;
  final fix = got.fix;
  if (fix == null) {
    AscentSnackBar.error(
      context,
      message: 'Couldn’t read where you are. Is location on?',
    );
    return;
  }
  final name = got.guesses.firstOrNull?.name;
  await showShareMenu(
    context,
    'I’m ${name == null ? 'here' : 'at $name'}: '
    'https://www.google.com/maps/search/?api=1&query=${fix.lat},${fix.lon}',
    title: 'Send where I am',
  );
}

/// Every part of the trip that can be sent, one by one.
class ShareHubScreen extends ConsumerWidget {
  const ShareHubScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(id)).value;
    final plan = ref.watch(tripPlanProvider(id)).value;
    Widget row(
      String key,
      IconData icon,
      String title,
      String sub,
      VoidCallback onTap,
    ) => InkWell(
      key: ValueKey(key),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 62),
        child: Row(
          children: [
            Icon(icon, size: 23, color: TravelPalette.onPhoto),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: travelStrong(
                      context,
                    ).copyWith(color: TravelPalette.onPhoto),
                  ),
                  Text(sub, style: onPhotoSmall(context)),
                ],
              ),
            ),
            const Icon(
              AppIcons.chevronRight,
              size: 20,
              color: TravelPalette.onPhoto,
            ),
          ],
        ),
      ),
    );

    return PhotoPage(
      photo: plan?.row.photo,
      children: [
        Text('Share the trip, piece by piece', style: onPhotoTitle(context)),
        const SizedBox(height: 6),
        Text('You choose what each person sees.', style: onPhotoBody(context)),
        const SizedBox(height: 16),
        PhotoGlass(
          onTap: null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              if (plan != null) ...[
                row(
                  'hub_plan',
                  AppIcons.mapFold,
                  'The plan',
                  'Days and journeys, as a message or PDF',
                  () => context.open('/travel/plan/share?id=$id'),
                ),
                row(
                  'hub_lists',
                  AppIcons.checklist,
                  'Checklist',
                  'With who has what',
                  () => context.open('/travel/plan/lists?id=$id'),
                ),
              ],
              row(
                'hub_where',
                AppIcons.myLocation,
                'Where I am',
                'A Maps link, this once',
                () => shareWhereIAm(context, ref),
              ),
              if (trip != null)
                row(
                  'hub_money',
                  AppIcons.payments,
                  'Bills',
                  'Each person’s part, with a code to pay',
                  () => context.open('/travel/plan/bills?id=$id'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
