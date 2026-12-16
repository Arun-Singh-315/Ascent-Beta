import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/ticket_sms.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/features/travel/booking/add_booking_screen.dart';
import 'package:ascent/features/travel/booking/ticket_found.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Inbox implements TicketSmsGateway {
  bool allowed = false, willAllow = true;
  int asked = 0, read = 0;
  final rows = <TicketSmsRow>[];

  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> request() async {
    asked++;
    return allowed = willAllow;
  }

  @override
  Future<List<TicketSmsRow>> tickets({required DateTime since}) async {
    read++;
    return rows;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late _Inbox inbox;
  late ProviderContainer box;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime inDays(int n) => DateTime(today.year, today.month, today.day + n);
  String train(String pnr, int days) =>
      'PNR:$pnr,TRN:12824,DOJ:${DateFormat('dd-MM-yy').format(inDays(days))},'
      'SL,NZM-PND,DP:17:25,S4 33,S4 34,Fare:1270';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    inbox = _Inbox();
    box = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        ticketSmsGatewayProvider.overrideWithValue(inbox),
        travelAskAlertsProvider.overrideWithValue(() async => true),
      ],
    );
  });
  tearDown(() async {
    box.dispose();
    await db.close();
  });

  Future<String> trip(int from, int to) => box
      .read(travelServiceProvider)
      .createTrip(name: 'Amarkantak', start: inDays(from), end: inDays(to));

  test('nothing is read until it is turned on', () async {
    inbox
      ..allowed = true
      ..rows.add((id: '1', body: train('2453180967', 5)));
    final s = box.read(ticketSmsProvider);
    expect(await s.find(), isNull);
    expect(inbox.read, 0);
  });

  test('a refusal leaves it off and is not asked again', () async {
    inbox.willAllow = false;
    final s = box.read(ticketSmsProvider);
    expect(await s.turnOn(), isFalse);
    expect(s.isOn, isFalse);
    expect(s.asked, isTrue);
  });

  test('finds the soonest new ticket and its trip', () async {
    final id = await trip(5, 8);
    inbox.rows.addAll([
      (id: '4', body: 'Big sale! 20% off flights, book by tomorrow'),
      (id: '3', body: train('2453180111', 30)),
      (id: '2', body: train('2453180967', 5)),
      (id: '1', body: train('2453180222', -3)),
    ]);
    final s = box.read(ticketSmsProvider);
    await s.turnOn();
    final f = (await s.find())!;
    expect(f.draft.ref, '2453180967');
    expect(f.trip?.id, id);
    // Already in the app: the next one is offered instead.
    await box.read(bookingServiceProvider).save(f.draft, tripId: id);
    expect((await s.find())!.draft.ref, '2453180111');
  });

  test('saying no covers that ticket’s other messages, until undone', () async {
    inbox.rows.addAll([
      (id: '2', body: train('2453180967', 5)),
      (id: '1', body: train('2453180967', 5)),
    ]);
    final s = box.read(ticketSmsProvider);
    await s.turnOn();
    await s.done('1');
    expect(await s.find(), isNull);
    await s.undone('1');
    expect(await s.find(), isNotNull);
  });

  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> open(
    WidgetTester t, {
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: TicketFoundCard(invite: true)),
          ),
        ),
        GoRoute(
          path: '/travel/add-booking',
          builder: (_, s) =>
              AddBookingScreen(tripId: s.uri.queryParameters['trip']),
        ),
      ],
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: box,
        child: MaterialApp.router(
          theme: AscentTheme.light(),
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
    await flush(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  testWidgets('asked once, then “add this to your trip?”, then added', (
    t,
  ) async {
    final id = (await t.runAsync(() => trip(5, 8)))!;
    inbox.rows.add((id: '7', body: train('2453180967', 5)));
    await open(t);
    expect(inbox.asked, 0, reason: 'never without a tap');
    await t.tap(find.byKey(const ValueKey('sms_on')));
    await flush(t);
    expect(inbox.asked, 1);
    expect(find.text('Add this to your Amarkantak trip?'), findsOneWidget);
    expect((await t.runAsync(() => db.select(db.bookingTable).get())), isEmpty);
    await t.tap(find.byKey(const ValueKey('sms_add')));
    await flush(t);
    await flush(t);
    expect(find.text('Is this right?'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('ticket_save')));
    await t.tap(find.byKey(const ValueKey('ticket_save')));
    await flush(t);
    final saved = (await t.runAsync(() => db.select(db.bookingTable).get()))!;
    expect(saved.single.tripId, id);
    expect(saved.single.ref, '2453180967');
    expect(find.byKey(const ValueKey('sms_ticket')), findsNothing);
    expect(find.text('Added to your trip'), findsOneWidget);
    await close(t);
  });

  testWidgets('no means no, and the offer is not repeated', (t) async {
    await t.runAsync(() => trip(5, 8));
    await open(t);
    await t.tap(find.byKey(const ValueKey('sms_off')));
    await flush(t);
    expect(inbox.asked, 0);
    expect(find.byKey(const ValueKey('sms_invite')), findsNothing);
    await close(t);
  });

  testWidgets('fits a small phone with big text', (t) async {
    await t.runAsync(() => trip(5, 8));
    await open(t, scale: 2, size: const Size(320, 640));
    expect(t.takeException(), isNull);
    inbox.rows.add((id: '7', body: train('2453180967', 5)));
    await t.ensureVisible(find.byKey(const ValueKey('sms_on')));
    await t.tap(find.byKey(const ValueKey('sms_on')));
    await flush(t);
    expect(find.byKey(const ValueKey('sms_ticket')), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });
}
