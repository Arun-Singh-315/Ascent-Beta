import 'package:ascent/features/money/money_leaving.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/promises/promise_providers.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/streak/study_streak_provider.dart';
import 'package:ascent/features/home/model/home_day.dart' show DayPeriod;
import 'package:ascent/features/home/v7/home_life_v7.dart';
import 'package:ascent/features/medicine/care_forms.dart';
import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllUnlocked extends UnlockedFeaturesNotifier {
  @override
  Set<AscentFeature> build() => AscentFeature.values.toSet();
}

class _Streak extends StudyStreakNotifier {
  @override
  StudyStreakStatus build() => StudyStreakCalculator().calculate(
    todaySeconds: 2700,
    yesterdaySeconds: 0,
    priorStreakDays: 0,
    historicalLongestStreak: 0,
    historicalShortestStreak: 0,
    now: DateTime(2026, 11, 28, 14),
  );
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    int waterMl = 1800,
    double spentToday = 350,
    double spentMonth = 4200,
    bool dark = false,
    double scale = 1,
    List<Medicine> meds = const [],
    List<MedicineLog> doses = const [],
    List<Leaving> leaving = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          leavingNowProvider.overrideWithValue(leaving),
          unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
          studyStreakProvider.overrideWith(_Streak.new),
          todayWaterMlStreamProvider.overrideWith(
            (ref) => Stream.value(waterMl),
          ),
          dailyWaterGoalStreamProvider.overrideWith(
            (ref) => Stream.value(2500),
          ),
          todayWaterLogsStreamProvider.overrideWith(
            (ref) => Stream.value([
              WaterLog(
                id: 1,
                amountMl: 250,
                timestamp: DateTime(now.year, now.month, now.day, 9),
                date: DateTime(now.year, now.month, now.day),
              ),
            ]),
          ),
          todayMedicineLogsStreamProvider.overrideWith(
            (ref) => Stream.value(doses),
          ),
          activeMedicinesStreamProvider.overrideWith(
            (ref) => Stream.value(meds),
          ),
          homeLifeSessionsProvider.overrideWith(
            (ref) => Stream.value(const <TimeSession>[]),
          ),
          todaySpendingStreamProvider.overrideWith(
            (ref) => Stream.value(spentToday),
          ),
          currentMonthSpendingStreamProvider.overrideWith(
            (ref) => Stream.value(spentMonth),
          ),
          overallBudgetStreamProvider.overrideWith((ref) => Stream.value(null)),
          carePlansProvider.overrideWith(
            (ref) => Stream.value(const <CarePlan>[]),
          ),
          recentTransactionsStreamProvider.overrideWith(
            (ref) => Stream.value(const <FinanceTransaction>[]),
          ),
          homePromisesProvider.overrideWithValue(
            const AsyncValue<List<PromiseView>>.data([]),
          ),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 1600),
              textScaler: TextScaler.linear(scale),
            ),
            child: const Scaffold(
              body: SingleChildScrollView(child: HomeLifeSection()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('unburied Daily Pulse bento + all suite cards visible on Home', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('home_daily_pulse')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_period_hint')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_water')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_water_action')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_focus')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_focus_action')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_money')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_money_action')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_care')), findsOneWidget);
    expect(find.byKey(const ValueKey('pulse_care_action')), findsNothing);
    expect(find.byKey(const ValueKey('home_care_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_nourish_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_work_card')), findsOneWidget);
    // Every pillar stays visible directly without hidden segmented tabs.
    expect(find.byKey(const ValueKey('home_life_medicine')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_life_water')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_life_nourish')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_life_focus')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_life_money')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each card shows its action without opening it', (tester) async {
    await pump(tester, dark: true);
    expect(find.byKey(const ValueKey('home_bento_water_add')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home_bento_water_add_500')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home_bento_focus_start')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home_bento_money_add')), findsOneWidget);
  });

  testWidgets('no water yet: a centred start, never 0', (tester) async {
    await pump(tester, waterMl: 0);
    expect(find.byKey(const ValueKey('home_water_empty')), findsOneWidget);
    expect(find.text('Start with a glass'), findsOneWidget);
    final texts = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .toList();
    expect(
      texts.where((t) => t.startsWith('0/') || t.startsWith('0 ')),
      isEmpty,
    );
  });

  testWidgets('money: month first, a quiet line when today is empty', (
    tester,
  ) async {
    await pump(tester, spentToday: 0);
    expect(find.text('Nothing spent today'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_money_empty')), findsNothing);
    expect(find.byKey(const ValueKey('home_bento_money_add')), findsOneWidget);
  });

  testWidgets('money: nothing this month is one compact line, no big –', (
    tester,
  ) async {
    await pump(tester, spentToday: 0, spentMonth: 0);
    expect(find.byKey(const ValueKey('home_money_empty')), findsOneWidget);
    expect(find.text('Nothing spent this month'), findsOneWidget);
    final texts = tester
        .widgetList<RichText>(
          find.descendant(
            of: find.byKey(const ValueKey('home_life_money')),
            matching: find.byType(RichText),
          ),
        )
        .map((r) => r.text.toPlainText());
    expect(texts.where((t) => t.startsWith('–')), isEmpty);
  });

  testWidgets('money: what leaves next, red when it is close', (tester) async {
    final now = DateTime.now();
    await pump(
      tester,
      leaving: [
        Leaving(
          key: 'netflix',
          name: 'Netflix',
          on: DateTime(now.year, now.month, now.day + 1),
          kind: LeaveKind.subscription,
          amountMinor: 79900,
        ),
        Leaving(
          key: 'spotify',
          name: 'Spotify',
          on: DateTime(now.year, now.month, now.day + 5),
          kind: LeaveKind.subscription,
          amountMinor: 11900,
        ),
      ],
    );
    expect(find.byKey(const ValueKey('home_money_leaving')), findsOneWidget);
    expect(find.text('Leaving soon'), findsOneWidget);
    expect(find.textContaining('Netflix'), findsOneWidget);
    expect(find.textContaining('Tomorrow'), findsOneWidget);
    expect(find.textContaining('in 30 days'), findsOneWidget);
  });

  testWidgets('money: nothing leaving, no line', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('home_money_leaving')), findsNothing);
  });

  testWidgets('Life holds no promise; that has its own section', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('home_life_promise')), findsNothing);
    expect(find.byKey(const ValueKey('promise_make')), findsNothing);
  });

  testWidgets('no overflow at 320 px and text scale 2', (tester) async {
    tester.view.physicalSize = const Size(320, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, scale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('medicine: one line per moment, one Take for what is due', (
    tester,
  ) async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final nowSlot = '${two(now.hour)}:${two(now.minute)}';
    Medicine med(int id, String name) => Medicine(
      id: id,
      name: name,
      purpose: '',
      dosage: '',
      scheduledTimes: '[]',
      durationDays: 0,
      startDate: now,
      instructions: '',
      type: 'tablet',
      isActive: true,
      unitsPerDose: 1,
      system: 'allopathy',
      everyDays: 1,
      createdAt: now,
    );
    var logId = 0;
    MedicineLog dose(int medId, String slot, {bool taken = false}) =>
        MedicineLog(
          id: ++logId,
          medicineId: medId,
          dateStr: '',
          timeSlot: slot,
          isTaken: taken,
          createdAt: now,
        );
    await pump(
      tester,
      meds: [med(1, 'Vitamin D3'), med(2, 'Aspirin'), med(3, 'Statin')],
      doses: [
        dose(1, '00:00', taken: true),
        dose(2, nowSlot),
        dose(3, nowSlot),
      ],
    );
    expect(find.byKey(ValueKey('home_medicine_moment_$nowSlot')), findsOne);
    expect(find.text('Aspirin · Statin'), findsOneWidget);
    expect(find.byKey(ValueKey('home_medicine_take_$nowSlot')), findsOne);
    // The taken moment has no button, and the count is by moments.
    expect(
      find.byKey(const ValueKey('home_medicine_take_00:00')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home_life_medicine')),
        matching: find.text('1/2'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pulse_care_action')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('adaptive panel ordering responds to period and due doses', () {
    expect(homeLifePanelOrder(DayPeriod.morning).first, HomeLifePanelKind.care);
    expect(
      homeLifePanelOrder(DayPeriod.afternoon).first,
      HomeLifePanelKind.focus,
    );
    expect(
      homeLifePanelOrder(DayPeriod.afternoon, careDue: true).first,
      HomeLifePanelKind.care,
    );
    expect(homeLifePanelOrder(DayPeriod.evening).take(2).toList(), [
      HomeLifePanelKind.care,
      HomeLifePanelKind.money,
    ]);
    expect(homeLifePeriodHint(DayPeriod.morning), 'Morning focus');
    expect(homeLifePeriodHint(DayPeriod.afternoon), 'Midday rhythm');
    expect(homeLifePeriodHint(DayPeriod.evening), 'Evening wrap');
    expect(homeLifePeriodHint(DayPeriod.night), 'Wind down');
  });
}
