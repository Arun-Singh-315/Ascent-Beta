import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/travel_pics.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_split.dart';
import 'package:ascent/core/travel/travel_story.dart';
import 'package:ascent/core/travel/trip_money.dart';
import 'package:ascent/core/travel/trip_share.dart';
import 'package:ascent/features/travel/bill_sheet.dart';
import 'package:ascent/features/travel/money/money_tab.dart';
import 'package:ascent/features/travel/money/settle_screens.dart';
import 'package:ascent/features/travel/story/story_screens.dart';
import 'package:ascent/features/travel/trip_screen.dart';
import 'package:ascent/shared/share/share_out.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Apps extends OpenApps {
  final seen = <Uri>[];
  bool works = true;
  @override
  Future<bool> view(Uri uri, {String? package}) async {
    seen.add(uri);
    return works;
  }
}

class _Share implements ShareOut {
  final sent = <String>[];
  @override
  Future<bool> whatsapp(String text) async {
    sent.add(text);
    return true;
  }

  @override
  Future<void> sheet(String text, {String? subject}) async => sent.add(text);
}

class _Files extends TripFiles {
  final made = <(String, List<PdfBlock>)>[];
  final sent = <String>[];
  @override
  Future<String?> pdf(String name, List<PdfBlock> blocks) async {
    made.add((name, blocks));
    return '/tmp/$name.pdf';
  }

  @override
  Future<void> send(String path, {String? text}) async => sent.add(path);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late TravelService s;
  late String trip;
  late String me, ravi, neha, karan;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    s = TravelService(db);
    final today = DateTime.now();
    trip = await s.createTrip(
      name: 'Amarkantak',
      start: DateTime(today.year, today.month, today.day - 3),
      end: DateTime(today.year, today.month, today.day + 1),
      party: const [
        PersonDraft('Ravi', diet: Diet.nonveg, drinks: true),
        PersonDraft('Neha', diet: Diet.veg),
        PersonDraft('Karan', diet: Diet.nonveg, drinks: true),
      ],
    );
    final p = (await s.trip(trip))!.people;
    me = p.firstWhere((x) => x.isMe).id;
    String of(String n) => p.firstWhere((x) => x.name == n).id;
    (ravi, neha, karan) = (of('Ravi'), of('Neha'), of('Karan'));
    await s.editPerson(me, diet: const Value(Diet.veg));
  });
  tearDown(() => db.close());

  Future<TripView> view() async => (await s.trip(trip))!;

  group('one dinner, split by what was eaten', () {
    Map<String, double> dinner({
      double? veg = 800,
      double? wine = 400,
      List<SplitPerson>? people,
    }) => computeSplit(
      amount: 1800,
      mode: SplitMode.diet,
      vegPart: veg,
      drinksPart: wine,
      people:
          people ??
          const [
            SplitPerson('me', diet: Diet.veg),
            SplitPerson('ravi', diet: Diet.nonveg, drinks: true),
            SplitPerson('neha', diet: Diet.veg),
            SplitPerson('karan', diet: Diet.nonveg, drinks: true),
          ],
    );

    test('veg by all, meat by who ate it, drinks by who drank', () {
      expect(dinner(), {'me': 200, 'ravi': 700, 'neha': 200, 'karan': 700});
    });

    test('only drinks known: everyone shares the food', () {
      expect(dinner(veg: null)['me'], 350);
      expect(dinner(veg: null)['ravi'], 550);
    });

    test('nobody drank, so everyone shares it, and it still adds up', () {
      final d = dinner(
        people: const [
          SplitPerson('a', diet: Diet.veg),
          SplitPerson('b', diet: Diet.veg),
          SplitPerson('c', diet: Diet.veg),
        ],
      );
      expect(d.values.fold<double>(0, (a, b) => a + b), closeTo(1800, .001));
    });

    test('parts bigger than the bill are refused', () {
      expect(() => dinner(veg: 1500, wine: 400), throwsArgumentError);
    });

    test('by dish, with tax following what each person had', () {
      final d = computeSplit(
        amount: 1100,
        mode: SplitMode.dish,
        dishes: const [
          Dish('Thali', 200, {'me'}),
          Dish('Chicken', 600, {'ravi', 'karan'}),
          Dish('Roti', 200),
        ],
        people: const [
          SplitPerson('me'),
          SplitPerson('ravi'),
          SplitPerson('karan'),
          SplitPerson('neha'),
        ],
      );
      expect(d, {'me': 275, 'ravi': 385, 'karan': 385, 'neha': 55});
    });
  });

  test('a saved bill can be changed, and the old parts go', () async {
    final id = await s.addBill(
      tripId: trip,
      title: 'Dinner',
      amount: 1800,
      paidBy: ravi,
      splitMode: SplitMode.diet,
      vegPart: 800,
      detail: BillDetail(
        drinksPart: 400,
        // Karan ate veg and had no drink, only tonight.
        diet: {karan: Diet.veg},
        drinks: {karan: false},
      ),
    );
    var t = await view();
    expect(t.shareOf(ravi), 1200);
    expect(t.shareOf(karan), 200);
    final row = t.expenses.single;
    final d = BillDetail.parse(row.detail);
    expect(
      (d.drinksPart, d.diet[karan], d.drinks[karan]),
      (400, Diet.veg, false),
    );
    await s.addBill(
      id: id,
      tripId: trip,
      title: 'Dinner',
      amount: 2000,
      paidBy: me,
      splitMode: SplitMode.equal,
    );
    t = await view();
    expect(t.expenses, hasLength(1));
    expect((t.total, t.shareOf(ravi), t.paidBy(me)), (2000, 500, 2000));
    expect(t.expenses.single.at, row.at, reason: 'keeps its day');
    expect(t.balances.values.fold<double>(0, (a, b) => a + b), 0);
  });

  group('each person’s bill', () {
    Future<void> spend() async {
      final day = DateTime.now().subtract(const Duration(days: 1));
      await s.addBill(
        tripId: trip,
        title: 'Room',
        amount: 4000,
        paidBy: me,
        at: day,
      );
      await s.addBill(
        tripId: trip,
        title: 'Cab',
        amount: 1200,
        paidBy: ravi,
        at: day,
        splitMode: SplitMode.equal,
      );
      await s.addBill(
        tripId: trip,
        title: 'My shawl',
        amount: 350,
        paidBy: me,
        sharedWith: [me],
      );
    }

    test('says what to do first, then why, and never my own costs', () async {
      await spend();
      final t = await view();
      final b = personBill(t, ravi);
      expect((b.share, b.paid, b.todo.single.amount), (1300, 1200, 100));
      final text = billText(t, b, me: 'Arun', upi: 'arun@okaxis', whole: true);
      expect(text, contains('*Please pay Arun ₹100*'));
      expect(text, contains('UPI: arun@okaxis'));
      expect(text, contains('Cab: ₹300'));
      expect(text, contains('Together: ₹5,200'));
      expect(text, isNot(contains('shawl')));
      expect(
        '${billPdf(t, b, me: 'Arun', whole: true)}',
        isNot(contains('shawl')),
      );
      // The group's message leaves it out too, with the sums still right.
      final all = tripSummaryText(t, me: 'Arun');
      expect(all, contains('₹5,200 spent'));
      expect(all, contains('• Arun: paid ₹4,000, share ₹1,300'));
      expect(all, isNot(contains('You')));
    });

    test('a pay-back shows, and closes it for both', () async {
      await spend();
      var t = await view();
      await s.markPaid(trip, personBill(t, ravi).todo.single);
      t = await view();
      final b = personBill(t, ravi);
      expect(b.given, 100);
      expect(b.todo, isEmpty);
      expect(billText(t, b, me: 'Arun'), contains('nothing to pay'));
    });

    test('my own cost is my share by kind, not what I paid out', () async {
      await spend();
      final t = await view();
      expect(ownCost(t), {
        CostKind.stay: 1000,
        CostKind.travel: 300,
        CostKind.rest: 350,
      });
    });
  });

  test('a UPI link holds the amount and a safe name', () {
    final u = Uri.parse(
      upiLink(
        to: ' ravi@okaxis ',
        name: 'Ravi & Co',
        amount: 466.67,
        note: 'Goa trip',
      ),
    );
    expect((u.scheme, u.host), ('upi', 'pay'));
    expect(u.queryParameters, {
      'pa': 'ravi@okaxis',
      'pn': 'Ravi & Co',
      'am': '467.00',
      'cu': 'INR',
      'tn': 'Goa trip',
    });
    for (final ok in ['ravi@okaxis', '98765.x-1@ybl', 'a_b@paytm']) {
      expect(upiShape.hasMatch(ok), isTrue, reason: ok);
    }
    for (final no in ['ravi', 'ravi@', '@ybl', 'ravi@gmail com', 'a b@ybl']) {
      expect(upiShape.hasMatch(no), isFalse, reason: no);
    }
  });

  Future<int> seen(
    double amount,
    DateTime at, {
    String kind = 'purchase',
    String title = 'Tea stall',
    String category = 'Food & Dining',
    bool repeat = false,
  }) => db
      .into(db.financeTransactionTable)
      .insert(
        FinanceTransactionTableCompanion.insert(
          title: title,
          amount: amount,
          date: at,
          kind: Value(kind),
          category: Value(category),
          isRecurring: Value(repeat),
        ),
      );

  test('Money’s payments are offered once, and only for trip days', () async {
    final now = DateTime.now();
    final tea = await seen(180, now.subtract(const Duration(hours: 1)));
    await seen(900, now.subtract(const Duration(days: 9)));
    await seen(5000, now, kind: 'transfer');
    final typed = await seen(240, now);
    await s.addBill(tripId: trip, title: 'Snacks', amount: 240);
    final all = await db.select(db.financeTransactionTable).get();
    expect(unbilled(await view(), all).map((x) => x.id), [tea]);
    expect(unbilled(await view(), all, hidden: {tea}), isEmpty);
    await s.addBill(tripId: trip, title: 'Tea', amount: 200, moneyId: tea);
    expect(unbilled(await view(), all), isEmpty);
    expect(typed, isNot(tea));
  });

  test('home payments are never offered to the trip', () async {
    final now = DateTime.now();
    final dosa = await seen(320, now.subtract(const Duration(hours: 2)));
    await seen(649, now, title: 'Netflix', category: 'Subscriptions');
    await seen(5000, now, title: 'Groww SIP', category: 'Investments');
    await seen(1200, now, title: 'Gym', repeat: true);
    // The grocer, paid twice the month before: a home regular.
    for (final d in [20, 40, 50]) {
      await seen(
        400,
        now.subtract(Duration(days: d)),
        title: 'Fresh Mart',
        category: 'Groceries',
      );
    }
    final all = await db.select(db.financeTransactionTable).get();
    final before = unbilled(await view(), all).map((x) => x.id).toList();
    await seen(380, now, title: 'Fresh Mart', category: 'Groceries');
    final after = await db.select(db.financeTransactionTable).get();
    expect(unbilled(await view(), after).map((x) => x.id), before);
    expect(before, [dosa]);
  });

  test('the day writes itself from facts only', () async {
    final d = DateTime.now().subtract(const Duration(days: 1));
    DateTime at(int h, int m) => DateTime(d.year, d.month, d.day, h, m);
    expect(dayStory(await view(), d), isNull);
    await s.addVisit(name: 'Sonmuda', tripId: Value(trip), at: at(6, 30));
    await s.addVisit(name: 'Tea stall', tripId: Value(trip), at: at(8, 0));
    await s.addVisit(name: 'Falls', tripId: Value(trip), at: at(9, 10));
    await s.addBill(tripId: trip, title: 'Tea', amount: 80, at: at(8, 5));
    await s.addBill(tripId: trip, title: 'Dinner', amount: 900, at: at(20, 0));
    expect(
      dayStory(await view(), d),
      'Started at Sonmuda, 6:30 am. Then Tea stall and Falls. '
      '₹980 spent, most of it on Dinner.',
    );
  });

  test('a day keeps one line, and goes and returns with the trip', () async {
    final d = DateTime.now();
    await s.setDayLine(trip, d, 'Rain');
    await s.setDayLine(trip, d, ' Golden temples ');
    expect((await s.dayLines(trip)).single.line, 'Golden temples');
    await s.setDayLine(trip, d, '');
    expect(await s.dayLines(trip), isEmpty);
  });

  group('screens', () {
    late _Apps apps;
    late _Share share;
    late _Files files;
    late SharedPreferences prefs;

    Future<void> flush(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> open(
      WidgetTester t,
      Widget page, {
      bool dark = false,
      double scale = 1,
      Size size = const Size(420, 1900),
    }) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      apps = _Apps();
      share = _Share();
      files = _Files();
      shareOut = share;
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(path: '/page', builder: (_, _) => page),
          GoRoute(
            path: '/travel/plan/:step',
            builder: (_, g) {
              final q = g.uri.queryParameters;
              return switch (g.pathParameters['step']) {
                'settle' => SettleScreen(id: q['id']!),
                'pay' => PayScreen(id: q['id']!, to: q['to']!),
                'bills' => BillsScreen(id: q['id']!, who: q['who']),
                final x => Scaffold(body: Text('$x')),
              };
            },
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            travelPicsProvider.overrideWithValue(null),
            openAppsProvider.overrideWithValue(apps),
            tripFilesProvider.overrideWithValue(files),
          ],
          child: MaterialApp.router(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      router.push('/page');
      await flush(t);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    Finder k(String v) => find.byKey(ValueKey(v));
    String part(WidgetTester t, String n) =>
        t.widget<Text>(k('bill_part_$n')).data!;

    testWidgets('dinner by food, and Karan skips the drinks', (t) async {
      await open(t, BillSheet(tripId: trip, title: 'Dinner'));
      await t.enterText(k('bill_amount'), '1800');
      await t.enterText(k('bill_veg_part'), '800');
      await t.enterText(k('bill_drinks_part'), '400');
      await t.pump();
      expect(part(t, 'Ravi'), '₹700');
      expect(part(t, 'Neha'), '₹200');
      await t.tap(k('bill_drinks_Karan'));
      await t.pump();
      expect((part(t, 'Ravi'), part(t, 'Karan')), ('₹900', '₹500'));
      await t.tap(k('bill_save'));
      await flush(t);
      final e = (await t.runAsync(view))!.expenses.single;
      // Open it again: everything is as it was left.
      await open(t, BillSheet(tripId: trip, title: e.title, editing: e));
      expect((part(t, 'Ravi'), part(t, 'Karan')), ('₹900', '₹500'));
      await t.enterText(k('bill_drinks_part'), '1200');
      await t.pump();
      expect(find.textContaining('more than the bill'), findsOneWidget);
      await close(t);
    });

    testWidgets('by dish, and a cost that is only mine', (t) async {
      await open(t, BillSheet(tripId: trip, title: 'Lunch'));
      await t.enterText(k('bill_amount'), '1000');
      await t.tap(k('bill_mode_dish'));
      await t.pump();
      await t.enterText(k('bill_dish_amount_0'), '600');
      await t.tap(k('bill_dish_0_Ravi'));
      await t.pump();
      expect(part(t, 'Ravi'), '₹1,000', reason: 'tax follows the dish');
      await t.tap(k('bill_add_dish'));
      await t.pump();
      await t.enterText(k('bill_dish_amount_1'), '400');
      await t.pump();
      expect((part(t, 'Ravi'), part(t, 'Neha')), ('₹700', '₹100'));
      await t.tap(k('bill_only_me'));
      await t.pump();
      await t.tap(k('bill_save'));
      await flush(t);
      final v = (await t.runAsync(view))!;
      expect(v.settlements, isEmpty);
      expect(onlyFor(v, v.expenses.single, me), isTrue);
      await close(t);
    });

    testWidgets('tap share amount jumps to By person with live status', (
      t,
    ) async {
      await open(t, BillSheet(tripId: trip, title: 'Dinner'));
      await t.enterText(k('bill_amount'), '1000');
      await t.pump();
      expect(k('bill_diet_filter_all'), findsOneWidget);
      expect(k('bill_diet_filter_veg'), findsOneWidget);
      expect(k('bill_diet_filter_nonveg'), findsOneWidget);
      expect(k('bill_owes_summary'), findsOneWidget);
      expect(k('bill_share_btn'), findsOneWidget);

      await t.tap(k('bill_part_Ravi'));
      await t.pump();
      expect(k('bill_custom_Ravi'), findsOneWidget);
      expect(k('bill_custom_status'), findsOneWidget);

      await t.enterText(k('bill_custom_Ravi'), '400');
      await t.pump();
      expect(find.textContaining('Assigned ₹400 of ₹1,000'), findsOneWidget);
      expect(find.textContaining('₹600 left'), findsOneWidget);

      await t.tap(k('bill_custom_clear'));
      await t.pump();
      expect(
        find.textContaining('Unfilled friends split the rest'),
        findsOneWidget,
      );
      await close(t);
    });

    testWidgets('settle up: pay a friend by UPI, then mark it', (t) async {
      await t.runAsync(
        () =>
            s.addBill(tripId: trip, title: 'Room', amount: 4000, paidBy: ravi),
      );
      await open(t, SettleScreen(id: trip));
      expect(find.text('Three payments and everyone is even'), findsOneWidget);
      await t.tap(k('settle_pay_$ravi'));
      await flush(t);
      await t.enterText(k('pay_upi'), 'ravi');
      await t.tap(k('pay_open'));
      await flush(t);
      expect(find.textContaining('looks like'), findsOneWidget);
      expect(apps.seen, isEmpty);
      await t.enterText(k('pay_upi'), 'ravi@okaxis');
      await t.tap(k('pay_open'));
      await flush(t);
      expect(apps.seen.single.queryParameters['am'], '1000.00');
      expect(find.text('Did it go through?'), findsOneWidget);
      expect(
        (await t.runAsync(view))!.settlements,
        hasLength(3),
        reason: 'opening an app is not paying',
      );
      await t.tap(k('pay_done'));
      await flush(t);
      final v = (await t.runAsync(view))!;
      expect(v.settlements, hasLength(2));
      expect(v.people.firstWhere((p) => p.id == ravi).upi, 'ravi@okaxis');
      await close(t);
    });

    testWidgets('a friend’s bill: text, code and PDF', (t) async {
      await t.runAsync(
        () => s.addBill(tripId: trip, title: 'Room', amount: 4000),
      );
      await open(t, BillsScreen(id: trip));
      expect(find.byType(QrView), findsNothing);
      await t.enterText(k('bills_my_upi'), 'arun@okaxis');
      await t.tap(k('bills_upi_save'));
      await flush(t);
      expect(find.byType(QrView), findsOneWidget);
      await t.tap(k('bills_who_Neha'));
      await t.pump();
      await t.tap(k('bills_whatsapp'));
      await flush(t);
      expect(share.sent.single, startsWith('Hi Neha'));
      expect(share.sent.single, contains('₹1,000'));
      await close(t);
    });

    testWidgets('the Money tab offers what Money saw', (t) async {
      await t.runAsync(() async {
        await s.addBill(tripId: trip, title: 'Room', amount: 4000);
        await seen(180, DateTime.now());
      });
      await open(t, TripScreen(id: trip, tab: TripTab.money));
      await t.ensureVisible(k('money_seen_no'));
      expect(find.text('₹1,000'), findsWidgets);
      expect(find.text('Coming back to you'), findsOneWidget);
      await t.tap(k('money_seen_no'));
      await flush(t);
      expect(k('money_seen'), findsNothing);
      await close(t);
    });

    testWidgets('good night keeps a line, and the story shows it', (t) async {
      await t.runAsync(() => s.addVisit(name: 'Falls', tripId: Value(trip)));
      await open(t, NightScreen(id: trip));
      expect(find.textContaining('Started at Falls'), findsOneWidget);
      await t.enterText(k('night_line'), 'Golden temples');
      await t.tap(k('night_done'));
      await flush(t);
      await open(t, StoryScreen(id: trip));
      expect(find.byKey(const ValueKey('report_verdict')), findsOneWidget);
      await t.scrollUntilVisible(find.text('Golden temples'), 200);
      await t.tap(k('story_pdf'));
      await flush(t);
      expect('${files.made.single.$2}', contains('Golden temples'));
      await close(t);
    });

    for (final dark in [false, true]) {
      testWidgets('small phone, big text, ${dark ? 'dark' : 'light'}', (
        t,
      ) async {
        await t.runAsync(() async {
          await s.addBill(
            tripId: trip,
            title: 'Dinner by the long river road',
            amount: 12345,
            paidBy: ravi,
            splitMode: SplitMode.diet,
            vegPart: 5000,
            detail: const BillDetail(drinksPart: 3000),
          );
          await seen(180, DateTime.now());
          await s.addVisit(name: 'Falls', tripId: Value(trip));
          await s.endTrip(trip);
        });
        final row = (await t.runAsync(view))!.expenses.single;
        for (final page in [
          BillSheet(tripId: trip, title: row.title, editing: row),
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: MoneyTab(trip: (await t.runAsync(view))!),
            ),
          ),
          SettleScreen(id: trip),
          PayScreen(id: trip, to: ravi),
          BillsScreen(id: trip, who: neha),
          NightScreen(id: trip),
          StoryScreen(id: trip),
          const PassportScreen(),
        ]) {
          await open(t, page, dark: dark, scale: 2, size: const Size(320, 640));
          expect(t.takeException(), isNull, reason: '${page.runtimeType}');
          for (var i = 0; i < 7; i++) {
            final l = find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            );
            if (l.evaluate().isEmpty) break;
            await t.drag(l.first, const Offset(0, -420));
            await t.pump(const Duration(milliseconds: 60));
            expect(
              t.takeException(),
              isNull,
              reason: '${page.runtimeType} after $i',
            );
          }
        }
        await close(t);
      });
    }
  });

  tearDownAll(() => shareOut = DeviceShareOut());
}
