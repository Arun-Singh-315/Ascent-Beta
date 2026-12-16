import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_service.dart';
import '../travel_ui.dart';
import 'booking_words.dart';

const _asks = {
  BookingKind.train: 'train',
  BookingKind.flight: 'flight|plane',
  BookingKind.bus: 'bus',
  BookingKind.cab: 'cab|taxi',
  BookingKind.stay: 'hotel|room|stay|check ?-?in|check ?-?out',
};
final _any = RegExp(
  r'\b(ticket|tickets|pnr|seat|seats|berth|coach|booking|bookings|booked)\b',
  caseSensitive: false,
);
final _trip = RegExp(
  r'\b(trip|travel|travelling|going)\b',
  caseSensitive: false,
);

/// What the phone alone knows about a question on tickets, rooms or trips:
/// "when is my train to Hampi". Null when it isn't about those.
String? bookingAnswer(
  String said,
  List<BookingView> bookings,
  List<TripView> trips,
  DateTime now,
) {
  final kind = _asks.entries
      .where(
        (e) => RegExp(
          '\\b(?:${e.value})s?\\b',
          caseSensitive: false,
        ).hasMatch(said),
      )
      .firstOrNull
      ?.key;
  final aboutTrip = kind == null && !_any.hasMatch(said);
  if (aboutTrip && !_trip.hasMatch(said)) return null;

  // Only words that can name a place: "train" also sits in a ticket's title.
  final words = said
      .toLowerCase()
      .replaceAll(RegExp('\\b(?:${[..._asks.values].join('|')})s?\\b'), ' ')
      .replaceAll(_any, ' ')
      .replaceAll(_trip, ' ')
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((w) => w.length > 2)
      .toSet();
  bool about(String? name) =>
      name != null &&
      name
          .toLowerCase()
          .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
          .any((w) => w.length > 2 && words.contains(w));
  final coming =
      trips
          .where(
            (t) =>
                !t.ended &&
                t.trip.startDay != null &&
                !(t.trip.endDay ?? t.trip.startDay!).isBefore(
                  DateTime(now.year, now.month, now.day),
                ),
          )
          .toList()
        ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));

  if (aboutTrip) {
    if (coming.isEmpty) return null;
    final t =
        coming.where((t) => about(t.trip.name)).firstOrNull ?? coming.first;
    return '**${t.trip.name}, ${tripDates(t.trip.startDay, t.trip.endDay)}**';
  }

  final names = {for (final t in trips) t.id: t.trip.name};
  final open =
      bookings
          .where(
            (b) =>
                !b.cancelled &&
                b.until.isAfter(now) &&
                (kind == null || b.kind == kind),
          )
          .toList()
        ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final what = kind == null
      ? 'ticket'
      : kind == BookingKind.stay
      ? 'room'
      : kind.name;
  if (open.isEmpty) {
    return 'No $what is saved in Travel. Share the ticket to Ascent and I’ll know.';
  }
  // "To Goa" means arriving there before it means leaving it.
  final b =
      open.where((b) => about(b.row.toPlace)).firstOrNull ??
      open
          .where((b) => about(names[b.row.tripId]) || about(b.row.title))
          .firstOrNull ??
      open.where((b) => about(b.row.fromPlace)).firstOrNull ??
      open.first;
  return [
    '**${b.headline}**',
    '${bookingWhen(b)}. ${bookingCountdown(b, now)}.',
    [
      ?b.seatLine,
      if (b.row.ref != null)
        '${b.kind == BookingKind.train || b.kind == BookingKind.flight ? 'PNR' : 'Booking'} ${b.row.ref}',
    ].join('. '),
  ].where((x) => x.isNotEmpty).join('\n\n');
}
