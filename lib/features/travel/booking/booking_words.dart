import 'package:intl/intl.dart';

import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';

/// Rides use the railway clock (17:25), rooms the everyday one (12:00 pm).
String bookingTime(DateTime t, BookingKind k) => k.moves
    ? DateFormat('HH:mm').format(t)
    : DateFormat('h:mm a').format(t).toLowerCase();
String bookingDay(DateTime t) => DateFormat('EEE d MMM').format(t);

/// "Sat 19 Dec, 17:25", "Sun 20 to Tue 22 Dec".
String bookingWhen(BookingView b) {
  final r = b.row;
  if (b.kind == BookingKind.stay && r.endAt != null) {
    final same = r.startAt.month == r.endAt!.month;
    return '${DateFormat(same ? 'EEE d' : 'EEE d MMM').format(r.startAt)} to '
        '${bookingDay(r.endAt!)}';
  }
  return r.startTimed
      ? '${bookingDay(r.startAt)}, ${bookingTime(r.startAt, b.kind)}'
      : bookingDay(r.startAt);
}

int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// What the clock says about a booking: "Leaves in 33 min", "Tomorrow",
/// "In 3 days", "On the way", "Done".
String bookingCountdown(BookingView b, DateTime now) {
  if (b.cancelled) return 'Cancelled';
  final r = b.row;
  final days = _days(now, r.startAt);
  if (now.isAfter(b.until)) return 'Done';
  if (days > 1) return 'In $days days';
  if (days == 1) return 'Tomorrow';
  if (!r.startTimed) return days == 0 ? 'Today' : 'On now';
  final left = r.startAt.difference(now);
  if (left.inSeconds > 0) {
    final m = (left.inSeconds / 60).ceil();
    final verb = b.kind == BookingKind.stay
        ? 'Check in'
        : b.kind.moves
        ? 'Leaves'
        : 'Starts';
    return m < 60
        ? '$verb in $m min'
        : '$verb in ${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
  }
  return b.kind == BookingKind.stay
      ? 'Staying now'
      : b.kind.moves
      ? 'On the way'
      : 'On now';
}

String bookingState(BookingView b) => switch (b.status) {
  BookingStatus.confirmed => 'Confirmed',
  BookingStatus.waiting => 'Waiting',
  BookingStatus.cancelled => 'Cancelled',
};

/// A booking as a message for friends.
String bookingShareText(BookingView b, String Function(String?) nameOf) {
  final r = b.row;
  final seats = [
    for (final s in b.seats)
      if (BookingView.seatOf(s).label case final l?)
        '${s.personId == null ? s.name ?? 'Seat' : nameOf(s.personId)}: $l',
  ];
  return [
    '*${b.headline}*',
    if (b.kind.moves &&
        r.title != b.headline &&
        !r.title.contains('${r.number}'))
      r.title,
    bookingWhen(b),
    if (r.endAt != null && b.kind.moves)
      'Reaches ${bookingDay(r.endAt!)}, ${bookingTime(r.endAt!, b.kind)}',
    if (b.kind == BookingKind.stay && r.startTimed)
      'Check in from ${bookingTime(r.startAt, b.kind)}',
    if (b.status != BookingStatus.confirmed) 'Status: ${bookingState(b)}',
    if (r.ref != null)
      '${b.kind == BookingKind.train || b.kind == BookingKind.flight ? 'PNR' : 'Booking'}: ${r.ref}',
    if (seats.isNotEmpty) ...['', ...seats],
    if (r.address != null) ...[
      '',
      r.address!,
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(r.address!)}',
    ],
    if (r.phone != null) 'Phone: ${r.phone}',
  ].join('\n');
}
