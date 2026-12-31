import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checklist_engine.dart' show tripsInPlayCore;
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
  r'\b(trips?|travel|travelling|going)\b',
  caseSensitive: false,
);

final _split = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Only words that can name a place: "train" also sits in a ticket's title.
Set<String> _places(String said) => said
    .toLowerCase()
    .replaceAll(RegExp('\\b(?:${[..._asks.values].join('|')})s?\\b'), ' ')
    .replaceAll(_any, ' ')
    .replaceAll(_trip, ' ')
    .split(_split)
    .where((w) => w.length > 2)
    .toSet();

bool _names(String? name, Set<String> words) =>
    name != null &&
    name
        .toLowerCase()
        .split(_split)
        .any((w) => w.length > 2 && words.contains(w));

/// The trip a question is about ("show my trip", "what's left for Goa
/// trip"): the one it names, else the one on now or next. Null when it asks
/// about a ticket, or not about a trip at all.
TripView? tripAsked(String said, List<TripView> trips, DateTime now) {
  if (!_trip.hasMatch(said) || _any.hasMatch(said)) return null;
  if (_asks.values.any(
    (x) => RegExp('\\b(?:$x)s?\\b', caseSensitive: false).hasMatch(said),
  )) {
    return null;
  }
  final words = _places(said), open = tripsInPlayCore(trips, now);
  return open.where((t) => _names(t.trip.name, words)).firstOrNull ??
      open.firstOrNull;
}

/// What the phone alone knows about a question on tickets or rooms:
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
  if (kind == null && !_any.hasMatch(said)) return null;
  final words = _places(said);
  bool about(String? name) => _names(name, words);
  final names = {for (final t in trips) t.id: t.trip.name};
  final open =
      bookings
          .where(
            (b) =>
                !b.cancelled &&
                !isDocBooking(b) &&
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
