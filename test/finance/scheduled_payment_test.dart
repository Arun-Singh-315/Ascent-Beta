import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/scheduled_payment.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/money_more_screens.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ScheduledPayment pure logic', () {
    test('clamps month-end dates safely when advancing monthly/yearly', () {
      expect(
        advanceScheduledDate(DateTime(2026, 1, 31), ScheduledRepeat.monthly),
        DateTime(2026, 2, 28),
      );
      expect(
        advanceScheduledDate(DateTime(2026, 12, 10), ScheduledRepeat.monthly),
        DateTime(2027, 1, 10),
      );
      expect(
        advanceScheduledDate(DateTime(2026, 11, 15), ScheduledRepeat.quarterly),
        DateTime(2027, 2, 15),
      );
      expect(
        advanceScheduledDate(DateTime(2028, 2, 29), ScheduledRepeat.yearly),
        DateTime(2029, 2, 28),
      );
    });

    test('round-trips JSON and computes monthly commitment split', () {
      final now = DateTime(2026, 12, 31);
      final sip = ScheduledPayment(
        id: 'sip1',
        title: 'Index Fund SIP',
        kind: ScheduledPaymentKind.sip,
        amountMinor: 500000,
        dueDate: DateTime(2027, 1, 10),
        repeat: ScheduledRepeat.monthly,
        createdAt: now,
        updatedAt: now,
      );
      final card = ScheduledPayment(
        id: 'card1',
        title: 'Rewards Card Bill',
        kind: ScheduledPaymentKind.creditCard,
        amountMinor: 1200000,
        dueDate: DateTime(2027, 1, 5),
        repeat: ScheduledRepeat.monthly,
        createdAt: now,
        updatedAt: now,
      );
      final person = ScheduledPayment(
        id: 'p1',
        title: 'Rent share',
        kind: ScheduledPaymentKind.paySomeone,
        amountMinor: 300000,
        dueDate: DateTime(2027, 1, 2),
        repeat: ScheduledRepeat.once,
        createdAt: now,
        updatedAt: now,
      );

      final decoded = ScheduledPayment.fromJson(sip.toJson());
      expect(decoded, isNotNull);
      expect(decoded!.title, 'Index Fund SIP');
      expect(decoded.kind, ScheduledPaymentKind.sip);
      expect(decoded.amountMinor, 500000);

      final totals = scheduledMonthlyTotals([sip, card, person]);
      expect(totals.sipMinor, 500000);
      expect(totals.billsMinor, 1200000);
      expect(totals.peopleMinor, 300000);
      expect(totals.totalMinor, 2000000);
    });

    test('formats due countdown cleanly', () {
      final now = DateTime(2026, 12, 31);
      ScheduledPayment make(DateTime d, {bool settled = false}) =>
          ScheduledPayment(
            id: 'x',
            title: 'Test',
            kind: ScheduledPaymentKind.bill,
            amountMinor: 10000,
            dueDate: d,
            settled: settled,
            createdAt: now,
            updatedAt: now,
          );
      expect(formatDueShort(make(DateTime(2026, 12, 29)), now), 'Overdue 2d');
      expect(formatDueShort(make(DateTime(2026, 12, 31)), now), 'Due today');
      expect(formatDueShort(make(DateTime(2027, 1, 1)), now), 'Tomorrow');
      expect(formatDueShort(make(DateTime(2027, 1, 4)), now), 'In 4d');
      expect(
        formatDueShort(make(DateTime(2026, 12, 31), settled: true), now),
        'Paid',
      );
    });
  });

  group('Bills & SIPs hub UI', () {
    testWidgets('renders cleanly at 320px @ 2.0x with scheduled SIPs & dues', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: const MoneySubscriptionsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('money_sched_add')), findsOneWidget);
      expect(find.text('SCHEDULED COMMITMENTS'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('LENT & BORROWED'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('LENT & BORROWED'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('DETECTED FROM HISTORY'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('DETECTED FROM HISTORY'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
