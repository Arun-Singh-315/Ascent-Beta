import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/features/money/money_data.dart';
import 'package:ascent/features/money/money_tips.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());
  final now = DateTime(2026, 12, 12, 20);

  Future<void> pay(String title, double amount, DateTime at, String cat) =>
      db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: title,
          amount: amount,
          date: at,
          category: Value(cat),
        ),
      );

  Future<List<FinanceTransaction>> all() =>
      db.select(db.financeTransactionTable).get();

  test('food out this week: what cooking two at home keeps', () async {
    for (final (d, amt) in [(12, 300.0), (11, 450.0), (9, 300.0), (8, 150.0)]) {
      await pay('Swiggy', amt, DateTime(2026, 12, d, 21), FinCategory.food);
    }
    // Older than a week: not counted.
    await pay('Zomato', 900, DateTime(2026, 12, 1, 21), FinCategory.food);
    final tips = moneyTips(await all(), now);
    expect(tips.single.kind, TipKind.food);
    expect(tips.single.title, 'Food out ₹1,200 this week');
    expect(tips.single.detail, '4 times. Cook 2 at home, keep about ₹400');
    expect(tips.single.category, FinCategory.food);
  });

  test('repeating payments a month, and the one to drop', () async {
    for (final m in [9, 10, 11, 12]) {
      await pay(
        'Netflix',
        649,
        DateTime(2026, m, 5),
        FinCategory.subscriptions,
      );
      await pay(
        'Spotify',
        119,
        DateTime(2026, m, 7),
        FinCategory.subscriptions,
      );
    }
    final tips = moneyTips(await all(), now);
    final subs = tips.singleWhere((t) => t.kind == TipKind.subscriptions);
    expect(subs.detail, startsWith('2 payments'));
    expect(subs.detail, contains('Spotify'));
  });

  test('the biggest rise on last month; nothing to say is nothing', () async {
    expect(moneyTips(const [], now), isEmpty);
    await pay('Amazon', 500, DateTime(2026, 11, 5), FinCategory.shopping);
    await pay('Amazon', 1500, DateTime(2026, 12, 5), FinCategory.shopping);
    final range = MoneyRange.of(MoneyPeriod.month, now);
    final txns = await all();
    final o = MoneyOverview.build(MoneyPeriod.month, range, txns);
    final tips = moneyTips(txns, now, overview: o);
    expect(tips.single.title, 'Shopping up ₹1,000');
  });

  test('coming up: subscriptions, SIPs and bills due soon', () async {
    for (final m in [9, 10, 11]) {
      await pay(
        'Netflix',
        649,
        DateTime(2026, m, 15),
        FinCategory.subscriptions,
      );
      await pay(
        'Axis Bluechip SIP',
        2000,
        DateTime(2026, m, 20),
        FinCategory.investments,
      );
      await pay('Electricity', 1200, DateTime(2026, m, 2), FinCategory.bills);
    }
    final up = upcomingPayments(await all(), DateTime(2026, 12, 12));
    expect(
      [for (final u in up) u.payment.title],
      ['Netflix', 'Axis Bluechip SIP'],
    );
    expect(up.first.kind, PaymentKind.subscription);
    expect(upcomingWhen(up.first), 'Renews in 3 days');
    expect(up.last.kind, PaymentKind.sip);
    expect(monthlySaving(await all(), DateTime(2026, 12, 12)), 200000);
  });
}
