import 'package:ascent/core/travel/booking_apps.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<BookingApp> apps(BookFor what, {bool hubs = true}) => bookingApps(
    what,
    place: 'Amarkantak',
    from: 'Jabalpur',
    fromHub: hubs ? const HubStop(code: 'JBP', name: 'Jabalpur', km: 2) : null,
    toHub: hubs
        ? const HubStop(code: 'PND', name: 'Pendra Road', km: 17)
        : null,
    start: DateTime(2026, 12, 26),
    end: DateTime(2026, 12, 28),
    india: true,
    people: 3,
    lat: 22.67,
    lon: 81.75,
  );

  test('trains open on the journey and the day', () {
    final t = apps(BookFor.train);
    expect(t.first.uri.path, contains('/from/JBP/to/PND/26-12-2026'));
    expect(t.map((a) => a.name), contains('IRCTC'));
    // With no known station there is nothing to fill in.
    expect(apps(BookFor.train, hubs: false).first.name, 'IRCTC');
  });

  test('rooms open on the place, dates and people', () {
    final q = apps(BookFor.stay).first.uri.queryParameters;
    expect(q['ss'], 'Amarkantak');
    expect((q['checkin'], q['checkout']), ('2026-12-26', '2026-12-28'));
    expect((q['group_adults'], q['no_rooms']), ('3', '2'));
  });

  test('every kind has somewhere to go, over https', () {
    for (final w in BookFor.values) {
      expect(apps(w), isNotEmpty, reason: w.name);
      expect(apps(w).every((a) => a.uri.scheme == 'https'), isTrue);
    }
  });
}
