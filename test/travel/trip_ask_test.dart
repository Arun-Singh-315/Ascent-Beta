import 'package:ascent/core/travel/trip_ask.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A Wednesday.
  final now = DateTime(2026, 12, 16, 10);
  TripAsk ask(String s) => parseTripAsk(s, now);
  DateTime d(int day, [int m = 12, int y = 2026]) => DateTime(y, m, day);

  for (final (said, place, start, days, people) in [
    ('Amarkantak', 'Amarkantak', null, null, <String>[]),
    ('Goa with free afternoons', 'Goa', null, null, <String>[]),
    ('Goa with Neha next Friday', 'Goa', d(25), null, ['Neha']),
    ('Goa with Neha and Ravi this weekend', 'Goa', d(19), 2, ['Neha', 'Ravi']),
    ('amarkantak this weekend 3 days', 'amarkantak', d(18), 3, <String>[]),
    ('trip to Manali for 5 days', 'Manali', null, 5, <String>[]),
    ('i want to go to hampi on 20 dec', 'hampi', d(20), null, <String>[]),
    ('Varanasi 20 to 22 dec', 'Varanasi', d(20), 3, <String>[]),
    ('jaipur 28 dec to 2 jan', 'jaipur', d(28), 6, <String>[]),
    ('Plan a trip to Leh in june', 'Leh', d(5, 6, 2027), null, <String>[]),
    ('munnar tomorrow 2 nights', 'munnar', d(17), 3, <String>[]),
    ('Orchha saturday', 'Orchha', d(19), null, <String>[]),
    ('rishikesh with my friends', 'rishikesh', null, null, <String>[]),
    ('weekend trip to lonavala', 'lonavala', null, null, <String>[]),
    (
      "let's go to Pondicherry next weekend",
      'Pondicherry',
      d(26),
      2,
      <String>[],
    ),
    ('Paris 5 jan', 'Paris', d(5, 1, 2027), null, <String>[]),
    (
      'Golden Temple, Amritsar',
      'Golden Temple, Amritsar',
      null,
      null,
      <String>[],
    ),
    ('Mon', 'Mon', null, null, <String>[]),
    ('Mayabunder', 'Mayabunder', null, null, <String>[]),
    ('goa from 24th to 27th december with Karan', 'goa', d(24), 4, ['Karan']),
  ]) {
    test('"$said"', () {
      final a = ask(said);
      expect(a.place, place);
      expect(a.start, start);
      expect(a.days, days);
      expect(a.people, people);
    });
  }

  for (final (said, place, from) in [
    ('amarkantak from jabalpur today for 2 days', 'amarkantak', 'jabalpur'),
    ('from Pune to Goa with Neha', 'Goa', 'Pune'),
    ('Goa from 20 to 22 dec', 'Goa', null),
    ('Kasol from home', 'Kasol', null),
    ('Leh from New Delhi for a week', 'Leh', 'New Delhi'),
  ]) {
    test('start of "$said"', () {
      final a = ask(said);
      expect((a.place, a.from), (place, from));
    });
  }
  test('alone is understood', () => expect(ask('Kasol solo').alone, isTrue));
}
