import 'dart:typed_data';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/services/share_intake.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/nearby_finder.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/ticket_reader.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/features/travel/booking/add_booking_screen.dart';
import 'package:ascent/features/travel/booking/booking_screen.dart';
import 'package:ascent/features/travel/booking/bookings_screen.dart';
import 'package:ascent/features/travel/booking/nearby_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source implements TicketSource {
  List<String> picks = [];
  String? copied;
  final words = <String, String>{};
  final passwords = <String, String>{};

  @override
  Future<List<String>> pick() async => picks;
  @override
  Future<String?> camera() async => picks.firstOrNull;
  @override
  Future<String?> clipboard() async => copied;
  @override
  Future<TicketFile> load(String path) async =>
      TicketFile(path, Uint8List.fromList(path.codeUnits));
  @override
  Future<String> read(String path, {String? password}) async {
    final need = passwords[path];
    if (need != null && need != password) {
      throw TicketLocked(wrong: password != null);
    }
    return words[path] ?? '';
  }
}

class _Nearby implements NearbyFinder {
  bool offline = false;
  int calls = 0;
  @override
  Future<({LocationFix at, List<NearbyPlace> places})> find(
    String address, {
    LocationFix? known,
  }) async {
    calls++;
    if (offline) throw Exception('no signal');
    return (
      at: const LocationFix(22.67, 81.75),
      places: const [
        NearbyPlace(
          name: 'Narmada Udgam',
          lat: 22.672,
          lon: 81.752,
          meters: 300,
        ),
        NearbyPlace(name: 'Kapildhara', lat: 22.70, lon: 81.70, meters: 6100),
      ],
    );
  }
}

class _Apps extends OpenApps {
  final seen = <Uri>[];
  @override
  Future<bool> view(Uri uri, {String? package}) async {
    seen.add(uri);
    return true;
  }
}

/// A day [days] from now, at [h]:[m].
DateTime _in(int days, [int h = 0, int m = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days, h, m);
}

String _dmy(DateTime d) => DateFormat('dd-MM-yy').format(d);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer box;
  late _Source source;
  late _Nearby nearby;
  late _Apps apps;
  late BookingService service;
  late GoRouter router;
  var canRing = true;

  setUp(() async {
    canRing = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    source = _Source();
    nearby = _Nearby();
    apps = _Apps();
    box = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        ticketSourceProvider.overrideWithValue(source),
        nearbyFinderProvider.overrideWithValue(nearby),
        openAppsProvider.overrideWithValue(apps),
        travelAlertsAllowedProvider.overrideWithValue(() async => canRing),
        travelAskAlertsProvider.overrideWithValue(() async => canRing),
      ],
    );
    service = BookingService(db);
    await db
        .into(db.userProfileTable)
        .insert(UserProfileTableCompanion.insert(name: 'Arun Singh'));
  });
  tearDown(() async {
    box.dispose();
    await db.close();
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
    WidgetTester t,
    String at, {
    bool dark = false,
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('root')),
        ),
        GoRoute(
          path: '/travel/add-booking',
          builder: (_, s) => AddBookingScreen(
            tripId: s.uri.queryParameters['trip'],
            bookingId: s.uri.queryParameters['id'],
            kind: s.uri.queryParameters['kind'] == null
                ? null
                : BookingKind.from(s.uri.queryParameters['kind']),
          ),
        ),
        GoRoute(
          path: '/travel/bookings',
          builder: (_, s) => BookingsScreen(
            tripId: s.uri.queryParameters['trip']!,
            built: true,
          ),
        ),
        GoRoute(
          path: '/travel/booking',
          builder: (_, s) => BookingScreen(id: s.uri.queryParameters['id']!),
        ),
        GoRoute(
          path: '/travel/nearby',
          builder: (_, s) =>
              NearbyScreen(bookingId: s.uri.queryParameters['booking']!),
        ),
      ],
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: box,
        child: MaterialApp.router(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          routerConfig: router,
        ),
      ),
    );
    if (at != '/') router.push(at);
    await flush(t);
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  }

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await t.ensureVisible(f);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(f);
    await flush(t);
  }

  Future<List<BookingView>> all(WidgetTester t) async =>
      (await t.runAsync(() => service.bookings()))!;

  String sms() =>
      'PNR:8524163970,TRN:12824,DOJ:${_dmy(_in(5))},SL,NZM-APR,DP:17:25,'
      'ARUN+3,S4 33,S4 34,S4 35,S4 36,FARE:2600';
  String hotel() =>
      'Booking confirmed\nHoliday Homes Amarkantak\nBooking ID: HH20418\n'
      'Check-in: ${DateFormat('d MMM yyyy').format(_in(6))}, 12:00 PM\n'
      'Check-out: ${DateFormat('d MMM yyyy').format(_in(8))}, 10:00 AM\n'
      'Address: Near Narmada Temple, Amarkantak\nPhone: 9876543210\n'
      'Total paid: 6000';

  Future<({String id, String tripId})> put(
    WidgetTester t,
    String text, {
    String? trip,
  }) async {
    final r = (await t.runAsync(
      () => service.save(
        const TicketParser().parse(text, now: DateTime.now()),
        tripId: trip,
      ),
    ))!;
    return (id: r.id, tripId: r.tripId);
  }

  testWidgets('a copied SMS becomes a saved booking, trip, bill, reminder', (
    t,
  ) async {
    source.copied = sms();
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    expect(find.text('Found one booking'), findsOneWidget);
    await tap(t, 'ticket_check');
    expect(find.text('8524163970'), findsOneWidget);
    expect(find.textContaining('17:25'), findsWidgets);
    await tap(t, 'ticket_save');
    final b = (await all(t)).single;
    expect(b.row.number, '12824');
    expect(b.seats.length, 4);
    expect(b.row.expenseId, isNotNull);
    expect(b.row.reminderId, isNotNull);
    expect(find.text('Your trip built itself'), findsOneWidget);
    expect(find.byKey(ValueKey('booking_${b.id}')), findsOneWidget);
    await done(t);
  });

  testWidgets('an empty clipboard says what to do', (t) async {
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    expect(find.textContaining('Nothing copied yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket_pick')), findsOneWidget);
    await done(t);
  });

  testWidgets('several files are checked one by one into one trip', (t) async {
    source
      ..picks = ['train.pdf', 'hotel.png', 'cat.jpg']
      ..words['train.pdf'] = sms()
      ..words['hotel.png'] = hotel()
      ..words['cat.jpg'] = 'meow';
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_pick');
    expect(find.text('Found 2 bookings'), findsOneWidget);
    expect(find.text('Not read'), findsOneWidget);
    await tap(t, 'ticket_check');
    await tap(t, 'ticket_save');
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.textContaining('Holiday Homes'), findsWidgets);
    await tap(t, 'ticket_save');
    final list = await all(t);
    expect(list.length, 2);
    expect({for (final b in list) b.row.tripId}.length, 1);
    expect(list.every((b) => b.files.length == 1), isTrue);
    await done(t);
  });

  testWidgets('a ₹ that may be a 7 must be settled before saving', (t) async {
    source
      ..picks = ['hotel.png']
      ..words['hotel.png'] = hotel().replaceAll('paid: 6000', 'paid: 76,000');
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_pick');
    await tap(t, 'ticket_check');
    await tap(t, 'ticket_save');
    expect(await all(t), isEmpty);
    await tap(t, 'price_6000');
    expect(find.byKey(const ValueKey('ticket_price_check')), findsNothing);
    await tap(t, 'ticket_save');
    expect((await all(t)).single.row.price, 6000);
    await done(t);
  });

  testWidgets('an unknown name asks which one is you, once', (t) async {
    await t.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(const UserProfileTableCompanion(name: Value('Chintu'))),
    );
    String slip(String pnr) =>
        'PNR $pnr Train No 12824\n'
        'From DELHI NZM (NZM) To PENDRA ROAD (PND)\n'
        'Departure 17:25 ${_dmy(_in(5))}\n'
        '1 ARUN SINGH 28 M CNF/S4/33/LB\n2 RAVI KUMAR 29 M CNF/S4/34/MB\n'
        'Total Fare Rs. 1000';
    source.copied = slip('8524163970');
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    await tap(t, 'ticket_check');
    await tap(t, 'ticket_save');
    expect(await all(t), isEmpty);
    await tap(t, 'who_Arun Singh');
    await tap(t, 'ticket_save');
    final trip = (await all(t)).single.row.tripId;
    final v = (await t.runAsync(() => service.travel.trip(trip)))!;
    expect(v.people.length, 2);
    expect(v.myShare, 500);
    // The next ticket knows.
    source.copied = slip('8524163971');
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    await tap(t, 'ticket_check');
    expect(find.byKey(const ValueKey('ticket_who')), findsNothing);
    await done(t);
  });

  testWidgets('Travel leads Home from a day before until the trip ends', (
    t,
  ) async {
    final now = DateTime.now();
    Future<void> bus(Duration away) async {
      final at = now.add(away);
      await t.runAsync(
        () => service.save(
          TicketDraft(
            kind: BookingKind.bus,
            from: 'Delhi',
            to: 'Manali',
            start: at,
            startTimed: true,
          ),
          newTrip: true,
        ),
      );
    }

    await open(t, '/travel/add-booking');
    final sub = box.listen(travelComesFirstProvider, (_, _) {});
    await bus(const Duration(days: 3));
    await flush(t);
    expect(sub.read(), isFalse);
    await bus(const Duration(hours: 5));
    await flush(t);
    expect(sub.read(), isTrue);
    sub.close();
    await done(t);
  });

  testWidgets('a reminder that can’t ring says so, until it can', (t) async {
    canRing = false;
    source.copied = sms();
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    await tap(t, 'ticket_check');
    await tap(t, 'ticket_save');
    expect(find.textContaining('it can’t ring yet'), findsOneWidget);
    final b = (await all(t)).single;
    await open(t, '/travel/booking?id=${b.id}');
    expect(find.textContaining('Tap to allow'), findsOneWidget);
    canRing = true;
    await tap(t, 'booking_remind');
    expect(find.textContaining('Tap to allow'), findsNothing);
    expect((await all(t)).single.row.reminderId, isNotNull);
    await done(t);
  });

  testWidgets('a locked PDF asks for its password', (t) async {
    source
      ..picks = ['locked.pdf']
      ..words['locked.pdf'] = sms()
      ..passwords['locked.pdf'] = 'arun1998';
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_pick');
    await t.tap(find.text('This PDF has a password'));
    await flush(t);
    await t.enterText(find.byKey(const ValueKey('ask_text')), 'nope');
    await tap(t, 'ask_done');
    expect(find.text('That password didn’t open it'), findsOneWidget);
    await t.tap(find.text('That password didn’t open it'));
    await flush(t);
    await t.enterText(find.byKey(const ValueKey('ask_text')), 'arun1998');
    await tap(t, 'ask_done');
    expect(find.text('Found one booking'), findsOneWidget);
    await done(t);
  });

  testWidgets('one typed line fills the form and hand edits win', (t) async {
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_type');
    final day = DateFormat('d MMM').format(_in(5)).toLowerCase();
    final line = find.byKey(const ValueKey('ticket_line'));
    await t.enterText(line, 'delhi to manali bus $day 9:30 pm 1200');
    await flush(t);
    expect(find.text('Manali'), findsOneWidget);
    expect(find.text('21:30'), findsOneWidget);
    // The price, changed by hand, survives more typing in the line.
    await tap(t, 'field_price');
    await t.enterText(find.byKey(const ValueKey('ask_text')), '1500');
    await tap(t, 'ask_done');
    await t.enterText(line, 'delhi to manali bus $day 10:30 pm 1200');
    await flush(t);
    await tap(t, 'form_save');
    final b = (await all(t)).single;
    expect(b.kind, BookingKind.bus);
    expect(b.row.toPlace, 'Manali');
    expect(b.row.price, 1500);
    expect(b.row.startAt.hour, 22);
    await done(t);
  });

  testWidgets('the same ticket again updates it', (t) async {
    await put(t, sms());
    source.copied = sms().replaceAll('S4 33', 'S7 12');
    await open(t, '/travel/add-booking');
    await tap(t, 'ticket_paste');
    await tap(t, 'ticket_check');
    expect(find.textContaining('Saving updates it'), findsOneWidget);
    await tap(t, 'ticket_save');
    final b = (await all(t)).single;
    expect(b.seats.any((s) => s.coach == 'S7'), isTrue);
    await done(t);
  });

  testWidgets('gaps show between bookings and open the right help', (t) async {
    final a = await put(t, sms());
    await put(t, hotel(), trip: a.tripId);
    await open(t, '/travel/bookings?trip=${a.tripId}');
    expect(find.byKey(const ValueKey('gap_wayHome')), findsOneWidget);
    await tap(t, 'gap_ride');
    await t.tap(find.text('See the way on Maps'));
    await flush(t);
    expect(apps.seen.single.path, '/maps/dir/');
    expect(apps.seen.single.queryParameters['destination'], isNotEmpty);
    await done(t);
  });

  testWidgets('station board shows coach, seats, PNR; delete has Undo', (
    t,
  ) async {
    final a = await put(t, sms());
    await open(t, '/travel/booking?id=${a.id}');
    expect(
      t.widget<Text>(find.byKey(const ValueKey('booking_coach'))).data,
      'S4',
    );
    expect(find.text('852 416 3970'), findsOneWidget);
    expect(find.text('In 5 days'), findsOneWidget);
    await tap(t, 'booking_remind');
    expect((await all(t)).single.row.reminderId, isNotNull);
    await t.tap(find.byTooltip('More'));
    await flush(t);
    await t.tap(find.text('Delete booking'));
    await flush(t);
    expect(await all(t), isEmpty);
    await t.tap(find.text('Undo'));
    await flush(t);
    expect((await all(t)).length, 1);
    await done(t);
  });

  testWidgets('editing a booking changes only what was changed', (t) async {
    final a = await put(t, sms());
    await open(t, '/travel/add-booking?id=${a.id}');
    await tap(t, 'field_seats');
    await t.enterText(find.byKey(const ValueKey('ask_text')), 'B2 21 to 24');
    await tap(t, 'ask_done');
    await tap(t, 'form_save');
    final b = (await all(t)).single;
    expect(b.seats.first.coach, 'B2');
    expect(b.row.ref, '8524163970');
    expect(b.row.price, 2600);
    await done(t);
  });

  testWidgets('nearby: offline says so, then finds, saves and adds', (t) async {
    final a = await put(t, hotel());
    nearby.offline = true;
    await open(t, '/travel/nearby?booking=${a.id}');
    expect(
      find.textContaining('needs internet the first time'),
      findsOneWidget,
    );
    nearby.offline = false;
    await tap(t, 'nearby_retry');
    await tap(t, 'near_Kapildhara');
    await tap(t, 'nearby_add');
    final stops = (await t.runAsync(() => service.stops(a.tripId)))!;
    expect(stops.single.name, 'Kapildhara');
    // Opens again without asking the internet.
    nearby.offline = true;
    final calls = nearby.calls;
    router.push('/travel/nearby?booking=${a.id}');
    await flush(t);
    expect(find.byKey(const ValueKey('near_Kapildhara')), findsOneWidget);
    expect(nearby.calls, calls);
    await done(t);
  });

  for (final dark in [false, true]) {
    testWidgets('nothing overflows at 320 px and double text, dark $dark', (
      t,
    ) async {
      final a = await put(t, sms());
      final h = await put(t, hotel(), trip: a.tripId);
      source.copied = sms();
      for (final at in [
        '/travel/add-booking',
        '/travel/add-booking?kind=train',
        '/travel/bookings?trip=${a.tripId}',
        '/travel/booking?id=${a.id}',
        '/travel/booking?id=${h.id}',
        '/travel/nearby?booking=${h.id}',
      ]) {
        await open(t, at, dark: dark, scale: 2, size: const Size(320, 640));
        expect(t.takeException(), isNull, reason: at);
      }
      await open(
        t,
        '/travel/add-booking',
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      await tap(t, 'ticket_paste');
      await tap(t, 'ticket_check');
      expect(t.takeException(), isNull);
      await done(t);
    });
  }

  test('shares: tickets go to Travel, other text stays for Mindspace', () {
    final pdf = ShareIntake.tickets([
      SharedMediaFile(path: '/c/t.pdf', type: SharedMediaType.file),
      SharedMediaFile(path: '/c/a.png', type: SharedMediaType.image),
    ])!;
    expect(pdf.files, ['/c/t.pdf', '/c/a.png']);
    expect(
      ShareIntake.tickets([
        SharedMediaFile(path: sms(), type: SharedMediaType.text),
      ])!.text,
      sms(),
    );
    for (final t in ['Try the ramen place', 'https://maps.example/ramen']) {
      expect(
        ShareIntake.tickets([
          SharedMediaFile(path: t, type: SharedMediaType.text),
        ]),
        isNull,
      );
    }
  });

  test('shares and booking links may open their Travel screens', () {
    for (final to in [
      '/travel/add-booking?share=1766',
      '/travel/booking?id=abc',
      '/travel/bookings?trip=abc',
      '/travel/nearby?booking=abc',
    ]) {
      expect(NotificationService.destinationForPayload(to), to);
    }
  });
}
