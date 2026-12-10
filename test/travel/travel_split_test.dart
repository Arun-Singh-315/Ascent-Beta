import 'package:ascent/core/travel/travel_split.dart';
import 'package:flutter_test/flutter_test.dart';

const _you = SplitPerson('you', diet: Diet.nonveg, drinks: true);
const _asha = SplitPerson('asha', diet: Diet.veg);
const _ravi = SplitPerson('ravi', diet: Diet.nonveg, drinks: true, nights: 2);
const _neha = SplitPerson('neha', diet: Diet.jain, nights: 3);

double _sum(Map<String, double> m) =>
    (m.values.fold<double>(0, (a, b) => a + b) * 100).round() / 100;

void main() {
  test('equal split adds up to the paisa', () {
    final s = computeSplit(amount: 100, people: [_you, _asha, _ravi]);
    expect(_sum(s), 100);
    expect(s.values.toSet(), {33.34, 33.33});
  });

  test('diet: veg part for everyone, the rest only for non-veg eaters', () {
    final s = computeSplit(
      amount: 2000,
      vegPart: 800,
      mode: SplitMode.diet,
      people: [_you, _asha, _ravi, _neha],
    );
    expect(s['asha'], 200);
    expect(s['neha'], 200);
    expect(s['you'], 800); // 200 veg + 600 non-veg
    expect(s['ravi'], 800);
    expect(_sum(s), 2000);
  });

  test('diet without a veg part, or with nobody non-veg, is equal', () {
    final a = computeSplit(
      amount: 300,
      mode: SplitMode.diet,
      people: [_you, _asha, _ravi],
    );
    expect(a.values.toSet(), {100.0});
    final b = computeSplit(
      amount: 300,
      vegPart: 100,
      mode: SplitMode.diet,
      people: [_asha, _neha],
    );
    expect(b.values.toSet(), {150.0});
  });

  test('drinks: only drinkers pay; nobody marked means equal', () {
    final s = computeSplit(
      amount: 900,
      mode: SplitMode.drinks,
      people: [_you, _asha, _ravi],
    );
    expect(s, {'you': 450.0, 'asha': 0.0, 'ravi': 450.0});
    final e = computeSplit(
      amount: 900,
      mode: SplitMode.drinks,
      people: [_asha, _neha],
    );
    expect(e.values.toSet(), {450.0});
  });

  test('nights: by nights stayed, the trip length for the unset', () {
    final s = computeSplit(
      amount: 9000,
      mode: SplitMode.nights,
      tripNights: 4,
      people: [_you, _ravi, _neha],
    );
    // you 4, ravi 2, neha 3 → 9 nights, ₹1000 a night.
    expect(s, {'you': 4000.0, 'ravi': 2000.0, 'neha': 3000.0});
  });

  test('custom: fixed amounts, the rest shared; too much throws', () {
    final s = computeSplit(
      amount: 1000,
      mode: SplitMode.custom,
      custom: {'asha': 100},
      people: [_you, _asha, _ravi],
    );
    expect(s, {'you': 450.0, 'asha': 100.0, 'ravi': 450.0});
    expect(
      () => computeSplit(
        amount: 100,
        mode: SplitMode.custom,
        custom: {'asha': 150},
        people: [_you, _asha],
      ),
      throwsArgumentError,
    );
  });

  test('defaults follow the category and the group', () {
    expect(defaultSplitMode(BillCategory.food, [_you, _asha]), SplitMode.diet);
    expect(defaultSplitMode(BillCategory.food, [_you, _ravi]), SplitMode.equal);
    expect(
      defaultSplitMode(BillCategory.drinks, [_you, _asha]),
      SplitMode.drinks,
    );
    expect(
      defaultSplitMode(BillCategory.stay, [_you, _neha]),
      SplitMode.nights,
    );
    expect(guessBillCategory('Shack lunch'), BillCategory.food);
    expect(guessBillCategory('Beers at Tito’s'), BillCategory.drinks);
    expect(guessBillCategory('Scooters'), BillCategory.transport);
  });

  test('100 people, odd amount: still exact', () {
    final people = [for (var i = 0; i < 100; i++) SplitPerson('p$i')];
    final s = computeSplit(amount: 12345.67, people: people);
    expect(_sum(s), 12345.67);
  });
}
