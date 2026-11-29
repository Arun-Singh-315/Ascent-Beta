import 'package:ascent/features/money/money_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('inr uses Indian grouping and whole rupees', () {
    expect(inr(208345), '₹2,08,345');
    expect(inr(1250.6), '₹1,251');
    expect(inr(0), '₹0');
    expect(inr(12345678), '₹1,23,45,678');
  });
}
