import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/history/history_provider.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/history/history_screen.dart';
import 'package:ascent/features/hydration/water_history_screen.dart';
import 'package:ascent/features/money/money_more_screens.dart';
import 'package:ascent/features/money/money_payment_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  Finder key(String k) => find.byKey(ValueKey(k));
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester t,
    Widget screen, {
    double width = 320,
    double scale = 2,
    List<HistoryEvent>? events,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = Size(width, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          if (events != null)
            historyEventsProvider.overrideWith((ref) => Stream.value(events)),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: screen,
        ),
      ),
    );
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  final now = DateTime.now();
  final noon = DateTime(now.year, now.month, now.day, 12);
  DateTime ago(int days) => DateTime(now.year, now.month, now.day - days, 12);

  Future<void> addMoney(WidgetTester t, int n) => t.runAsync(
    () => db.batch(
      (b) => b.insertAll(db.financeTransactionTable, [
        for (var i = 0; i < n; i++)
          FinanceTransactionTableCompanion.insert(
            title: 'Swiggy',
            amount: 100,
            date: ago(i),
            category: const Value('Food'),
          ),
      ]),
    ),
  );

  Future<void> addWater(WidgetTester t, int n) => t.runAsync(
    () => db.batch(
      (b) => b.insertAll(db.waterLogTable, [
        for (var i = 0; i < n; i++)
          WaterLogTableCompanion.insert(
            amountMl: 250,
            timestamp: Value(ago(i)),
            date: ago(i),
          ),
      ]),
    ),
  );

  for (final n in [0, 1, 10, 500]) {
    testWidgets('$n payments, days of water and events stay readable', (
      t,
    ) async {
      await addMoney(t, n);
      await pump(t, const MoneyTransactionsScreen());
      expect(t.takeException(), isNull);
      expect(find.text('Nothing here'), n == 0 ? findsOneWidget : findsNothing);
      if (n > 0) expect(find.text('Today · 1'), findsOneWidget);
      await close(t);

      await addWater(t, n);
      await pump(t, const WaterHistoryScreen());
      expect(t.takeException(), isNull);
      await t.tap(key('water_span_all'));
      await settle(t);
      expect(find.text('$n'), findsWidgets);
      expect(t.takeException(), isNull);
      await close(t);

      await pump(
        t,
        const HistoryScreen(),
        events: [
          for (var i = 0; i < n; i++)
            HistoryEvent(
              id: '$i',
              module: 'tasks',
              entityId: '$i',
              action: 'completed',
              title: 'Event $i',
              detail: '',
              occurredAt: ago(i),
              isPrivate: false,
              imported: false,
            ),
        ],
      );
      expect(t.takeException(), isNull);
      await close(t);
    });
  }

  testWidgets('a payment has its own page, with Delete and Undo', (t) async {
    await addMoney(t, 3);
    await pump(t, const MoneyTransactionsScreen(), width: 390, scale: 1);
    await t.tap(find.text('Swiggy').first);
    await settle(t);
    expect(key('money_payment'), findsOneWidget);
    expect(find.text('Others with Swiggy · 2'), findsOneWidget);
    expect(find.text('Spent'), findsOneWidget);
    await t.tap(key('money_payment_delete'));
    await settle(t);
    expect(key('money_payment'), findsNothing);
    Future<int> count() async => (await t.runAsync(
      () => db.select(db.financeTransactionTable).get(),
    ))!.length;
    expect(await count(), 2);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(await count(), 3);
    await close(t);
  });

  testWidgets('a payment page fits 320 px at 2.0x text', (t) async {
    await addMoney(t, 8);
    await pump(t, const MoneyPaymentScreen(id: 1));
    expect(key('money_payment'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a day of water opens, and a drink deletes with Undo', (t) async {
    await addWater(t, 2);
    await t.runAsync(
      () => db.waterDao.addWaterForDate(
        500,
        noon.add(const Duration(minutes: 5)),
      ),
    );
    await pump(t, const WaterHistoryScreen(), width: 390, scale: 1);
    // 750 today and 250 yesterday.
    expect(find.text('500 ml'), findsOneWidget);
    expect(find.text('750 ml'), findsNWidgets(2));
    await t.tap(find.text('2 drinks'));
    await settle(t);
    expect(key('water_day'), findsOneWidget);
    final drinks = (await t.runAsync(
      () => db.waterDao.watchAllWaterLogs().first,
    ))!;
    await t.tap(
      key('water_delete_${drinks.firstWhere((l) => l.amountMl == 500).id}'),
    );
    await settle(t);
    expect(find.text('500 ml'), findsNothing);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(find.text('500 ml'), findsOneWidget);
    await close(t);
  });
}
