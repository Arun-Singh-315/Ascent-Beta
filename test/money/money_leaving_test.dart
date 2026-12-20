import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/core/radar/radar_parser.dart';
import 'package:ascent/features/money/money_leaving.dart';
import 'package:flutter_test/flutter_test.dart';

FinanceTransaction _tx(
  int id,
  String title,
  double amount,
  DateTime date, {
  String category = FinCategory.subscriptions,
}) => FinanceTransaction(
  id: id,
  title: title,
  amount: amount,
  type: 'expense',
  category: category,
  date: date,
  account: 'UPI',
  isRecurring: false,
  createdAt: date,
  amountMinor: (amount * 100).round(),
  currency: 'INR',
  kind: 'purchase',
  origin: 'sms',
  userEdited: false,
);

void main() {
  final now = DateTime(2026, 12, 20, 9);
  var id = 0;
  List<FinanceTransaction> monthly(
    String name,
    double amount,
    int day, {
    String category = FinCategory.subscriptions,
  }) => [
    for (final m in [9, 10, 11])
      _tx(++id, name, amount, DateTime(2026, m, day), category: category),
  ];

  test('what repeats and what the bank said, one line per payee', () {
    final txns = [
      ...monthly('Netflix', 649, 22),
      ...monthly('Groww SIP', 2000, 5, category: FinCategory.investments),
      ...monthly('Electricity', 1200, 2, category: FinCategory.bills),
    ];
    final signals = [
      // The bank's notice: Netflix goes up, and comes a day earlier.
      (
        const RadarSignal(
          kind: RadarKind.preDebit,
          merchant: 'Netflix',
          amountMinor: 79900,
          dueDate: null,
        ),
        DateTime(2026, 12, 19),
      ),
      (
        RadarSignal(
          kind: RadarKind.preDebit,
          merchant: 'Netflix',
          amountMinor: 79900,
          dueDate: DateTime(2026, 12, 21),
        ),
        DateTime(2026, 12, 20, 8),
      ),
      (
        RadarSignal(
          kind: RadarKind.cardStatement,
          merchant: 'HDFC Credit Card',
          amountMinor: 1834000,
          dueDate: DateTime(2027, 1, 2),
        ),
        DateTime(2026, 12, 15),
      ),
      (
        RadarSignal(
          kind: RadarKind.failedPayment,
          merchant: 'Jio',
          amountMinor: 34900,
          dueDate: DateTime(2026, 12, 19),
        ),
        DateTime(2026, 12, 19, 18),
      ),
    ];
    final l = leavingSoon(txns: txns, signals: signals, now: now);
    expect(
      [for (final x in l) x.name],
      ['Jio', 'Netflix', 'Electricity', 'HDFC Credit Card', 'Groww SIP'],
    );
    expect(l.first.kind, LeaveKind.failed);
    final n = l[1];
    expect(
      (n.on, n.amountMinor, n.wasMinor, n.fromSms),
      (DateTime(2026, 12, 21), 79900, 64900, true),
    );
    expect(leavingWhen(n, now), 'Tomorrow');
    expect(leavingWhat(n), 'renews');
    expect(l[3].kind, LeaveKind.card);
    expect(l.last.kind, LeaveKind.sip);
  });

  test('paid, skipped and stopped payments leave the list', () {
    final txns = [...monthly('Netflix', 649, 22)];
    final first = leavingSoon(txns: txns, now: now).single;
    expect(leavingSoon(txns: txns, now: now, done: {first.id}), isEmpty);
    final stopped = {first.key: DateTime(2026, 12, 20)};
    expect(leavingSoon(txns: txns, now: now, stopped: stopped), isEmpty);
    // Paid again after you stopped it: it is back.
    final again = [...txns, _tx(99, 'Netflix', 649, DateTime(2026, 12, 20, 8))];
    expect(leavingSoon(txns: again, now: now, stopped: stopped), hasLength(1));
  });

  test('a bank notice already paid is not shown', () {
    final signal = (
      RadarSignal(
        kind: RadarKind.bill,
        merchant: 'Electricity',
        amountMinor: 120000,
        dueDate: DateTime(2026, 12, 24),
      ),
      DateTime(2026, 12, 18),
    );
    expect(
      leavingSoon(txns: const [], signals: [signal], now: now),
      hasLength(1),
    );
    final paid = [
      _tx(1, 'Electricity', 1200, DateTime(2026, 12, 22), category: 'Bills'),
    ];
    expect(leavingSoon(txns: paid, signals: [signal], now: now), isEmpty);
  });
}
