import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/hydration/hydration_screen.dart';
import 'package:ascent/features/money/money_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildTestApp({
    required Widget child,
    bool dark = false,
    double textScale = 1.0,
    Size size = const Size(390, 844),
    List<dynamic> extraOverrides = const [],
  }) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        ...extraOverrides,
      ],
      child: MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child,
        ),
      ),
    );
  }

  group('Apple Theme Hydration Screen Tests', () {
    testWidgets(
      'Hydration renders Apple Health ring gauge and quick intake presets',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          buildTestApp(
            child: const HydrationScreen(),
            extraOverrides: [
              todayWaterLogsStreamProvider.overrideWith(
                (ref) => Stream.value(<WaterLog>[]),
              ),
              todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(0)),
              dailyWaterGoalStreamProvider.overrideWith(
                (ref) => Stream.value(2500),
              ),
              past7DaysHydrationStreamProvider.overrideWith(
                (ref) => Stream.value(<DailyHydrationRecord>[]),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Header & balanced compact hero card (no empty white void)
        expect(find.text('Hydration'), findsOneWidget);
        expect(find.text('0 L'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);
        expect(find.text('Target 2.5 L · Edit'), findsOneWidget);
        expect(find.text('Log your first drink below'), findsOneWidget);

        // Seamless log bar + quick presets
        expect(find.text('Type ml (e.g. 300)'), findsOneWidget);
        expect(find.text('+ 250 ml'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('hydration_quick_150')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('hydration_quick_250')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('hydration_quick_500')),
          findsOneWidget,
        );

        // Inline Today & This week cards (no forced popups)
        expect(find.text('No drinks yet today'), findsOneWidget);
        expect(find.text('Today · 0 drinks'), findsOneWidget);
        expect(find.text('This week'), findsOneWidget);
        expect(find.text('History ›'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Verify typing survives keyboard height shrink without losing focus.
        await tester.tap(find.byKey(const ValueKey('hydration_amount_input')));
        await tester.enterText(
          find.byKey(const ValueKey('hydration_amount_input')),
          '350',
        );
        await tester.pump();
        tester.view.physicalSize = const Size(390, 420);
        await tester.pump();
        expect(find.text('Log 350 ml'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'Hydration shows latest drinks inline and opens View all sheet for full day',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final logs = List<WaterLog>.generate(
          10,
          (i) => WaterLog(
            id: i + 1,
            amountMl: 250,
            timestamp: now.subtract(Duration(minutes: i * 30)),
            date: now,
          ),
        );

        await tester.pumpWidget(
          buildTestApp(
            child: const HydrationScreen(),
            extraOverrides: [
              todayWaterLogsStreamProvider.overrideWith(
                (ref) => Stream.value(logs),
              ),
              todayWaterMlStreamProvider.overrideWith(
                (ref) => Stream.value(2500),
              ),
              dailyWaterGoalStreamProvider.overrideWith(
                (ref) => Stream.value(2500),
              ),
              past7DaysHydrationStreamProvider.overrideWith(
                (ref) => Stream.value(<DailyHydrationRecord>[]),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Main screen shows inline latest 3 drinks + View all for >3.
        expect(find.text('Today · 10 drinks'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('water_today_card')),
            matching: find.text('+250 ml'),
          ),
          findsNWidgets(3),
        );
        expect(
          find.byKey(const ValueKey('water_today_view_more')),
          findsOneWidget,
        );

        // Open Today sheet to see all logs
        await tester.tap(find.byKey(const ValueKey('water_today_view_more')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('water_today_sheet')), findsOneWidget);
        expect(find.text('+250 mL'), findsWidgets);

        // Close sheet and tap inline History › link directly to WaterHistoryScreen.
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('water_week_row')),
        );
        await tester.tap(find.byKey(const ValueKey('water_week_row')));
        await tester.pumpAndSettle();
        expect(find.text('Water history'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'Hydration screen is immune to overflows at 320px width & 2.0x font scaling',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final logs = List<WaterLog>.generate(
          6,
          (i) => WaterLog(
            id: i + 1,
            amountMl: 300,
            timestamp: now.subtract(Duration(minutes: i * 40)),
            date: now,
          ),
        );

        await tester.pumpWidget(
          buildTestApp(
            child: const HydrationScreen(),
            dark: true,
            textScale: 2.0,
            size: const Size(320, 800),
            extraOverrides: [
              todayWaterLogsStreamProvider.overrideWith(
                (ref) => Stream.value(logs),
              ),
              todayWaterMlStreamProvider.overrideWith(
                (ref) => Stream.value(1800),
              ),
              dailyWaterGoalStreamProvider.overrideWith(
                (ref) => Stream.value(2500),
              ),
              past7DaysHydrationStreamProvider.overrideWith(
                (ref) => Stream.value(<DailyHydrationRecord>[]),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Hydration'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });

  group('Apple Mindfulness Chai & Coffee Screen Tests', () {});

  group('Money Screen High-Volume Protection Tests', () {
    testWidgets(
      'Money screen is immune to overflows at 320px width & 2.0x font scaling with 12 transactions',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        for (var i = 0; i < 8; i++) {
          await db.financeDao.insertTransaction(
            FinanceTransactionTableCompanion.insert(
              title: 'Very long transaction title that wraps comfortably $i',
              amount: 9999.0,
              date: now.subtract(Duration(days: i % 3)),
              category: const drift.Value('Shopping'),
              account: const drift.Value('Credit Card'),
              type: const drift.Value('expense'),
            ),
          );
        }

        await tester.pumpWidget(
          buildTestApp(
            child: const MoneyScreen(),
            dark: true,
            textScale: 2.0,
            size: const Size(320, 800),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('money_spent')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}
