import 'booking_service.dart' show BookingView;
import 'day_planner.dart' show hopMinutes;
import 'ticket_parser.dart';
import 'trip_facts.dart';
import 'trip_plan_service.dart';

/// The lists of a trip, in the order they matter.
enum CheckPhase {
  people('Who’s coming'),
  bags('Bags'),
  home('Home'),
  night('Night before'),
  during('During'),
  leaving('Going home');

  const CheckPhase(this.label);
  final String label;

  /// The ones to finish before the door shuts.
  static const before = [people, bags, home, night];
}

/// One thing to do or pack that this trip itself calls for.
typedef CheckIdea = ({String key, CheckPhase phase, String title});

final _temple = RegExp(
  r'temple|mandir|gurdwara|mosque|masjid|dargah|monastery|gompa|church|shrine',
);
final _beach = RegExp(r'beach|island');
final _wet = RegExp(r'\bfalls?\b|waterfall|ghat|river|lake');
final _climb = RegExp(
  r'\bfalls?\b|waterfall|fort|peak|hill|trek|cave|valley|sanctuary|national park',
);

/// What to pack and settle, from the weather, the places and the way there.
/// Plain sense only: nothing is guessed about the person.
List<CheckIdea> checkIdeas(TripPlan p, {int medicines = 0}) {
  final w = p.facts.weather;
  final low = w.isEmpty ? null : w.map((d) => d.low).reduce(_min);
  final high = w.isEmpty ? null : w.map((d) => d.high).reduce(_max);
  final rain = w.any((d) => d.rain >= 1);
  final sights = [
    for (final s in p.stops) '${s.name} ${s.about ?? ''}'.toLowerCase(),
  ].join('\n');
  final nights = p.dayCount - 1;
  final rides = p.bookings.where((b) => b.kind.moves && !b.cancelled);
  final train =
      rides.any((b) => b.kind == BookingKind.train) ||
      rides.isEmpty && p.way == TripWay.train;
  final overnightRide =
      rides.any(
        (b) =>
            b.row.endAt != null &&
            (b.row.endAt!.year != b.row.startAt.year ||
                b.row.endAt!.month != b.row.startAt.month ||
                b.row.endAt!.day != b.row.startAt.day) &&
            b.kind != BookingKind.flight,
      ) ||
      rides.isEmpty && overnight(p.way, p.facts);
  final stay = p.bookings
      .where((b) => b.kind == BookingKind.stay && !b.cancelled)
      .lastOrNull;
  final alone = p.trip.people.length < 2;
  final out = <CheckIdea>[];
  void add(CheckPhase phase, String key, String title) =>
      out.add((key: key, phase: phase, title: title));

  for (final x in p.trip.people) {
    if (!x.isMe) {
      add(CheckPhase.people, 'yes:${x.id}', '${x.name} has said yes');
    }
  }

  add(
    CheckPhase.bags,
    'id',
    p.india ? 'ID card, the one on your ticket' : 'Passport and visa',
  );
  if (medicines > 0) {
    add(
      CheckPhase.bags,
      'medicine',
      'Medicines for ${p.dayCount == 1 ? 'the day' : '${p.dayCount} days'}',
    );
  }
  if (low != null && low < 3) {
    add(CheckPhase.bags, 'woollens', 'Heavy jacket, gloves and cap');
  } else if (low != null && low < 15) {
    add(CheckPhase.bags, 'jacket', 'Warm jacket');
  }
  if (rain) add(CheckPhase.bags, 'umbrella', 'Umbrella or raincoat');
  if (high != null && high >= 30 || _beach.hasMatch(sights)) {
    add(CheckPhase.bags, 'sun', 'Sunscreen and a cap');
  }
  if (_beach.hasMatch(sights)) {
    add(CheckPhase.bags, 'swim', 'Swimwear, towel and slippers');
  } else if (_wet.hasMatch(sights)) {
    add(CheckPhase.bags, 'towel', 'Small towel and spare clothes');
  }
  if (_climb.hasMatch(sights)) {
    add(CheckPhase.bags, 'shoes', 'Walking shoes that grip');
  }
  if (_temple.hasMatch(sights)) {
    add(CheckPhase.bags, 'covered', 'Clothes for temples, knees covered');
  }
  if (nights > 0) {
    add(CheckPhase.bags, 'clothes', 'Clothes for ${p.dayCount} days');
    add(CheckPhase.bags, 'brush', 'Toothbrush and soap');
  }
  add(CheckPhase.bags, 'power', 'Power bank and charger');
  if (!p.india) add(CheckPhase.bags, 'plug', 'Plug adapter');
  if (overnightRide) {
    add(
      CheckPhase.bags,
      'blanket',
      train
          ? 'Chain lock and a light blanket'
          : 'Light blanket and neck pillow',
    );
  }
  add(CheckPhase.bags, 'water', 'Water bottle and something to eat');
  add(
    CheckPhase.bags,
    'cash',
    p.india ? 'Some cash for small shops' : 'Some local money',
  );

  if (nights > 1) add(CheckPhase.home, 'milk', 'Milk and paper stopped');
  if (nights > 3) {
    add(CheckPhase.home, 'fridge', 'Fridge cleared');
    add(CheckPhase.home, 'plants', 'Plants watered');
  }
  if (nights > 0) {
    add(CheckPhase.home, 'gas', 'Gas, taps and switches off');
    add(CheckPhase.home, 'windows', 'Windows shut');
  }
  if (nights > 2) add(CheckPhase.home, 'keys', 'Keys with a neighbour');

  add(CheckPhase.night, 'charged', 'Phone and power bank full');
  add(CheckPhase.night, 'maps', 'Map of ${p.row.place} saved for no signal');
  add(CheckPhase.night, 'told', 'Someone at home has your plan');
  add(CheckPhase.night, 'alarm', 'Alarm set');

  if (nights > 0 && !p.row.ownStay) {
    add(CheckPhase.during, 'checkin', 'Show ID at the hotel');
  }
  add(CheckPhase.during, 'reached', 'Message home that you’ve reached');
  if (medicines > 0) add(CheckPhase.during, 'dose', 'Evening medicine');
  add(CheckPhase.during, 'charge', 'Charge phone and power bank');

  if (nights > 0) {
    add(CheckPhase.leaving, 'left', 'Chargers, towels, under the bed');
    if (!p.row.ownStay) {
      final end = stay?.row.endAt;
      add(
        CheckPhase.leaving,
        'checkout',
        end == null || !(stay?.row.endTimed ?? false)
            ? 'Pay and check out'
            : 'Pay and check out by ${_clock(end)}',
      );
    }
  }
  if (!alone) add(CheckPhase.leaving, 'even', 'Everyone settled up');
  add(CheckPhase.leaving, 'food', 'Food and water for the way');
  add(CheckPhase.leaving, 'back', 'Tell home when you reach');
  return out;
}

/// What is worth a reminder of its own, at the hour it can be done. Few on
/// purpose: the rest waits for the last check the evening before.
List<({String key, String title, DateTime at})> remindIdeas(
  TripPlan p, {
  int medicines = 0,
}) {
  DateTime on(DateTime d, int days, int hour) =>
      DateTime(d.year, d.month, d.day + days, hour);
  final w = p.facts.weather;
  final low = w.isEmpty ? null : w.map((d) => d.low).reduce(_min);
  return [
    if (low != null && low < 15)
      (
        key: 'weather',
        title: 'Take out warm clothes, nights drop to $low°',
        at: on(p.start, -3, 18),
      )
    else if (w.any((d) => d.rain >= 1))
      (
        key: 'weather',
        title: 'Keep an umbrella ready, rain is likely',
        at: on(p.start, -3, 18),
      ),
    if (medicines > 0)
      (
        key: 'medicine',
        title: p.dayCount == 1
            ? 'Pack medicines for the day'
            : 'Buy and pack medicines for ${p.dayCount} days',
        at: on(p.start, -2, 18),
      ),
    if (p.dayCount > 2)
      (key: 'milk', title: 'Stop milk and the paper', at: on(p.start, -1, 9)),
    if (p.trip.people.length > 1 && p.days.isNotEmpty)
      (
        key: 'even',
        title: 'Settle up with everyone',
        at: on(p.days.last, 0, 19),
      ),
  ];
}

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

String _clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h${t.minute == 0 ? '' : ':${'${t.minute}'.padLeft(2, '0')}'} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// The packing list's one line: the thing about this trip that decides it.
({String title, String sub}) packingWhy(TripPlan p) {
  final w = p.facts.weather;
  if (w.isEmpty) {
    return (
      title: 'Pack for ${p.row.place}',
      sub: 'The weather adds to this once it’s known.',
    );
  }
  final low = w.map((d) => d.low).reduce(_min);
  final high = w.map((d) => d.high).reduce(_max);
  final wet = w.where((d) => d.rain >= 1).length;
  final was = p.facts.lastYear ? ' going by last year' : '';
  return low < 15
      ? (
          title: 'Nights drop to $low°',
          sub: 'So this bag is for cold mornings$was.',
        )
      : wet > 0
      ? (
          title: 'Rain on $wet of ${w.length} days',
          sub: 'So things that dry fast$was.',
        )
      : high >= 32
      ? (title: 'Days reach $high°', sub: 'So light clothes and water$was.')
      : (title: 'Easy weather, $high° by day', sub: 'Pack light$was.');
}

/// The three things a trip may need booked.
enum TripLeg {
  go('the way there'),
  back('the way home'),
  stay('a room');

  const TripLeg(this.what);

  /// As in "Book the way there".
  final String what;
}

/// What was decided about one that isn't booked.
enum LegChoice { own, later }

/// The room, once one is added.
BookingView? roomOf(List<BookingView> bookings) => bookings
    .where((b) => b.kind == BookingKind.stay && !b.cancelled)
    .firstOrNull;

/// The ticket out and the ticket home, as far as they are added.
({BookingView? there, BookingView? back}) ridesOf(TripPlan p) =>
    splitRides(p.bookings, p.start, p.dayCount);

({BookingView? there, BookingView? back}) splitRides(
  List<BookingView> bookings,
  DateTime start,
  int days,
) {
  final rides = bookings.where((b) => b.kind.moves && !b.cancelled).toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  if (rides.isEmpty) return (there: null, back: null);
  final safeDays = days < 1 ? 1 : days;
  final middle = DateTime.utc(
    start.year,
    start.month,
    start.day,
  ).add(Duration(hours: safeDays * 12));
  bool isBeforeMid(BookingView b) => DateTime.utc(
    b.row.startAt.year,
    b.row.startAt.month,
    b.row.startAt.day,
    b.row.startAt.hour,
    b.row.startAt.minute,
  ).isBefore(middle);
  if (rides.length >= 2) {
    final there = rides.first;
    final back = rides.last;
    return (there: there, back: back);
  }
  final only = rides.single;
  return isBeforeMid(only)
      ? (there: only, back: null)
      : (there: null, back: only);
}

typedef LeaveBy = ({
  BookingView ride,
  DateTime at,
  int road,

  /// The station or airport near home this ride leaves from, when it is the
  /// one the plan knows; otherwise the road time is only an allowance.
  HubStop? hub,
  int spare,
  String to,
});

/// When to leave home for the first ride; null with no ticket out, or one
/// whose time isn't known.
LeaveBy? leaveBy(TripPlan p) {
  final ride = ridesOf(p).there;
  if (ride == null || !ride.row.startTimed) return null;
  final near = ride.kind == BookingKind.flight
      ? p.facts.fromAirport
      : ride.kind == BookingKind.train
      ? p.facts.fromStation
      : null;
  final from = ride.row.fromPlace?.toLowerCase() ?? '';
  final hub =
      near != null &&
          (from.contains(near.name.toLowerCase().split(' ').first) ||
              RegExp('\\b${near.code.toLowerCase()}\\b').hasMatch(from))
      ? near
      : null;
  final road = hub == null ? 45 : _max(hopMinutes(hub.km * 1000), 15);
  final spare = switch (ride.kind) {
    BookingKind.flight => p.india ? 120 : 180,
    BookingKind.train => 45,
    _ => 25,
  };
  return (
    ride: ride,
    at: ride.row.startAt.subtract(Duration(minutes: road + spare)),
    road: road,
    hub: hub,
    spare: spare,
    to: switch (ride.kind) {
      BookingKind.flight => 'the airport',
      BookingKind.train => 'the station',
      BookingKind.bus => 'the bus stop',
      _ => 'the start',
    },
  );
}
