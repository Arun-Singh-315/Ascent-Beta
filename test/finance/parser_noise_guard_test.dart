import 'package:ascent/core/finance/fin_parser.dart';
import 'package:ascent/core/radar/radar_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2027, 1, 1, 10, 0);

  group('parseRadar spam & false-bill guards', () {
    test(
      'ignores cashback/offer/voucher/recharge spam mentioning bill & Rs 70',
      () {
        expect(
          parseRadar(
            body:
                'Get Rs 70 cashback on your electricity bill due 5 Jan. Apply now!',
            receivedAt: now,
          ),
          isNull,
        );
        expect(
          parseRadar(
            body:
                'Recharge with Rs 90 data pack before your plan expires on 3 Jan 2027.',
            receivedAt: now,
          ),
          isNull,
        );
        expect(
          parseRadar(
            body: 'Save ₹70 with voucher on your next bill due today.',
            receivedAt: now,
          ),
          isNull,
        );
        expect(
          parseRadar(
            body: 'Your bill is due soon. Pay online.',
            receivedAt: now,
          ),
          isNull,
        );
      },
    );

    test('still catches legitimate utility bills with biller & due date', () {
      final s = parseRadar(
        body: 'Your Airtel Broadband bill of Rs 999 is due on 10 Jan 2027.',
        receivedAt: now,
      );
      expect(s, isNotNull);
      expect(s!.kind, RadarKind.bill);
      expect(s.amountMinor, 99900);
    });
  });

  group('FinParser promo/cashback amount guards', () {
    const parser = FinParser();

    test('ignores promo/voucher/bill-generated SMS', () {
      expect(
        parser.parse(
          body: 'Save ₹90 on your next order with voucher code SAVE90.',
          receivedAt: now,
          sender: 'VK-PROMO',
        ),
        isNull,
      );
      expect(
        parser.parse(
          body: 'Your e-statement for Rs 90 cashback has been generated.',
          receivedAt: now,
          sender: 'AD-HDFCBK',
        ),
        isNull,
      );
    });

    test('picks real spent amount instead of cashback/discount amount', () {
      final p = parser.parse(
        body:
            'Paid Rs 500 to Corner Cafe via UPI (flat Rs 70 off applied). Avl bal Rs 12000.',
        receivedAt: now,
        sender: 'VM-HDFCBK',
      );
      expect(p, isNotNull);
      expect(p!.amountMinor, 50000);
    });
  });
}
