import 'package:ascent/core/calendar/special_occasion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('New Year 2027 returns New Year greeting and intention action', () {
    final o = specialOccasionFor(DateTime(2027, 1, 1), firstName: 'alex');
    expect(o, isNotNull);
    expect(o!.theme, OccasionTheme.newYear);
    expect(o.title, 'Happy New Year, Alex');
    expect(o.eyebrow, 'NEW YEAR · 2027');
    expect(o.actionRoute, '/morning-checkin');
  });

  test('User birthday takes priority over New Year', () {
    final o = specialOccasionFor(
      DateTime(2027, 1, 1),
      dateOfBirth: DateTime(1995, 1, 1),
      firstName: 'sam',
    );
    expect(o, isNotNull);
    expect(o!.theme, OccasionTheme.birthday);
    expect(o.title, 'Happy Birthday, Sam');
  });

  test('Variable festivals resolve accurately (Diwali 2027 & Holi 2027)', () {
    final diwali = specialOccasionFor(DateTime(2027, 10, 29));
    expect(diwali?.title, 'Happy Diwali');
    expect(diwali?.theme, OccasionTheme.diwali);

    final holi = specialOccasionFor(DateTime(2027, 3, 22));
    expect(holi?.title, 'Happy Holi');
    expect(holi?.theme, OccasionTheme.holi);
  });

  test('National days and Christmas match cleanly', () {
    expect(
      specialOccasionFor(DateTime(2027, 1, 26))?.title,
      'Happy Republic Day',
    );
    expect(
      specialOccasionFor(DateTime(2027, 8, 15))?.title,
      'Happy Independence Day',
    );
    expect(
      specialOccasionFor(DateTime(2027, 12, 25))?.title,
      'Merry Christmas',
    );
  });

  test(
    'First of month gives calm fresh-start note; regular day returns null',
    () {
      final feb1 = specialOccasionFor(DateTime(2027, 2, 1));
      expect(feb1?.theme, OccasionTheme.freshMonth);
      expect(feb1?.title, 'Welcome to February');

      expect(specialOccasionFor(DateTime(2027, 4, 14)), isNull);
    },
  );
}
