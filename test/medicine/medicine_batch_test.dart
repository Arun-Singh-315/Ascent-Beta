import 'package:ascent/core/medicine/medicine_catalog.dart';
import 'package:ascent/features/medicine/medicine_quick_add_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('several lines become one medicine each', () {
    final b = medicineBatch(
      'Dolo 650 twice a day after food, 5 days\n\nCetirizine at night\n'
      'Pantoprazole before breakfast\nORS thrice a day',
      MedicineSystem.allopathy,
    );
    expect(b.length, 4);
    expect(b.first.name.toLowerCase(), contains('dolo'));
    expect(b.first.days, 5);
  });

  test('one line stays a single medicine, not a batch', () {
    expect(medicineBatch('Dolo 650', MedicineSystem.allopathy), isEmpty);
    expect(medicineBatch('', MedicineSystem.allopathy), isEmpty);
  });

  test('the preview does not repeat the strength', () {
    final b = medicineBatch(
      'Dolo 650 twice a day\nCetirizine at night',
      MedicineSystem.allopathy,
    );
    expect(batchLabel(b.first), isNot(contains('650 650')));
  });
}
