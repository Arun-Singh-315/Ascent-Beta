import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/finance/fin_providers.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/model/home_day_provider.dart';
import 'package:ascent/features/home/v7/home_glass_header.dart';
import 'package:ascent/features/money/money_leaving.dart';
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
  final fixedNow = DateTime(2026, 12, 27, 15, 0);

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

  FinanceTransaction sampleTx(
    int id,
    String title,
    double amount,
    int minsAgo,
  ) {
    final at = fixedNow.subtract(Duration(minutes: minsAgo));
    return FinanceTransaction(
      id: id,
      uuid: 'tx-$id',
      title: title,
      amount: amount,
      amountMinor: (amount * 100).round(),
      currency: 'INR',
      type: 'expense',
      category: 'Food',
      account: 'Primary',
      date: at,
      origin: 'auto',
      userEdited: true,
      isRecurring: false,
      createdAt: at,
      updatedAt: at,
    );
  }

  Widget wrap(
    Widget child, {
    bool dark = false,
    double scale = 1.0,
    List<FinanceTransaction> txns = const [],
    List<Reminder> reminders = const [],
    int waterMl = 1800,
    double todaySpent = 320,
  }) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPreferencesProvider.overrideWithValue(prefs),
      homeMinuteProvider.overrideWith((ref) => Stream.value(fixedNow)),
      unlockedFeaturesProvider.overrideWith(
        () => _FixedFeatures({
          AscentFeature.things,
          AscentFeature.care,
          AscentFeature.nourish,
          AscentFeature.money,
          AscentFeature.mind,
        }),
      ),
      todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(waterMl)),
      dailyWaterGoalStreamProvider.overrideWith((ref) => Stream.value(2000)),
      todaySpendingStreamProvider.overrideWith(
        (ref) => Stream.value(todaySpent),
      ),
      todayMedicineLogsStreamProvider.overrideWith(
        (ref) => Stream.value(const []),
      ),
      allMedicinesStreamProvider.overrideWith((ref) => Stream.value(const [])),
      recentTransactionsStreamProvider.overrideWith(
        (ref) => Stream.value(txns),
      ),
      finReviewItemsProvider.overrideWith((ref) => Stream.value(const [])),
      leavingNowProvider.overrideWithValue(const []),
      homeVisibleRemindersProvider.overrideWithValue(reminders),
      recentThoughtsStreamProvider.overrideWith(
        (ref) => Stream.value(const []),
      ),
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
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('pairs cards side-by-side and clears Money to stats window', (
    t,
  ) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final overdue = Reminder(
      id: 1,
      title: 'Submit tax form',
      scheduledAt: fixedNow.subtract(const Duration(minutes: 40)),
      alarmEnabled: false,
      alertSyncPending: false,
      isActive: true,
      createdAt: fixedNow.subtract(const Duration(days: 1)),
    );
    await t.pumpWidget(
      wrap(
        const HomeGlassHeader(fullBleed: false),
        txns: [
          sampleTx(1, 'Swiggy', 320, 12),
          sampleTx(2, 'Blue Tokai', 280, 90),
          sampleTx(3, 'Zomato', 540, 200),
        ],
        reminders: [overdue],
        waterMl: 200,
        todaySpent: 600,
      ),
    );
    await t.pump(const Duration(milliseconds: 250));

    // Urgent and Money are paired side-by-side (same Y top coordinate!).
    final urgentTop = t.getTopLeft(
      find.byKey(const ValueKey('home_header_section_urgent')),
    );
    final moneyTop = t.getTopLeft(
      find.byKey(const ValueKey('home_header_section_money')),
    );
    expect(urgentTop.dy, equals(moneyTop.dy));
    expect(moneyTop.dx, greaterThan(urgentTop.dx));

    // Filter to Money expands to show all 3 recent transactions.
    await t.tap(find.byKey(const ValueKey('home_header_filter_money')));
    await t.pumpAndSettle();
    expect(find.text('Swiggy'), findsOneWidget);
    expect(find.text('Blue Tokai'), findsOneWidget);
    expect(find.text('Zomato'), findsOneWidget);

    // Go back to All and clear Urgent, Money, and Care using their × buttons.
    await t.tap(find.byKey(const ValueKey('home_header_filter_all')));
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(
        const ValueKey('home_header_clear_home_header_section_urgent'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(const ValueKey('home_header_clear_home_header_section_money')),
    );
    await t.pumpAndSettle();
    await t.tap(
      find.byKey(
        const ValueKey('home_header_clear_home_header_section_nourish'),
      ),
    );
    await t.pumpAndSettle();

    // Compact fallback Stats window appears with Today spend & Show updates!
    expect(
      find.byKey(const ValueKey('home_header_empty_state')),
      findsOneWidget,
    );
    expect(find.text('ALL CAUGHT UP'), findsOneWidget);
    expect(find.text('₹600'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_header_restore')), findsOneWidget);

    // Restore brings updates right back.
    await t.tap(find.byKey(const ValueKey('home_header_restore')));
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('home_header_section_money')),
      findsOneWidget,
    );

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
        wrap(
          const HomeGlassHeader(fullBleed: false),
          dark: dark,
          scale: 2.0,
          txns: [sampleTx(1, 'Swiggy Instamart', 320, 12)],
          waterMl: 200,
        ),
      );
      await t.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey('home_quick_voice_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('home_quick_capture_bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('home_quick_checkin_btn')),
        findsOneWidget,
      );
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
