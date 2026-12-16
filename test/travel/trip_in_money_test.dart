import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_ready.dart';
import 'package:ascent/features/money/money_data.dart';
import 'package:ascent/features/money/money_screen.dart';
import 'package:ascent/features/today/widgets/trip_packing.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_fixtures.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late TravelService travel;
  late String trip, me, ravi;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    travel = TravelService(db);
    trip = await travel.createTrip(
      name: 'Goa',
      start: today,
      end: DateTime(today.year, today.month, today.day + 2),
      people: ['Ravi'],
    );
    final v = (await travel.trip(trip))!;
    me = v.me!.id;
    ravi = v.people.firstWhere((p) => !p.isMe).id;
  });
  tearDown(() => db.close());

  Future<List<FinanceTransaction>> money() =>
      db.select(db.financeTransactionTable).get();
  Future<String> bill(double amount, {String? by, String? id, int? from}) =>
      travel.addBill(
        id: id,
        tripId: trip,
        title: 'Dinner',
        amount: amount,
        paidBy: by ?? me,
        moneyId: from,
      );

  test('what I paid is spending in Money, what a friend paid is not', () async {
    await bill(900);
    await bill(400, by: ravi);
    final m = (await money()).single;
    expect(m.amount, 900);
    expect(m.amountMinor, 90000);
    expect(m.kind, 'purchase');
    expect(m.category, 'Food & Dining');
    expect(m.notes, 'Goa trip');
  });

  test(
    'changing, handing over and deleting the bill keep it in step',
    () async {
      final id = await bill(900);
      await bill(1000, id: id);
      expect((await money()).single.amount, 1000);
      await bill(1000, id: id, by: ravi);
      expect(await money(), isEmpty);
      await bill(1000, id: id);
      expect((await money()).single.amount, 1000);
      await travel.deleteBill(id);
      expect(await money(), isEmpty);
      await travel.deleteBill(id, undo: true);
      expect((await money()).single.amount, 1000);
    },
  );

  Future<int> bank(double amount) => db.financeDao.insertTransaction(
    FinanceTransactionTableCompanion.insert(
      title: 'Britto’s',
      amount: amount,
      date: now,
    ),
  );

  test('a payment Money already has is never counted twice', () async {
    final a = await bank(900);
    final picked = await bill(900, from: a);
    final b = await bank(400);
    final typed = await bill(400);
    expect(await money(), hasLength(2));
    final bills = await db.select(db.tripExpenseTable).get();
    expect(bills.singleWhere((x) => x.id == typed).moneyId, b);
    // Money's own rows stay when the bill goes.
    await travel.deleteBill(picked);
    await travel.deleteBill(typed);
    expect(await money(), hasLength(2));
  });

  test('two dinners of the same price are two payments', () async {
    await bill(250);
    await bill(250);
    expect(await money(), hasLength(2));
  });

  test('an edit made in Money is left alone', () async {
    final id = await bill(900);
    final m = (await money()).single;
    await db.financeDao.updateTransaction(
      FinanceTransactionTableCompanion(
        id: Value(m.id),
        category: const Value('Groceries'),
      ),
    );
    await bill(950, id: id);
    expect((await money()).single.category, 'Groceries');
    await travel.deleteBill(id);
    expect(await money(), hasLength(1));
  });

  test('paying a friend back is not spending', () async {
    await bill(400, by: ravi);
    await travel.markSettled(trip);
    expect(await money(), isEmpty);
  });

  test('a deleted trip takes its payments and brings them back', () async {
    await bill(900);
    final at = await travel.deleteTrip(trip);
    expect(await money(), isEmpty);
    await TripCheckService(db).restoreTrip(trip, at);
    expect((await money()).single.amount, 900);
  });

  test('Money lists the trips with bills in the period', () async {
    expect(
      tripsIn([
        (await travel.trip(trip))!,
      ], MoneyRange.of(MoneyPeriod.month, now)),
      isEmpty,
    );
    await bill(900);
    expect(
      tripsIn([
        (await travel.trip(trip))!,
      ], MoneyRange.of(MoneyPeriod.month, now)).single.id,
      trip,
    );
  });

  test('bags are for trips leaving within three days', () async {
    TripView? pick(List<TripView> t) => tripToPack(t, now);
    expect(pick([(await travel.trip(trip))!]), isNull, reason: 'already there');
    Future<TripView> at(int days) async => (await travel.trip(
      await travel.createTrip(
        name: 'In $days',
        start: DateTime(today.year, today.month, today.day + days),
      ),
    ))!;
    final far = await at(4), three = await at(3), one = await at(1);
    expect(pick([far]), isNull);
    expect(pick([far, three, one])!.id, one.id);
  });

  testWidgets('ticking a bag in Things ticks it in Travel', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final start = DateTime(today.year, today.month, today.day + 2);
    final id = (await t.runAsync(() async {
      final f = await FakeScout()
          .scout(amarkantak, from: jabalpur, start: start, days: 3)
          .last;
      return TripPlanService(
        db,
      ).save(to: amarkantak, from: jabalpur, start: start, days: 3, facts: f);
    }))!;
    final view = (await t.runAsync(() => travel.trip(id)))!;
    Future<void> flush() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await t.pump(const Duration(milliseconds: 80));
      }
    }

    t.view
      ..physicalSize = const Size(320, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(child: TripPacking(trip: view)),
          ),
        ),
      ),
    );
    await flush();
    expect(t.takeException(), isNull);
    expect(find.textContaining('Pack for'), findsOneWidget);
    Future<List<TripCheckRow>> bags() async => [
      for (final c in (await t.runAsync(
        () => TripCheckService(db).checks(id),
      ))!)
        if (c.phase == CheckPhase.bags.name) c,
    ];
    final first = (await bags()).first;
    await t.tap(find.byKey(ValueKey('things_pack_${first.id}')));
    await flush();
    expect((await bags()).first.doneAt, isNotNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
