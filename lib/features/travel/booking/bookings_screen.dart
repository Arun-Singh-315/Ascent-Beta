import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'booking_words.dart';
import 'travel_look.dart';

/// Opens a Maps search; says so when nothing on the phone can.
Future<void> openMaps(
  BuildContext context,
  WidgetRef ref, {
  String? search,
  String? from,
  String? to,
}) async {
  final uri = search != null
      ? Uri.https('www.google.com', '/maps/search/', {
          'api': '1',
          'query': search,
        })
      : Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'origin': ?from,
          'destination': to ?? '',
        });
  final ok = await ref.read(openAppsProvider).view(uri);
  if (!ok && context.mounted) {
    AscentSnackBar.error(context, message: 'No maps app or browser to open.');
  }
}

/// Everything booked for one trip in the order it happens, with what is
/// still missing marked between. Works with no signal.
class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key, required this.tripId, this.built = false});
  final String tripId;

  /// Just came from handing over tickets.
  final bool built;

  Future<void> _gap(BuildContext context, WidgetRef ref, TripGap g) async {
    final room = g.kind == GapKind.room;
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: g.title,
      actions: [
        AscentAction(
          'find',
          room ? 'Find a room on Maps' : 'See the way on Maps',
          AppIcons.mapFold,
        ),
        const AscentAction('add', 'I’ve booked it', AppIcons.ticket),
      ],
    );
    if (pick == null || !context.mounted) return;
    if (pick == 'find') {
      await openMaps(
        context,
        ref,
        search: room ? 'hotels in ${g.to ?? ''}' : null,
        from: g.from,
        to: g.to,
      );
      return;
    }
    context.open(
      '/travel/add-booking?trip=$tripId'
      '${g.kind == GapKind.ride
          ? '&kind=cab'
          : g.kind == GapKind.room
          ? '&kind=stay'
          : ''}',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(tripBookingsProvider(tripId)).value;
    final trip = ref.watch(tripProvider(tripId)).value;
    if (list == null) return const TravelPage(children: []);
    final gaps = tripGaps(list, until: _nightsUntil(ref, tripId));
    final early = earlyArrival(list);
    final stay = list
        .where((b) => b.kind == BookingKind.stay && !b.cancelled)
        .firstOrNull;
    final rows =
        <(DateTime, int, Widget)>[
          for (final b in list)
            (
              b.row.startAt,
              0,
              BookingCard(key: ValueKey('booking_${b.id}'), b),
            ),
          for (final g in gaps)
            (
              g.at,
              1,
              TravelNote(
                key: ValueKey('gap_${g.kind.name}'),
                tone: TravelTone.honey,
                dashed: true,
                onTap: () => _gap(context, ref, g),
                child: Row(
                  children: [
                    Icon(
                      g.kind == GapKind.room
                          ? AppIcons.hotel
                          : g.kind == GapKind.ride
                          ? AppIcons.taxi
                          : AppIcons.ticket,
                      size: 23,
                      color: context.travel.honeyInk,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g.title, style: travelStrong(context)),
                          Text(
                            g.detail,
                            style: travelSmall(
                              context,
                            ).copyWith(color: context.travel.honeyInk),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TravelChip(
                      g.kind == GapKind.wayHome ? 'Add' : 'Plan',
                      onTap: () => _gap(context, ref, g),
                    ),
                  ],
                ),
              ),
            ),
        ]..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0 ? c : a.$2.compareTo(b.$2);
        });
    final words = list.isEmpty
        ? 'Hand over a ticket and it all lines up here.'
        : [
            '${list.length} ${list.length == 1 ? 'booking' : 'bookings'}',
            if (gaps.isNotEmpty)
              '${gaps.length} ${gaps.length == 1 ? 'gap' : 'gaps'} to fill',
          ].join(', ');
    return TravelPage(
      title: built && list.isNotEmpty
          ? 'Your trip built itself'
          : 'Everything you’ve booked',
      lead: built ? words : '$words. Opens with no signal.',
      actions: [
        if (trip != null)
          TravelRoundButton(
            icon: AppIcons.luggage,
            label: 'Open the trip',
            onTap: () => context.open('/travel/trip?id=$tripId'),
          ),
        if (list.isNotEmpty)
          TravelRoundButton(
            icon: AppIcons.iosShare,
            label: 'Share all bookings',
            onTap: () => showShareMenu(
              context,
              [
                for (final b in list)
                  if (!b.cancelled)
                    bookingShareText(b, (id) => trip?.nameOf(id) ?? 'Someone'),
              ].join('\n\n'),
              title: 'Share bookings',
            ),
          ),
      ],
      footer: TravelButtons([
        TravelButton(
          'Add a booking',
          key: const ValueKey('add_booking'),
          look: stay == null ? TravelButtonLook.leaf : TravelButtonLook.honey,
          onTap: () => context.open('/travel/add-booking?trip=$tripId'),
        ),
        if (stay != null)
          TravelButton(
            'What’s nearby',
            key: const ValueKey('open_nearby'),
            onTap: () => context.open('/travel/nearby?booking=${stay.id}'),
          ),
      ]),
      children: [
        if (list.isEmpty)
          TravelNote(
            tone: TravelTone.sky,
            child: Text(
              'Nothing booked yet. Add a train, flight, bus or room, from a '
              'photo, a PDF, an SMS or one typed line.',
              style: travelBody(context).copyWith(color: context.travel.skyInk),
            ),
          ),
        for (final r in rows) ...[r.$3, const SizedBox(height: 10)],
        if (early != null)
          TravelNote(
            tone: TravelTone.sky,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You reach at ${bookingTime(early.reach, BookingKind.train)}, '
                  'rooms open at ${bookingTime(early.open, BookingKind.stay)}',
                  style: travelStrong(
                    context,
                  ).copyWith(color: context.travel.skyInk),
                ),
                Text(
                  'Ask the hotel if you can leave the bags.',
                  style: travelSmall(
                    context,
                  ).copyWith(color: context.travel.skyInk),
                ),
                if (stay?.row.phone case final phone?) ...[
                  const SizedBox(height: 10),
                  TravelChip(
                    'Call the hotel',
                    icon: AppIcons.phoneCall,
                    onTap: () => callNumber(context, ref, phone),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> callNumber(
  BuildContext context,
  WidgetRef ref,
  String phone,
) async {
  final ok = await ref
      .read(openAppsProvider)
      .view(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), '')));
  if (!ok && context.mounted) {
    AscentSnackBar.error(context, message: 'Couldn’t open the phone app.');
  }
}

/// One booking: sky for a journey, leaf for a room, clay while unsettled.
class BookingCard extends StatelessWidget {
  const BookingCard(this.booking, {super.key});
  final BookingView booking;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final p = context.travel;
    final tone = b.status == BookingStatus.confirmed
        ? bookingTone(b.kind)
        : TravelTone.clay;
    final (_, ink) = tone.of(context);
    return Semantics(
      button: true,
      child: TravelNote(
        tone: tone,
        onTap: () => context.open('/travel/booking?id=${b.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(bookingIcon(b.kind), size: 24, color: ink),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.headline,
                        style: travelStrong(context).copyWith(
                          fontSize: 16.5,
                          decoration: b.cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(bookingWhen(b), style: travelSmall(context)),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 11),
              height: 1,
              color: ink.withValues(alpha: .18),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  b.seatLine ??
                      (b.row.ref == null ? 'No number yet' : '${b.row.ref}'),
                  style: travelStrong(context).copyWith(fontSize: 14.5),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    bookingState(b),
                    style: travelSmall(
                      context,
                    ).copyWith(color: ink, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A planned trip's last day, when its nights need a room: your own place
/// needs none booked.
DateTime? _nightsUntil(WidgetRef ref, String tripId) {
  final plan = ref.watch(tripPlanProvider(tripId)).value;
  return plan == null || plan.row.ownStay ? null : plan.trip.trip.endDay;
}

/// Trip screen: what is booked, in one row that opens the rest.
class TripBookingsRow extends ConsumerWidget {
  const TripBookingsRow({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(tripBookingsProvider(tripId)).value ?? const [];
    final live = list.where((b) => !b.cancelled).toList();
    final now = DateTime.now();
    final next = live.where((b) => b.until.isAfter(now)).firstOrNull;
    final gaps = tripGaps(list, until: _nightsUntil(ref, tripId)).length;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: Material(
        color: context.travel.honeyTint,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TravelRow(
            key: const ValueKey('trip_bookings'),
            line: false,
            leading: TravelIcon(
              next == null ? AppIcons.ticket : bookingIcon(next.kind),
              tone: next == null ? TravelTone.leaf : bookingTone(next.kind),
            ),
            title: live.isEmpty
                ? 'Add your tickets and rooms'
                : next?.headline ?? 'Tickets and rooms',
            sub: live.isEmpty
                ? 'From a photo, PDF, SMS or one line'
                : [
                    if (next != null)
                      '${bookingCountdown(next, now)}, ${bookingWhen(next)}'
                    else
                      '${live.length} ${live.length == 1 ? 'booking' : 'bookings'}',
                    if (gaps > 0) '$gaps to fill',
                  ].join(' · '),
            end: Icon(
              AppIcons.arrowForward,
              size: 20,
              color: context.travel.honeyInk,
            ),
            onTap: () => context.open(
              live.isEmpty
                  ? '/travel/add-booking?trip=$tripId'
                  : '/travel/bookings?trip=$tripId',
            ),
          ),
        ),
      ),
    );
  }
}

/// The ticket to have ready next, one tap from Home and Travel. [withinDays]
/// keeps far-off ones off Home.
class NextBookingCard extends ConsumerWidget {
  const NextBookingCard({super.key, this.withinDays});
  final int? withinDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(nextBookingProvider).value;
    final now = DateTime.now();
    if (b == null ||
        (withinDays != null &&
            b.row.startAt.isAfter(now.add(Duration(days: withinDays!))))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s12),
      child: TravelNote(
        key: const ValueKey('next_booking'),
        tone: b.status == BookingStatus.confirmed
            ? bookingTone(b.kind)
            : TravelTone.clay,
        onTap: () => context.open('/travel/booking?id=${b.id}'),
        child: Row(
          children: [
            Icon(
              bookingIcon(b.kind),
              size: 24,
              color: bookingTone(b.kind).of(context).$2,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(b.headline, style: travelStrong(context)),
                  Text(
                    [
                      bookingCountdown(b, now),
                      b.seatLine ?? bookingWhen(b),
                    ].join(' · '),
                    style: travelSmall(context),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const TravelArrow(),
          ],
        ),
      ),
    );
  }
}
