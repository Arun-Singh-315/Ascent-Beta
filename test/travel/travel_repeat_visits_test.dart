import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/travel/redesign/travel_hub_screen.dart';

VisitRow _visit(String id, String name, int hour, {String? area}) {
  final at = DateTime(2026, 12, 5, hour);
  return VisitRow(
    id: id,
    name: name,
    area: area,
    at: at,
    named: true,
    settled: true,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  test('same place twice in a day is one row, newest first', () {
    final groups = groupRepeatVisits([
      _visit('a', 'Green Park', 22, area: 'Lake View'),
      _visit('b', 'Cafe', 19),
      _visit('c', 'green park ', 16, area: 'Lake View'),
    ]);
    expect(groups.map((g) => g.map((v) => v.id).toList()), [
      ['a', 'c'],
      ['b'],
    ]);
  });

  test('same name in a different area stays separate', () {
    final groups = groupRepeatVisits([
      _visit('a', 'Starbucks', 10, area: 'North'),
      _visit('b', 'Starbucks', 18, area: 'South'),
    ]);
    expect(groups, hasLength(2));
  });
}
