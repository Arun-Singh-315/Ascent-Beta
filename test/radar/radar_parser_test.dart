import 'package:ascent/core/radar/radar_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final received = DateTime(2026, 11, 20, 15, 14);

  test('the real HDFC e-mandate becomes a monthly due on the 20th', () {
    final s = parseRadar(
      sender: 'alerts@hdfcbank.bank.in',
      receivedAt: received,
      body:
          'Dear Customer, Greetings from HDFC Bank! Your payment for Anthropic '
          'is registered for E-mandate (Auto payment) using your HDFC Bank '
          'Debit Card ending 9469. E-mandate Details: Current transaction '
          'amount: INR 2399.00 Maximum transaction amount: INR 2399.00 '
          'Frequency: monthly Start date: 20/11/2026 End date: 20/11/2046 '
          'SI Hub ID: YlJjxPD2oH To manage your E-mandates, please visit: '
          'https://merchantmandate.hdfc.bank.in Note: Recurring payments will '
          'continue even if Online Transactions are disabled on your card.',
    )!;
    expect(s.kind, RadarKind.mandate);
    expect(s.merchant, 'Anthropic');
    expect(s.amountMinor, 239900);
    expect(s.cycle, RadarCycle.monthly);
    expect(s.dueDate, DateTime(2026, 12, 20));
    expect(s.cardLast4, '9469');
    expect(s.label, 'Anthropic · ₹2,399');
  });

  test('the real HDFC decline becomes a failed payment with its reason', () {
    final s = parseRadar(
      sender: 'alerts@hdfcbank.bank.in',
      receivedAt: received,
      body:
          'Dear Customer, Greetings from HDFC Bank! Here is an important '
          'update for you. We\'d like to inform you that a transaction using '
          'your HDFC Bank Debit Card ending with 9469 could not be completed. '
          'International Online usage disabled on your HDFC Bank Debit Card.',
    )!;
    expect(s.kind, RadarKind.failedPayment);
    expect(s.cardLast4, '9469');
    expect(s.reason, 'International online use is off on the card');
    expect(s.dueDate, DateTime(2026, 11, 20));
  });

  test('a card statement gives the total and its due date', () {
    final s = parseRadar(
      receivedAt: received,
      body:
          'Your HDFC Bank Credit Card XX1234 statement is generated. Total '
          'amount due: Rs 12,450.00, minimum amount due Rs 620. Payment due '
          'date 05-Jan-27.',
    )!;
    expect(s.kind, RadarKind.cardStatement);
    expect(s.amountMinor, 1245000);
    expect(s.dueDate, DateTime(2027, 1, 5));
    expect(s.cardLast4, '1234');
  });

  test('a bill, a debit announced ahead and a renewal', () {
    final bill = parseRadar(
      receivedAt: received,
      body:
          'Your BESCOM electricity bill of Rs 1,240 for account 123 is due on '
          '18-Dec-26. Pay now to avoid late fee.',
    )!;
    expect(bill.kind, RadarKind.bill);
    expect(bill.amountMinor, 124000);
    expect(bill.dueDate, DateTime(2026, 12, 18));

    final pre = parseRadar(
      receivedAt: received,
      body:
          'Rs 649.00 will be debited from your HDFC Bank Card ending 9469 '
          'towards NETFLIX on 18-Dec-26.',
    )!;
    expect(pre.kind, RadarKind.preDebit);
    expect(pre.merchant, 'Netflix');
    expect(pre.amountMinor, 64900);
    expect(pre.dueDate, DateTime(2026, 12, 18));

    final renew = parseRadar(
      receivedAt: received,
      body: 'Your Spotify Premium plan renews on 22 Dec 2026 for Rs 119.',
    )!;
    expect(renew.kind, RadarKind.renewal);
    expect(renew.merchant, 'Spotify Premium');
    expect(renew.dueDate, DateTime(2026, 12, 22));
  });

  test('OTPs, offers and money already moved are not radar items', () {
    for (final body in [
      '123456 is your OTP for payment of Rs 500 to Amazon.',
      'Pre-approved loan offer of up to Rs 5,00,000. Apply now!',
      'Rs 500 debited from a/c XX1234 to Swiggy on 12-Dec-26.',
    ]) {
      expect(parseRadar(body: body, receivedAt: received), isNull, reason: body);
    }
  });

  test('next due keeps the day of the month, last day in a short month', () {
    final from = DateTime(2027, 2, 1);
    expect(
      nextDue(DateTime(2026, 11, 30), RadarCycle.monthly, from),
      DateTime(2027, 2, 28),
    );
    expect(
      nextDue(DateTime(2026, 11, 20), RadarCycle.monthly, from),
      DateTime(2027, 2, 20),
    );
  });

  test('rupees are grouped the Indian way', () {
    expect(rupees(239900), '₹2,399');
    expect(rupees(12345678900), '₹12,34,56,789');
    expect(rupees(124050), '₹1,240.50');
  });
}
