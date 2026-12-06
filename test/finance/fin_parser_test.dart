import 'package:ascent/core/finance/fin_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fin_corpus.dart';

void main() {
  const parser = FinParser();
  final received = DateTime(2026, 12, 3, 14, 30);

  group('reads real money movements', () {
    for (final s in transactions) {
      final e = s.expect!;
      test('${s.sender}: ${s.body.split('\n').first}', () {
        final p = parser.parse(
          body: s.body,
          sender: s.sender,
          receivedAt: received,
        );
        expect(p, isNotNull, reason: s.body);
        expect(p!.amountMinor, e.minor, reason: '$p');
        expect(p.currency, e.currency, reason: '$p');
        expect(p.direction.name, e.direction, reason: '$p');
        expect(p.kind.name, e.kind, reason: '$p');
        if (e.account != null) expect(p.accountLast4, e.account, reason: '$p');
        if (e.ref != null) expect(p.refId, e.ref, reason: '$p');
        if (e.merchant != null) {
          expect(
            p.merchantRaw?.toLowerCase(),
            e.merchant!.toLowerCase(),
            reason: '$p',
          );
        }
        if (e.bank != null) expect(p.bank, e.bank, reason: '$p');
        expect(p.confidence, greaterThanOrEqualTo(.6), reason: '$p');
      });
    }
  });

  group('ignores everything that is not a completed transaction', () {
    for (final s in notTransactions) {
      test('${s.sender}: ${s.body}', () {
        expect(
          parser.parse(body: s.body, sender: s.sender, receivedAt: received),
          isNull,
        );
      });
    }
  });

  test('amounts become exact paise', () {
    expect(FinParser.toMinor('1,47,550.5'), 14755050);
    expect(FinParser.toMinor('250'), 25000);
    expect(FinParser.toMinor('0.07'), 7);
  });

  test(
    'dates: same day keeps arrival time, older day keeps midday, stated time wins',
    () {
      DateTime at(String body) => parser
          .parse(body: body, sender: 'VM-HDFCBK', receivedAt: received)!
          .occurredAt;
      expect(
        at('Rs.10 debited from A/c XX1234 on 03-12-26 to SHOP. Ref 123456789'),
        received,
      );
      expect(
        at('Rs.10 debited from A/c XX1234 on 01-12-26 to SHOP. Ref 123456789'),
        DateTime(2026, 12, 1, 12),
      );
      expect(
        at(
          'INR 10 debited A/c no. XX5678 02-12-26, 09:14:22 UPI/P2M/123456789/SHOP',
        ),
        DateTime(2026, 12, 2, 9, 14, 22),
      );
      expect(at('Rs.10 debited from A/c XX1234 on 03Dec26 to SHOP'), received);
      expect(
        at('Rs.10 debited from A/c XX1234 on 2026-11-30 to SHOP'),
        DateTime(2026, 11, 30, 12),
      );
    },
  );
}
