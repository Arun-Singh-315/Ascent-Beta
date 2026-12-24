import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/v7/home_glass_header.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> flushAndClose(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  }

  Widget wrap(
    Widget child, {
    bool dark = false,
    double scale = 1.0,
  }) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPreferencesProvider.overrideWithValue(prefs),
      unlockedFeaturesProvider.overrideWith(
        () => _FixedFeatures({
          AscentFeature.things,
          AscentFeature.care,
          AscentFeature.money,
        }),
      ),
      todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(500)),
      dailyWaterGoalStreamProvider.overrideWith((ref) => Stream.value(2500)),
      currentMonthSpendingStreamProvider.overrideWith(
        (ref) => Stream.value(11317),
      ),
      todayMedicineLogsStreamProvider.overrideWith(
        (ref) => Stream.value(const []),
      ),
      allMedicinesStreamProvider.overrideWith((ref) => Stream.value(const [])),
    ],
    child: MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: w!,
      ),
      home: Scaffold(body: child),
    ),
  );

  testWidgets('renders 4 unique tiles with zero duplicate NEXT or live pill', (
    t,
  ) async {
    await t.pumpWidget(wrap(const HomeGlassHeader(fullBleed: false)));
    await t.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('home_live_pill')), findsNothing);
    expect(find.byKey(const ValueKey('home_glass_tab_things')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_glass_tab_water')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_glass_tab_spent')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_glass_tab_care')), findsOneWidget);
    expect(find.text('NEXT'), findsNothing);

    await t.tap(find.byKey(const ValueKey('home_glass_tab_water')));
    await t.pumpAndSettle();
    expect(find.text('0.5 L'), findsOneWidget);
    expect(find.text('+ 250 ml'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('home_glass_tab_spent')));
    await t.pumpAndSettle();
    expect(find.text('Open Money ›'), findsOneWidget);
    expect(find.text('₹11,317'), findsOneWidget);

    await flushAndClose(t);
  });

  testWidgets('fits 320 px at 2x text without overflow (light & dark)', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    for (final dark in [false, true]) {
      await t.pumpWidget(
        wrap(const HomeGlassHeader(fullBleed: false), dark: dark, scale: 2.0),
      );
      await t.pump(const Duration(milliseconds: 250));
      expect(t.takeException(), isNull);
      await flushAndClose(t);
    }
  });
}

class _FixedFeatures extends UnlockedFeaturesNotifier {
  _FixedFeatures(this._set);
  final Set<AscentFeature> _set;

  @override
  Set<AscentFeature> build() => _set;
}
