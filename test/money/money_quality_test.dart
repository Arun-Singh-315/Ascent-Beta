import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/add_transaction_sheet.dart';
import 'package:ascent/features/money/budgets_goals_screen.dart';
import 'package:ascent/features/money/money_data.dart';
import 'package:ascent/features/money/money_review.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('names and categories', () {
    test('readable names', () {
      expect(merchantName('THE CHAI ROOM'), 'The Chai Room');
      expect(merchantName('SALARY ACME TECH PVT LTD'), 'Salary Acme Tech');
      expect(merchantName('paytmqr2810050501ab@paytm'), 'QR payment');
      expect(merchantName('rahul.s@okaxis'), 'Rahul S');
      expect(merchantName('AMAZON PAY INDIA'), 'Amazon');
    });

    test('people, shops behind QR codes, and rent', () {
      expect(looksLikePerson('rahul.s@okaxis'), isTrue);
      expect(looksLikePerson('paytmqr2810050501ab@paytm'), isFalse);
      expect(looksLikePerson('swiggy@icici'), isFalse);
      expect(merchantCategory('landlord@okhdfcbank'), FinCategory.rent);
      expect(merchantCategory('SWIGGY'), FinCategory.food);
    });

    test('guessing from what was typed', () {
      expect(guessCategory('Uber to office'), FinCategory.transport);
      expect(guessCategory('chai with team'), FinCategory.food);
      expect(guessCategory('electricity bill'), FinCategory.bills);
      expect(guessCategory('petrol'), FinCategory.fuel);
      expect(guessCategory('something else'), FinCategory.other);
    });

    test('older names map onto the current ones, any case', () {
      expect(FinCategory.fromLegacy('Food & Groceries'), FinCategory.food);
      expect(FinCategory.fromLegacy('transport'), FinCategory.transport);
      expect(FinCategory.fromLegacy('Savings'), FinCategory.investments);
      expect(FinCategory.fromLegacy('food & dining'), FinCategory.food);
      expect(FinCategory.fromLegacy(''), FinCategory.other);
    });
  });

  group('the engine files payments well', () {
    late AppDatabase db;
    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<FinanceTransaction> one(String body) async {
      final r = await FinEngine(db).ingest(
        FinRawInput(
          source: FinSource.sms,
          sourceRecordId: body,
          sender: 'VM-HDFCBK',
          body: body,
          receivedAt: DateTime(2026, 12, 3, 10),
        ),
      );
      return (await db.select(db.financeTransactionTable).get()).firstWhere(
        (t) => t.id == r.transactionId,
      );
    }

    test('a friend is People, rent is Rent, a QR shop is a QR payment', () async {
      final friend = await one(
        'Sent Rs.500.00 From HDFC Bank A/C *1234 To rahul.s@okaxis On 03/12/26 Ref 433700000001',
      );
      expect(friend.category, FinCategory.people);
      expect(friend.title, 'Rahul S');
      expect(
        friend.kind,
        'purchase',
        reason: 'money to someone else is spending',
      );
      final rent = await one(
        'Rs.20,000.00 debited from A/c XX1234 to VPA landlord@okhdfcbank. Ref 433700000002',
      );
      expect(rent.category, FinCategory.rent);
      final qr = await one(
        'Sent Rs.120.00 From HDFC Bank A/C *1234 To paytmqr2810050501ab@paytm On 03/12/26 Ref 433700000003',
      );
      expect(qr.title, 'QR payment');
      expect(qr.category, FinCategory.other);
    });

    test('every write uses the current category names', () async {
      await db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: 'Groceries',
          amount: 100,
          date: DateTime(2026, 12, 3),
          category: const Value('Food & Groceries'),
        ),
      );
      expect(
        (await db.select(db.financeTransactionTable).getSingle()).category,
        FinCategory.food,
      );
    });
  });

  test('History puts read payments on the day they happened', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final paid = DateTime(2026, 7, 14, 9, 30);
    await db
        .into(db.financeTransactionTable)
        .insert(
          FinanceTransactionTableCompanion.insert(
            title: 'Swiggy',
            amount: 399,
            type: const Value('expense'),
            date: paid,
            origin: const Value('sms'),
          ),
        );
    await db
        .into(db.financeTransactionTable)
        .insert(
          FinanceTransactionTableCompanion.insert(
            title: 'Lunch',
            amount: 250,
            type: const Value('expense'),
            date: paid,
          ),
        );
    final events = {
      for (final e in await db.select(db.historyEventTable).get())
        e.title: e.occurredAt,
    };
    expect(
      events['Swiggy'],
      paid.copyWith(second: 0, millisecond: 0, microsecond: 0),
    );
    // Typed by hand: logged when it was typed.
    expect(DateTime.now().difference(events['Lunch']!).inMinutes, lessThan(2));
  });

  test('the trend: a percentage only when it means something', () {
    final now = DateTime(2026, 12, 15);
    final r = MoneyRange.of(MoneyPeriod.month, now);
    FinanceTransaction tx(int id, double a, DateTime d) => FinanceTransaction(
      id: id,
      title: 'x',
      amount: a,
      type: 'expense',
      category: 'Other',
      date: d,
      account: 'UPI',
      isRecurring: false,
      createdAt: d,
      amountMinor: (a * 100).round(),
      currency: 'INR',
      origin: 'manual',
      userEdited: false,
    );
    final tiny = MoneyOverview.build(MoneyPeriod.month, r, [
      tx(1, 649, DateTime(2026, 11, 6)),
      tx(2, 28000, DateTime(2026, 12, 3)),
    ]);
    expect(tiny.trend, isNull);
    expect(tiny.changeMinor, (28000 - 649) * 100);
    final normal = MoneyOverview.build(MoneyPeriod.month, r, [
      tx(1, 20000, DateTime(2026, 11, 6)),
      tx(2, 25000, DateTime(2026, 12, 3)),
    ]);
    expect(normal.trend, closeTo(.25, .001));
    // Only Nov 1–15 is compared with Dec 1–15.
    final late = MoneyOverview.build(MoneyPeriod.month, r, [
      tx(1, 20000, DateTime(2026, 11, 6)),
      tx(3, 9000, DateTime(2026, 11, 25)),
      tx(2, 25000, DateTime(2026, 12, 3)),
    ]);
    expect(late.prev.spentMinor, 20000 * 100);
    // Mar 31 against February stops at Feb's end, never inside March.
    final mar = MoneyRange.of(MoneyPeriod.month, DateTime(2027, 3, 31));
    expect(mar.prevTo, DateTime(2027, 3));
    final wk = MoneyRange.of(MoneyPeriod.week, DateTime(2026, 12, 2));
    expect(wk.prevTo, DateTime(2026, 11, 26));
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
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(
      WidgetTester tester,
      Widget home, {
      double scale = 1,
      bool dark = false,
      Size size = const Size(390, 1200),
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

    testWidgets('Add: the category follows what you type until you pick one', (
      tester,
    ) async {
      await pump(tester, const Scaffold(body: AddTransactionSheet()));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('money_add_amount')),
          matching: find.byType(EditableText),
        ),
        '180',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('money_add_title')),
          matching: find.byType(EditableText),
        ),
        'Uber to office',
      );
      await tester.pump();
      expect(
        (find
                    .byKey(
                      const ValueKey('money_add_cat_${FinCategory.transport}'),
                    )
                    .evaluate()
                    .single
                    .widget
                as dynamic)
            .isSelected,
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('money_add_cat_${FinCategory.travel}')),
        findsNothing,
        reason: 'behind More',
      );
      await tester.tap(find.byKey(const ValueKey('money_add_cat_more')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('money_add_cat_${FinCategory.travel}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('money_add_cat_${FinCategory.transfers}')),
        findsNothing,
        reason: 'not something you spend',
      );
      await tester.tap(
        find.byKey(const ValueKey('money_add_cat_${FinCategory.health}')),
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('money_add_title')),
          matching: find.byType(EditableText),
        ),
        'Uber to clinic',
      );
      await tester.pump();
      expect(
        (find
                    .byKey(
                      const ValueKey('money_add_cat_${FinCategory.health}'),
                    )
                    .evaluate()
                    .single
                    .widget
                as dynamic)
            .isSelected,
        isTrue,
        reason: 'a pick sticks',
      );
      await done(tester);
    });

    testWidgets('Edit: Delete is right there; adding has none', (tester) async {
      await pump(tester, const Scaffold(body: AddTransactionSheet()));
      expect(find.byKey(const ValueKey('money_edit_delete')), findsNothing);
      await done(tester);
      final tx = (await tester.runAsync(() async {
        await db.financeDao.insertTransaction(
          FinanceTransactionTableCompanion.insert(
            title: 'Swiggy',
            amount: 250,
            date: DateTime.now(),
          ),
        );
        return db.select(db.financeTransactionTable).getSingle();
      }))!;
      await pump(
        tester,
        Scaffold(body: AddTransactionSheet(transactionToEdit: tx)),
      );
      await tester.tap(find.byKey(const ValueKey('money_edit_delete')));
      await settle(tester);
      final left = await tester.runAsync(
        () => db.financeDao.watchAllTransactions().first,
      );
      expect(left, isEmpty);
      await done(tester);
    });

    testWidgets('Add: Received is income, without spending categories', (
      tester,
    ) async {
      await pump(tester, const Scaffold(body: AddTransactionSheet()));
      await tester.tap(find.text('Received'));
      await tester.pump();
      expect(find.byKey(const ValueKey('money_add_categories')), findsNothing);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('money_add_amount')),
          matching: find.byType(EditableText),
        ),
        '5000',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('money_add_title')),
          matching: find.byType(EditableText),
        ),
        'Freelance',
      );
      await tester.tap(find.byKey(const ValueKey('money_add_save')));
      await settle(tester);
      final t = (await tester.runAsync(
        () => db.select(db.financeTransactionTable).getSingle(),
      ))!;
      expect(t.type, 'income');
      expect(t.category, FinCategory.income);
      expect(t.amountMinor, 500000);
      await done(tester);
    });

    testWidgets(
      'Budgets: none set offers to set one; a goal grows with Add money',
      (tester) async {
        await tester.runAsync(
          () => db.financeDao.insertSavingsGoal(
            SavingsGoalTableCompanion.insert(
              title: 'Goa trip',
              targetAmount: 40000,
            ),
          ),
        );
        await pump(tester, const BudgetsGoalsScreen());
        expect(find.byKey(const ValueKey('money_budget_set')), findsOneWidget);
        await tester.tap(find.text('Goa trip'));
        await settle(tester);
        await tester.tap(find.text('Add money'));
        await settle(tester);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('money_goal_amount')),
            matching: find.byType(EditableText),
          ),
          '5000',
        );
        await tester.tap(find.byKey(const ValueKey('money_form_save')));
        await settle(tester);
        expect(find.text('₹5,000 of ₹40,000'), findsOneWidget);
        expect(
          find.text('₹35,000'),
          findsOneWidget,
          reason: 'what is left, bold',
        );
        await done(tester);
      },
    );

    testWidgets(
      'the To check list fits many payments on one screen, and shows the message',
      (tester) async {
        await tester.runAsync(() async {
          for (var i = 0; i < 12; i++) {
            await FinEngine(db).ingest(
              FinRawInput(
                source: FinSource.notification,
                sourceRecordId: 'n$i',
                sender: 'x',
                body: '₹${100 + i} paid to Shop $i',
                receivedAt: DateTime.now().subtract(Duration(hours: i)),
              ),
            );
          }
        });
        await pump(
          tester,
          const MoneyReviewScreen(),
          size: const Size(390, 844),
        );
        await tester.tap(find.text('List'));
        await settle(tester);
        final rows = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              RegExp(
                r'^money_review_\d+$',
              ).hasMatch((w.key! as ValueKey<String>).value),
        );
        final screen = tester.view.physicalSize.height;
        final visible = rows.evaluate().where((e) {
          final box = e.renderObject! as RenderBox;
          final y = box.localToGlobal(Offset.zero).dy;
          return y >= 0 && y + box.size.height <= screen;
        }).length;
        expect(
          visible,
          greaterThanOrEqualTo(9),
          reason: 'compact rows, not a tall card each',
        );
        await tester.tap(rows.first);
        await settle(tester);
        await tester.tap(find.text('See the message'));
        await settle(tester);
        expect(find.textContaining('paid to Shop'), findsWidgets);
        await done(tester);
      },
    );

    testWidgets(
      'Budgets: left and over, by category, in dark at 320 px and 2x',
      (tester) async {
        await tester.runAsync(() async {
          await db.financeDao.setOverallBudget(1000);
          await db
              .into(db.financeBudgetTable)
              .insert(
                FinanceBudgetTableCompanion.insert(
                  monthlyLimit: 300,
                  category: const Value(FinCategory.food),
                ),
              );
          await db.financeDao.insertTransaction(
            FinanceTransactionTableCompanion.insert(
              title: 'Swiggy',
              amount: 1200,
              date: DateTime.now(),
              category: const Value(FinCategory.food),
            ),
          );
        });
        await pump(
          tester,
          const BudgetsGoalsScreen(),
          scale: 2,
          dark: true,
          size: const Size(320, 2000),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('over your'), findsOneWidget);
        expect(find.text('By category'), findsOneWidget);
        expect(find.byKey(const ValueKey('money_goals_empty')), findsOneWidget);
        await done(tester);
      },
    );
  });
}
