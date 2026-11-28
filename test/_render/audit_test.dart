import 'dart:io';
import 'dart:ui' as ui;
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_providers.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/features/promises/promise_sheet.dart';
import 'package:ascent/features/promises/promises_screen.dart';
import 'package:ascent/features/travel/travel_screen.dart';
import 'package:ascent/features/travel/trip_screen.dart';
import 'package:ascent/features/travel/visit_sheet.dart';
import 'package:ascent/features/travel/bill_sheet.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(() async {
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets('audit', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final now = DateTime.now();
    late String p1, tripId, visitId;
    final err = await tester.runAsync(() async {
     try {
      var fake = now.subtract(const Duration(days: 6));
      final ps = PromiseService(db, clock: () => fake);
      p1 = await ps.create(title: 'Walk 20 minutes');
      await ps.create(title: 'No phone after 10 pm', lengthDays: 30);
      for (var d = 5; d >= 1; d--) {
        fake = now.subtract(Duration(days: d));
        await ps.checkIn(p1, d == 3 ? 'missed' : 'kept', day: fake);
      }
      final ts = TravelService(db);
      tripId = await ts.createTrip(name: 'Goa with friends', start: now.subtract(const Duration(days: 1)), end: now.add(const Duration(days: 3)), people: ['Rahul', 'Priya']);
      visitId = await ts.addVisit(name: 'Baga Beach', area: 'North Goa', kind: 'beach', weather: '31° sunny', tripId: Value(tripId));
      await ts.addVisit(name: 'Fishermans Wharf', area: 'Panjim', kind: 'food', tripId: Value(tripId));
      await ts.addBill(tripId: tripId, title: 'Dinner', amount: 3200);
      await ts.addBill(tripId: tripId, title: 'Scooter rent', amount: 1500);
      await ts.addVisit(name: 'Cafe Mocha', area: 'Indiranagar');
      return null;
     } catch (e, st) { return '$e $st'; }
    });
    // ignore: avoid_print
    if (err != null) print('SEED ERR $err');
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shots = <String, Widget>{
      'promises': const PromisesScreen(),
      'promise_detail': PromiseDetailSheet(id: p1),
      'promise_new': const PromiseSheet(),
      'travel': const TravelScreen(),
      'trip_plan': TripScreen(id: tripId),
      'trip_money': TripScreen(id: tripId, tab: TripTab.money),
      'visit': VisitSheet(visitId: visitId),
      'bill': BillSheet(tripId: tripId),
    };
    for (final e in shots.entries) {
      final key = GlobalKey();
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [databaseProvider.overrideWithValue(db), sharedPreferencesProvider.overrideWithValue(prefs), promiseNudgerProvider.overrideWithValue(null)],
        child: RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: AscentTheme.light(), home: Scaffold(body: e.value))),
      ));
      for (var i = 0; i < 8; i++) { await tester.pump(const Duration(milliseconds: 150)); await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); }
      await tester.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/claude-1001/-home-arunsinghvisen-Ascent-Beta/01d81dd7-5c0f-4174-ad12-5de70c6c1c3c/scratchpad/audit/${e.key}.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      tester.takeException();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
