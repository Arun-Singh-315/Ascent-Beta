import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_cipher.dart';
import 'package:ascent/core/finance/fin_dispute.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_parser.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/add_transaction_sheet.dart';
import 'package:ascent/features/money/money_screen.dart';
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

  group('SMS fraud advisory guardrail', () {
    const parser = FinParser();
    final now = DateTime(2026, 12, 24, 10, 0);

    test('ignores pure cyber-fraud awareness alert with no movement', () {
      expect(
        parser.parse(
          body:
              'Report Cyber Fraud - Canara Bank: Stay safe from scams over Rs.5,000. Call helpline 1930.',
          sender: 'VK-CANBNK',
          receivedAt: now,
        ),
        isNull,
      );
    });

    test('still reads a real debit SMS that appends a fraud footer', () {
      final parsed = parser.parse(
        body:
            'Rs.500 debited from A/c XX1234 on 24-12-26 to ZOMATO. If not done by you, report cyber fraud on 1930.',
        sender: 'VM-HDFCBK',
        receivedAt: now,
      );
      expect(parsed, isNotNull);
      expect(parsed!.amountMinor, 50000);
    });
  });

  group('Money v2 verification, dispute & zero-chip-wall UI', () {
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
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    Future<void> pump(
      WidgetTester tester,
      Widget home, {
      bool dark = false,
      double scale = 1.0,
      Size size = const Size(390, 844),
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
      await tester.pump(const Duration(milliseconds: 200));
    }

    test(
      'verification actions store tags cleanly & exclude wrong/disputed',
      () async {
        final id = await db.financeDao.insertTransaction(
          FinanceTransactionTableCompanion.insert(
            title: 'Report Cyber Fraud - Canara Bank',
            amount: 5000,
            date: DateTime.now(),
            type: const Value('expense'),
            category: const Value('Other'),
            notes: const Value('Check SMS'),
          ),
        );
        final tx = (await db.select(db.financeTransactionTable).get()).single;
        expect(looksSuspiciousPayment(tx), isTrue);

        final actions = TxVerificationActions(db);
        await actions.markDisputed(tx, complaintNumber: '219045');
        final disputed =
            (await db.select(db.financeTransactionTable).get()).single;
        expect(txVerifyStateOf(disputed), TxVerifyState.disputed);
        expect(complaintNumberOf(disputed.notes), '219045');
        expect(visibleTxNote(disputed.notes), 'Check SMS');
        expect(FinEngine.lineOf(disputed).kind.isSpending, isFalse);

        await actions.restoreExact(tx);
        final restored =
            (await db.select(db.financeTransactionTable).get()).single;
        expect(restored.id, id);
        expect(txVerifyStateOf(restored), TxVerifyState.normal);
        expect(restored.notes, 'Check SMS');
      },
    );

    testWidgets(
      'Money Home -> amber alert -> Did you make this payment? -> Act today',
      (tester) async {
        await db.financeDao.insertTransaction(
          FinanceTransactionTableCompanion.insert(
            title: 'Swiggy',
            amount: 450,
            date: DateTime.now(),
            category: const Value('Food & Groceries'),
          ),
        );
        await db.financeDao.insertTransaction(
          FinanceTransactionTableCompanion.insert(
            title: 'Report Cyber Fraud - Canara Bank',
            amount: 5000,
            date: DateTime.now(),
            category: const Value('Other'),
          ),
        );

        await pump(tester, const MoneyScreen());
        expect(find.byKey(const ValueKey('money_summary')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('money_alert_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('money_where_it_went')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('money_tile_limit')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('money_tile_insights')),
          findsOneWidget,
        );

        // Open verification screen from the amber alert card.
        await tester.tap(find.byKey(const ValueKey('money_alert_banner')));
        await settle(tester);
        expect(
          find.byKey(const ValueKey('money_verify_screen')),
          findsOneWidget,
        );
        expect(find.text('Did you make this payment?'), findsOneWidget);

        // Mark disputed -> moves straight into Act today with complaint input.
        await tester.tap(find.byKey(const ValueKey('verify_not_me')));
        await settle(tester);
        expect(find.byKey(const ValueKey('money_act_today')), findsOneWidget);
        expect(find.text('Call 1930'), findsOneWidget);
        expect(find.text('File at cybercrime.gov.in'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('act_today_complaint_input')),
          '99887766',
        );
        await tester.tap(
          find.byKey(const ValueKey('act_today_save_complaint')),
        );
        await settle(tester);
        final saved = (await tester.runAsync(
          () => db.select(db.financeTransactionTable).get(),
        ))!;
        final fraudRow = saved.firstWhere((r) => r.amount == 5000);
        expect(txVerifyStateOf(fraudRow), TxVerifyState.disputed);
        expect(complaintNumberOf(fraudRow.notes), '99887766');
        await done(tester);
      },
    );

    testWidgets(
      'Add Payment removes chip wall and supports custom category creation',
      (tester) async {
        await pump(
          tester,
          const Scaffold(body: Center(child: AddTransactionSheet())),
        );
        expect(
          find.byKey(const ValueKey('money_add_categories')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('money_add_category_picker')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('money_add_category_picker')),
        );
        await settle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('money_cat_create_input')),
          'Pet care',
        );
        await tester.tap(find.byKey(const ValueKey('money_cat_create_btn')));
        await settle(tester);
        expect(find.text('Pet care'), findsOneWidget);
        await done(tester);
      },
    );

    for (final dark in [false, true]) {
      testWidgets('fits 320px at 2.0x text dark=$dark', (tester) async {
        await db.financeDao.insertTransaction(
          FinanceTransactionTableCompanion.insert(
            title: 'Groceries',
            amount: 1200,
            date: DateTime.now(),
            category: const Value('Food & Groceries'),
          ),
        );
        await pump(
          tester,
          const MoneyScreen(),
          dark: dark,
          scale: 2.0,
          size: const Size(320, 900),
        );
        expect(tester.takeException(), isNull);
        await done(tester);
      });
    }
  });
}
