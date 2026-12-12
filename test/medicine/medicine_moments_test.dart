import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_moments.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine _med(
  int id,
  String name, {
  int? plan,
  String times = '["09:00"]',
  int? stock,
  int days = 30,
  int every = 1,
  int units = 1,
  DateTime? start,
  bool active = true,
}) => Medicine(
  id: id,
  name: name,
  purpose: '',
  carePlanId: plan,
  dosage: '1 tablet',
  scheduledTimes: times,
  durationDays: days,
  startDate: start ?? DateTime(2026, 12, 1),
  instructions: '',
  type: 'tablet',
  isActive: active,
  stockCount: stock,
  unitsPerDose: units,
  system: 'allopathy',
  everyDays: every,
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  final now = DateTime(2026, 12, 12, 9);
  String? heart(Medicine m) => m.carePlanId == 1 ? 'Heart' : null;

  test('a moment reads by care plan, not pill by pill', () {
    final meds = [
      _med(1, 'Ecosprin', plan: 1),
      _med(2, 'Metoprolol', plan: 1),
      _med(3, 'Clopidogrel', plan: 1),
      _med(4, 'Vitamin D3'),
    ];
    expect(momentSummary(meds, heart), 'Heart · 3 · Vitamin D3');
    // One of a plan keeps its own name.
    expect(
      momentSummary([meds.first, meds.last], heart),
      'Ecosprin · Vitamin D3',
    );
    final many = [for (var i = 0; i < 6; i++) _med(10 + i, 'M$i')];
    expect(momentSummary(many, heart), 'M0 · M1 · M2 · +3');
    expect(momentSummary(const [], heart), '');
  });

  test('stock lasts by doses a day; low ones come first', () {
    final twice = _med(1, 'Metoprolol', times: '["09:00","21:00"]', stock: 6);
    final alt = _med(2, 'D3', stock: 4, every: 7);
    final plenty = _med(3, 'Iron', stock: 60);
    final untracked = _med(4, 'B12');
    expect(daysLeft(twice), 3);
    expect(daysLeft(alt), 28);
    expect(daysLeft(untracked), isNull);
    expect(runningLow([plenty, alt, twice, untracked], now), [(twice, 3)]);
    // Not worth buying more when the course ends first.
    final ending = _med(5, 'Pan', stock: 2, days: 12);
    expect(runningLow([ending], now), isEmpty);
  });

  test('a course ending soon is raised, an open-ended one never', () {
    final ends = _med(1, 'Pantoprazole', days: 14); // Dec 1–14
    final over = _med(2, 'Old', days: 5);
    final open = _med(3, 'Daily', days: 0);
    expect(endingSoon([ends, over, open], now), [
      (ends, DateTime(2026, 12, 14)),
    ]);
    expect(lastDay(open), isNull);
  });
}
