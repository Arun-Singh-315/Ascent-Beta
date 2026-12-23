import 'trip_facts.dart';

/// An app (or its web page) where something can be booked.
class BookingApp {
  const BookingApp(
    this.name,
    this.uri, {
    this.package,
    this.note,
    this.filled = false,
  });
  final String name;
  final Uri uri;

  /// Opens there when it's installed.
  final String? package;
  final String? note;

  /// The link carries the place and dates, so it goes before just opening
  /// the app.
  final bool filled;
}

enum BookFor { train, fly, bus, cab, stay, events }

String _iso(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Apps for [what], the one to show first; the rest sit behind "More apps".
/// The place and dates are filled in where the app's link allows it.
List<BookingApp> bookingApps(
  BookFor what, {
  required String place,
  String? from,
  HubStop? fromHub,
  HubStop? toHub,
  required DateTime start,
  required DateTime end,
  required bool india,
  int people = 1,
  double? lat,
  double? lon,
}) {
  Uri u(String host, [String path = '/', Map<String, String>? q]) =>
      Uri.https(host, path, q);
  final d = _iso(start);
  switch (what) {
    case BookFor.train:
      return [
        // Opens on this very journey; IRCTC's own page starts empty.
        if (fromHub != null && toHub != null)
          BookingApp(
            'ConfirmTkt',
            u(
              'www.confirmtkt.com',
              '/rbooking/trains/from/${fromHub.code}/to/${toHub.code}/${'${start.day}'.padLeft(2, '0')}-${'${start.month}'.padLeft(2, '0')}-${start.year}',
            ),
            package: 'com.confirmtkt.lite',
            filled: true,
            note: 'Your trains that day, with live seats and fares',
          ),
        BookingApp(
          'IRCTC',
          u('www.irctc.co.in', '/nget/train-search'),
          package: 'cris.org.in.prs.ima',
          note: 'The railway’s own app',
        ),
        BookingApp(
          'ixigo trains',
          u('www.ixigo.com', '/trains'),
          package: 'com.ixigo.train.ixitrain',
        ),
      ];
    case BookFor.fly:
      return [
        BookingApp(
          'Google Flights',
          u('www.google.com', '/travel/flights', {
            'q':
                'Flights from ${fromHub?.code ?? from ?? ''} to ${toHub?.code ?? place} on $d${end.isAfter(start) ? ' through ${_iso(end)}' : ''}',
          }),
          note: 'Compares the airlines',
          filled: true,
        ),
        if (fromHub != null && toHub != null)
          BookingApp(
            'Skyscanner',
            u(
              'www.skyscanner.co.in',
              '/transport/flights/${fromHub.code.toLowerCase()}/${toHub.code.toLowerCase()}/${d.substring(2).replaceAll('-', '')}/${end.isAfter(start) ? '${_iso(end).substring(2).replaceAll('-', '')}/' : ''}',
            ),
            package: 'net.skyscanner.android.main',
            filled: true,
          ),
        BookingApp(
          'MakeMyTrip',
          u('www.makemytrip.com', '/flights/'),
          package: 'com.makemytrip',
        ),
        if (india)
          BookingApp(
            'IndiGo',
            u('www.goindigo.in'),
            package: 'in.goindigo.android',
          ),
      ];
    case BookFor.bus:
      return [
        BookingApp('redBus', u('www.redbus.in'), package: 'in.redbus.android'),
        if (india)
          BookingApp(
            'AbhiBus',
            u('www.abhibus.com'),
            package: 'com.app.abhibus',
          ),
      ];
    case BookFor.cab:
      return [
        BookingApp(
          'Uber',
          u('m.uber.com', '/ul/', {
            'action': 'setPickup',
            'pickup': 'my_location',
            if (lat != null && lon != null) ...{
              'dropoff[latitude]': '$lat',
              'dropoff[longitude]': '$lon',
              'dropoff[nickname]': place,
            },
          }),
          package: 'com.ubercab',
          filled: true,
        ),
        if (india) ...[
          BookingApp(
            'Ola',
            u('book.olacabs.com'),
            package: 'com.olacabs.customer',
          ),
          BookingApp(
            'Rapido',
            u('www.rapido.bike'),
            package: 'com.rapido.passenger',
          ),
        ],
      ];
    case BookFor.stay:
      return [
        BookingApp(
          'Booking.com',
          u('www.booking.com', '/searchresults.html', {
            'ss': place,
            'checkin': d,
            'checkout': _iso(end),
            'group_adults': '$people',
            'no_rooms': '${(people / 2).ceil()}',
          }),
          package: 'com.booking',
          filled: true,
          note: 'Opens on your place and dates',
        ),
        BookingApp(
          'Airbnb',
          u('www.airbnb.co.in', '/s/$place/homes', {
            'checkin': d,
            'checkout': _iso(end),
            'adults': '$people',
          }),
          package: 'com.airbnb.android',
          filled: true,
        ),
        BookingApp(
          'MakeMyTrip',
          u('www.makemytrip.com', '/hotels/'),
          package: 'com.makemytrip',
        ),
        if (india)
          BookingApp(
            'Goibibo',
            u('www.goibibo.com', '/hotels/'),
            package: 'com.goibibo',
          ),
      ];
    case BookFor.events:
      final slug = place
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      return [
        if (india)
          BookingApp(
            'BookMyShow',
            u(
              'in.bookmyshow.com',
              slug.isEmpty ? '/explore/events' : '/explore/events-$slug',
            ),
            package: 'com.bt.bms',
            filled: slug.isNotEmpty,
            note: 'Events, shows, comedy & activities',
          ),
        BookingApp(
          'Google Things to do',
          u('www.google.com', '/travel/things-to-do', {'dest': place}),
          filled: place.trim().isNotEmpty,
        ),
      ];
  }
}
