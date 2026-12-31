import 'package:ascent/core/validation/input_validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isJunkText', () {
    test('rejects placeholders, test words, digits-only & repeated chars', () {
      for (final bad in [
        '',
        '   ',
        'test',
        'Testing',
        'TESTER',
        'asdf',
        'qwerty',
        '12345',
        '---',
        'aaaa',
        'xxx',
        'n/a',
        'dummy',
        'temp',
        'test test',
      ]) {
        expect(isJunkText(bad), isTrue, reason: 'expected junk for "$bad"');
      }
    });

    test('accepts real destinations, titles & Unicode names', () {
      for (final good in [
        'Jaipur',
        'New Delhi',
        'Bangkok',
        'Goa',
        'Annual summit',
        'जयपुर',
        'Day 1 check-in',
      ]) {
        expect(isJunkText(good), isFalse, reason: 'expected valid for "$good"');
      }
    });
  });

  group('validatePlaceName / validateHumanName / validateTitle', () {
    test('blocks empty, too-short, too-long & junk destinations', () {
      expect(validatePlaceName(''), isNotNull);
      expect(validatePlaceName('a'), isNotNull);
      expect(validatePlaceName('testing'), isNotNull);
      expect(validatePlaceName('1234'), isNotNull);
      expect(validatePlaceName('X' * 90), isNotNull);
      expect(validatePlaceName('Jaipur'), isNull);
      expect(validatePlaceName('New Delhi'), isNull);
    });

    test('blocks junk human names & duplicates', () {
      expect(validateHumanName(''), isNotNull);
      expect(validateHumanName('test'), isNotNull);
      expect(validateHumanName('R'), isNotNull);
      expect(validateHumanName('Priya'), isNull);
      expect(
        validateUniqueName('jaipur', ['Jaipur', 'Kochi'], field: 'City'),
        isNotNull,
      );
      expect(
        validateUniqueName('Jaipur', ['Jaipur'], allowSameAs: 'jaipur'),
        isNull,
      );
    });
  });

  group('validateAmount / validateWholeNumber / validateDateRange', () {
    test('enforces finite min/max & decimal precision on money amounts', () {
      expect(validateAmount(''), isNotNull);
      expect(validateAmount('0'), isNotNull);
      expect(validateAmount('-500'), isNotNull);
      expect(validateAmount('abc'), isNotNull);
      expect(validateAmount('100000000000'), isNotNull);
      expect(validateAmount('12.345'), isNotNull);
      expect(validateAmount('₹1,250.50'), isNull);
      expect(validateAmount('', required: false), isNull);
      expect(validateAmount('5000', min: 1, max: 1000), isNotNull);
    });

    test('rejects negative & absurd whole numbers', () {
      expect(validateWholeNumber('-5', min: 0, max: 10000), isNotNull);
      expect(validateWholeNumber('99999', min: 0, max: 10000), isNotNull);
      expect(validateWholeNumber('3.5', min: 0, max: 10000), isNotNull);
      expect(validateWholeNumber('30', min: 0, max: 10000), isNull);
      expect(validateWholeNumber(''), isNull);
    });

    test('rejects end before start & overly long trips', () {
      expect(
        validateDateRange(DateTime(2026, 12, 20), DateTime(2026, 12, 18)),
        isNotNull,
      );
      expect(
        validateDateRange(DateTime(2026, 1, 1), DateTime(2028, 1, 1)),
        isNotNull,
      );
      expect(
        validateDateRange(DateTime(2026, 12, 18), DateTime(2026, 12, 18)),
        isNull,
      );
    });
  });

  group('validateUpiId & validateMasterPin', () {
    test('validates UPI format', () {
      expect(validateUpiId(''), isNotNull);
      expect(validateUpiId('not-a-upi'), isNotNull);
      expect(validateUpiId('name@bank'), isNull);
    });

    test('rejects trivially weak 4-digit PINs', () {
      expect(validateMasterPin('12'), isNotNull);
      expect(validateMasterPin('abcd'), isNotNull);
      expect(validateMasterPin('0000'), isNotNull);
      expect(validateMasterPin('1234'), isNotNull);
      expect(validateMasterPin('4321'), isNotNull);
      expect(validateMasterPin('7391'), isNull);
    });
  });
}
