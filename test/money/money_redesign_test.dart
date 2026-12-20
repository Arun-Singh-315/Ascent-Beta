import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/money_data.dart';
import 'package:ascent/features/money/money_more_screens.dart';
import 'package:ascent/features/money/money_review.dart';
import 'package:ascent/features/money/money_screen.dart';
import 'package:ascent/features/money/money_sort_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

FinanceTransaction _tx(
  int id,
  String title,
  double amount,
  DateTime date, {
  String type = 'expense',
  String? kind,
  String category = 'Other',
  bool recurring = false,
  String? key,
}) => FinanceTransaction(
  id: id,
  title: title,
  amount: amount,
  type: type,
  category: category,
  date: date,
  account: 'UPI',
  isRecurring: recurring,
  createdAt: date,
  amountMinor: (amount * 100).round(),
  currency: 'INR',
  kind: kind,
  merchantKey: key,
  origin: 'manual',
  userEdited: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('the numbers', () {
    final now = DateTime(2026, 12, 15, 12);
    final range = MoneyRange.of(MoneyPeriod.month, now);

    test('spent, refunds, income, net and the trend against last month', () {
      final o = MoneyOverview.build(MoneyPeriod.month, range, [
        _tx(
          1,
          'Swiggy',
          400,
          DateTime(2026, 12, 3),
          category: FinCategory.food,
        ),
        _tx(
          2,
          'Amazon',
          1000,
          DateTime(2026, 12, 5),
          category: FinCategory.shopping,
        ),
        _tx(
          3,
          'Amazon refund',
          300,
          DateTime(2026, 12, 8),
          type: 'refund',
          kind: 'refund',
          category: FinCategory.shopping,
        ),
        _tx(
          4,
          'Salary',
          50000,
          DateTime(2026, 12, 1),
          type: 'income',
          kind: 'income',
        ),
        _tx(
          5,
          'To savings',
          9000,
          DateTime(2026, 12, 2),
          type: 'transfer',
          kind: 'transfer',
        ),
        _tx(6, 'Last month', 2200, DateTime(2026, 11, 10)),
      ], monthlyBudget: 15000);
      expect(o.now.spentMinor, 110000);
      expect(o.now.incomeMinor, 5000000);
      expect(o.now.netMinor, 5000000 - 110000);
      expect(o.prev.spentMinor, 220000);
      expect(o.trend, closeTo(-.5, .001));
      expect(o.budgetLeftMinor, 1500000 - 110000);
      expect(o.bars, hasLength(31));
      expect(o.bars[2], 40000);
      expect(o.bars[7], 0, reason: 'a refund never makes a negative bar');
      expect(o.bars.fold<int>(0, (a, b) => a + b), 140000);
      expect(o.current.map((t) => t.id), isNot(contains(6)));
      expect(o.now.byCategory.keys.first, FinCategory.shopping);
      expect(o.now.byCategory[FinCategory.shopping], 70000);
    });

    test('budgets scale to weeks and years', () {
      final w = MoneyOverview.build(
        MoneyPeriod.week,
        MoneyRange.of(MoneyPeriod.week, now),
        const [],
        monthlyBudget: 30000,
      );
      final y = MoneyOverview.build(
        MoneyPeriod.year,
        MoneyRange.of(MoneyPeriod.year, now),
        const [],
        monthlyBudget: 30000,
      );
      expect(w.budgetMinor, 700000);
      expect(y.budgetMinor, 36000000);
      expect(w.trend, isNull, reason: 'nothing to compare with');
    });

    test('the month in a sentence, and the three kinds of spending', () {
      MoneyOverview of(double food, double shop) =>
          MoneyOverview.build(MoneyPeriod.month, range, [
            _tx(1, 'A', food, DateTime(2026, 12, 3), category: 'Food & Dining'),
            _tx(2, 'B', shop, DateTime(2026, 12, 5), category: 'Shopping'),
            _tx(3, 'A', 900, DateTime(2026, 11, 3), category: 'Food & Dining'),
            _tx(4, 'B', 500, DateTime(2026, 11, 5), category: 'Shopping'),
          ]);
      String say(MoneyOverview o) {
        final v = moneyVerdict(o, MoneyPeriod.month, (m) => '₹${m ~/ 100}')!;
        return '${v.before}${v.change}${v.after}';
      }

      expect(
        say(of(400, 800)),
        'That’s ₹200 less than the same days in November. Shopping went up '
        'the most, food & dining came down.',
      );
      expect(
        say(of(900, 520)),
        'About what it was on the same days in November.',
      );
      expect(MoneyGroup.of(FinCategory.rent), MoneyGroup.mustPay);
      expect(MoneyGroup.of(FinCategory.food), MoneyGroup.everyDay);
      expect(MoneyGroup.of('Something of my own'), MoneyGroup.extras);
      final chosen = _tx(5, 'C', 10, now).copyWith(userEdited: true);
      expect(unsorted([chosen, _tx(6, 'D', 10, now)]).map((t) => t.id), [6]);
    });

    test('weeks start on Monday', () {
      final r = MoneyRange.of(
        MoneyPeriod.week,
        DateTime(2026, 12, 17),
      ); // Thursday
      expect(r.from, DateTime(2026, 12, 14));
      expect(r.to, DateTime(2026, 12, 21));
      expect(r.prevFrom, DateTime(2026, 12, 7));
    });
  });

  group('subscriptions', () {
    final now = DateTime(2026, 12, 20);
    test('a steady monthly payment is found, with its next date', () {
      final found = detectRecurring([
        for (final m in [9, 10, 11, 12])
          _tx(
            m,
            'Netflix',
            649,
            DateTime(2026, m, 5),
            key: 'netflix',
            category: FinCategory.subscriptions,
          ),
        _tx(20, 'Swiggy', 300, DateTime(2026, 12, 1), key: 'swiggy'),
        _tx(21, 'Swiggy', 800, DateTime(2026, 12, 9), key: 'swiggy'),
      ], now);
      expect(found, hasLength(1));
      expect(found.single.title, 'Netflix');
      expect(found.single.cadence, 'Every month');
      expect(found.single.next, DateTime(2027, 1, 4));
      expect(found.single.monthlyMinor, 64900);
    });

    test(
      'changing amounts, a stopped plan and a lone payment are not subscriptions',
      () {
        expect(
          detectRecurring([
            _tx(1, 'Uber', 200, DateTime(2026, 10, 1), key: 'uber'),
            _tx(2, 'Uber', 900, DateTime(2026, 11, 1), key: 'uber'),
            _tx(3, 'Gym', 1500, DateTime(2026, 5, 1), key: 'gym'),
            _tx(4, 'Gym', 1500, DateTime(2026, 6, 1), key: 'gym'),
            _tx(5, 'Coffee', 150, DateTime(2026, 12, 18), key: 'coffee'),
          ], now),
          isEmpty,
        );
      },
    );

    test('marked recurring by hand counts after one', () {
      final f = detectRecurring([
        _tx(1, 'Rent', 20000, DateTime(2026, 12, 1), recurring: true),
      ], now);
      expect(f.single.title, 'Rent');
    });
  });

  group('screens', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(
      WidgetTester tester,
      Widget home, {
      bool dark = false,
      double scale = 1,
      Size size = const Size(390, 1600),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            finCipherProvider.overrideWith(
              (ref) async => const PlainFinCipher(),
            ),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> done(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    Future<int> add(
      String title,
      double amount, {
      String type = 'expense',
      String category = 'Other',
      DateTime? at,
    }) => db.financeDao.insertTransaction(
      FinanceTransactionTableCompanion.insert(
        title: title,
        amount: amount,
        date: at ?? DateTime.now(),
        type: Value(type),
        category: Value(category),
      ),
    );

    /// A bare app alert: not sure enough alone, so it waits for review.
    Future<void> found() async {
      await FinEngine(db).ingest(
        FinRawInput(
          source: FinSource.notification,
          sourceRecordId: 'n1',
          sender: 'com.example.pay',
          body: '₹250 paid to Swiggy',
          receivedAt: DateTime.now(),
        ),
      );
    }

    testWidgets(
      'home: the spent number leads, then income, net and found payments',
      (tester) async {
        await add('Groceries', 1250, category: 'Food & Groceries');
        await add('Salary', 40000, type: 'income');
        await found();
        await pump(tester, const MoneyScreen());
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('money_spent'))).data,
          '₹1,250',
        );
        expect(
          find.text('₹40,000 came in, ₹38,750 of it is still yours.'),
          findsOneWidget,
        );
        expect(find.text('Every day'), findsOneWidget);
        // Charts wait until they are asked for.
        expect(find.byKey(const ValueKey('money_chart')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('money_charts')));
        await settle(tester);
        expect(find.byKey(const ValueKey('money_chart')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('money_charts')));
        await settle(tester);
        expect(find.byKey(const ValueKey('money_found')), findsOneWidget);
        expect(find.text('1 payment to check'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('money_category_Food & Dining')),
          findsOneWidget,
        );

        await tester.tap(find.text('Week'));
        await settle(tester);
        expect(find.text('Spent this week'), findsOneWidget);
        await done(tester);
      },
    );

    testWidgets('sort: one tap moves a shop’s payments, Undo asks again', (
      tester,
    ) async {
      await add('Ramesh Stores', 200);
      await add('Ramesh Stores', 300);
      await add('Blue Door', 900);
      await pump(tester, const MoneyScreen());
      expect(find.text('3 payments need a category'), findsOneWidget);
      expect(find.text('₹1,400. Takes a few taps'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('money_group_extras')),
        findsNothing,
        reason: 'counted once, in the line that asks',
      );
      await tester.tap(find.byKey(const ValueKey('money_sort')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('money_sort_skip')));
      await settle(tester);
      expect(find.text('Ramesh Stores'), findsOneWidget);
      expect(find.text('₹500'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('money_sort_Groceries')));
      await settle(tester);
      Future<List<String>> cats() async => [
        for (final x in (await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ))!)
          x.category,
      ];
      expect(await cats(), ['Groceries', 'Groceries', 'Other']);
      expect(find.byKey(const ValueKey('money_sort_done')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('money_sort_undo')));
      await settle(tester);
      expect(await cats(), ['Other', 'Other', 'Other']);
      expect(find.text('Ramesh Stores'), findsOneWidget);
      await done(tester);
    });

    testWidgets('home: empty means a clear start, not zeros', (tester) async {
      await pump(tester, const MoneyScreen());
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('money_spent'))).data,
        '–',
      );
      expect(find.byKey(const ValueKey('money_empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('money_more_budgets')), findsOneWidget);
      await done(tester);
    });

    testWidgets('review: swipe right adds it, Undo puts it back', (
      tester,
    ) async {
      await found();
      await pump(tester, const MoneyReviewScreen());
      expect(find.byKey(const ValueKey('money_review_card')), findsOneWidget);
      expect(find.text('Swipe right: Add · left: later'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('money_review_card')),
        const Offset(300, 0),
      );
      await settle(tester);
      expect(
        await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ),
        hasLength(1),
      );
      expect(find.byKey(const ValueKey('money_review_done')), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(
        await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ),
        isEmpty,
      );
      expect(find.byKey(const ValueKey('money_review_card')), findsOneWidget);
      await done(tester);
    });

    testWidgets(
      'review: a small or vertical drag decides nothing; left is Later; the list works too',
      (tester) async {
        await found();
        await pump(tester, const MoneyReviewScreen());
        await tester.drag(
          find.byKey(const ValueKey('money_review_card')),
          const Offset(40, 0),
        );
        await settle(tester);
        await tester.drag(
          find.byKey(const ValueKey('money_review_card')),
          const Offset(0, 300),
        );
        await settle(tester);
        await tester.drag(
          find.byKey(const ValueKey('money_review_card')),
          const Offset(-300, 0),
        );
        await settle(tester);
        expect(
          await tester.runAsync(
            () => db.select(db.financeTransactionTable).get(),
          ),
          isEmpty,
        );
        expect(
          find.byKey(const ValueKey('money_review_card')),
          findsOneWidget,
          reason: 'skipped, still waiting',
        );

        await tester.tap(find.text('List'));
        await settle(tester);
        // Swipe left to ignore.
        final row = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'money_review_swipe_',
              ),
        );
        await tester.drag(row, const Offset(-320, 0));
        await settle(tester);
        expect(find.byKey(const ValueKey('money_review_done')), findsOneWidget);
        await done(tester);
      },
    );

    testWidgets(
      'transactions: filter, search, change category (remembered), delete with Undo',
      (tester) async {
        await add('Swiggy', 250, category: FinCategory.food);
        await add('Salary', 40000, type: 'income');
        await add('Uber', 180);
        await db.customStatement(
          "UPDATE finance_transactions SET merchant_key = 'swiggy' WHERE title = 'Swiggy'",
        );
        await pump(tester, const MoneyTransactionsScreen());
        expect(find.text('Uber'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('money_filter_income')));
        await settle(tester);
        expect(find.text('Uber'), findsNothing);
        expect(find.text('Salary'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('money_filter_all')));
        await tester.enterText(find.byType(EditableText), 'swig');
        await settle(tester);
        expect(find.text('Uber'), findsNothing);

        await tester.tap(find.text('Swiggy'));
        await settle(tester);
        expect(find.byKey(const ValueKey('money_payment')), findsOneWidget);
        await tester.tap(find.text('Change category'));
        await settle(tester);
        await tester.scrollUntilVisible(
          find.text(FinCategory.groceries),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text(FinCategory.groceries));
        await settle(tester);
        final merchant = await tester.runAsync(
          () => db.select(db.finMerchantTable).get(),
        );
        expect(merchant!.single.category, FinCategory.groceries);

        final swiggy = (await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ))!.firstWhere((t) => t.title == 'Swiggy');
        await tester.tap(find.text('Swiggy'));
        await settle(tester);
        await tester.tap(find.text('Delete'));
        await settle(tester);
        expect(
          await tester.runAsync(
            () => db.select(db.financeTransactionTable).get(),
          ),
          hasLength(2),
        );
        await tester.tap(find.text('Undo'));
        await settle(tester);
        final back = (await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ))!;
        expect(back.map((t) => t.id), contains(swiggy.id));
        await done(tester);
      },
    );

    testWidgets('subscriptions: found and remindable', (tester) async {
      final now = DateTime.now();
      for (var i = 3; i >= 1; i--) {
        await add(
          'Netflix',
          649,
          category: 'Bills & Subscriptions',
          at: DateTime(now.year, now.month - i, 5),
        );
      }
      await pump(tester, const MoneySubscriptionsScreen());
      expect(find.byKey(const ValueKey('money_sub_Netflix')), findsOneWidget);
      await tester.tap(find.text('Netflix'));
      await settle(tester);
      await tester.tap(find.text('Remind me a day before'));
      await settle(tester);
      final reminders = await tester.runAsync(
        () => db.reminderDao.watchAllReminders().first,
      );
      expect(reminders!.single.title, contains('Netflix'));
      await done(tester);
    });

    testWidgets('leaving soon: the bank’s notice on top, Paid and Undo', (
      tester,
    ) async {
      final now = DateTime.now();
      final due = now.add(const Duration(days: 2));
      final d = DateFormat('dd-MMM-yy').format(due);
      await FinEngine(db).ingest(
        FinRawInput(
          source: FinSource.sms,
          sourceRecordId: 'pre1',
          sender: 'VM-HDFCBK',
          body:
              'Rs 799.00 will be debited from your HDFC Bank Card ending 9469 '
              'towards NETFLIX on $d.',
          receivedAt: now,
        ),
      );
      for (var i = 3; i >= 1; i--) {
        await add(
          'Spotify',
          119,
          category: FinCategory.subscriptions,
          at: now.subtract(Duration(days: 30 * i - 5)),
        );
      }
      await pump(tester, const MoneyScreen());
      final top = tester.getTopLeft(
        find.byKey(const ValueKey('money_leaving')),
      );
      final period = tester.getTopLeft(
        find.byKey(const ValueKey('money_period')),
      );
      expect(top.dy, lessThan(period.dy));
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('money_leaving_total')))
            .data,
        '₹918 in the next 30 days',
      );
      expect(find.textContaining('your bank said so'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('money_leaving_netflix')));
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('money_leaving_paid_netflix')),
      );
      await settle(tester);
      expect(find.byKey(const ValueKey('money_leaving_netflix')), findsNothing);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(
        find.byKey(const ValueKey('money_leaving_netflix')),
        findsOneWidget,
      );
      // Stop: says where to cancel, then stops counting it.
      await tester.tap(find.byKey(const ValueKey('money_leaving_spotify')));
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('money_leaving_stop_spotify')),
      );
      await settle(tester);
      expect(find.textContaining('Autopay or Mandates'), findsOneWidget);
      await tester.tap(find.text('I stopped it'));
      await settle(tester);
      expect(find.byKey(const ValueKey('money_leaving_spotify')), findsNothing);
      await done(tester);
    });

    testWidgets('accounts: learned from messages', (tester) async {
      await FinEngine(db).ingest(
        FinRawInput(
          source: FinSource.sms,
          sourceRecordId: 's1',
          sender: 'VM-HDFCBK',
          body:
              'Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 03/12/26 Ref 433712345678',
          receivedAt: DateTime.now(),
        ),
      );
      await pump(tester, const MoneyAccountsScreen());
      expect(find.text('HDFC Bank ••1234'), findsOneWidget);
      await done(tester);
    });

    for (final (name, screen) in [
      ('home', const MoneyScreen()),
      ('review', const MoneyReviewScreen()),
      ('transactions', const MoneyTransactionsScreen()),
      ('sort', const MoneySortScreen()),
    ]) {
      testWidgets('$name fits 320 px at text scale 2 in dark', (tester) async {
        for (var i = 0; i < 30; i++) {
          await add(
            'A rather long payee name number $i',
            1000.0 + i,
            category: FinCategory.all[i % 15],
          );
        }
        await found();
        await pump(
          tester,
          screen,
          dark: true,
          scale: 2,
          size: const Size(320, 1400),
        );
        expect(tester.takeException(), isNull);
        await done(tester);
      });
    }
  });
}
