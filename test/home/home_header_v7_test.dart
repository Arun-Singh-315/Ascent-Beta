import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/model/home_day_provider.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/features/home/v7/home_airy.dart';
import 'package:ascent/features/home/v7/home_header_v7.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 11, 28, 10);

TodayActivityItem _item(String id, {bool done = false, DateTime? at}) =>
    TodayActivityItem(
      id: id,
      title: id,
      sourceType: 'task',
      status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      categoryTag: 'general',
      plannedDate: DateTime(2026, 11, 28),
      scheduledTime: at,
    );

HomeDay _day({int done = 0, int open = 0, int water = 0, DateTime? nextAt}) =>
    buildHomeDay(
      now: _now,
      activities: [
        for (var i = 0; i < done; i++) _item('Done $i', done: true),
        for (var i = 0; i < open; i++) _item('Open $i'),
        if (nextAt != null) _item('Standup', at: nextAt),
      ],
      reminders: const [],
      hasLiveSession: false,
      waterMl: water,
      waterGoalMl: 2500,
      focusMinutes: 0,
      focusGoalMinutes: 60,
    );

class _IdleTracking extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

class _PausedTracking extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => TimeTrackingState(
    activeSession: TimeSession(
      id: 1,
      label: 'Study',
      activityType: 'focus',
      categoryId: 1,
      startedAt: _now,
      pausedIntervals: '[]',
      status: 'paused',
      durationSeconds: 8,
      activityRefType: 'none',
      createdAt: _now,
    ),
    elapsedSeconds: 8,
    isPaused: true,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required HomeDay day,
  bool dark = false,
  TimeTrackingNotifier Function() tracking = _IdleTracking.new,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        homeDayProvider.overrideWithValue(day),
        homeMinuteProvider.overrideWith((ref) => Stream.value(_now)),
        timeTrackingProvider.overrideWith(tracking),
      ],
      child: MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('masthead: the date, then a quiet hello over the name', (
    tester,
  ) async {
    await _pump(
      tester,
      const HomeMasthead(name: 'arun'),
      day: _day(done: 3, open: 2),
    );
    final text = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .join('\n');
    // A line that turns by itself (the hello first) over the name.
    expect(find.byKey(const ValueKey('home_header_lines')), findsOneWidget);
    expect(find.text('Good morning'), findsOneWidget);
    expect(find.text('Arun'), findsOneWidget);
    final hello = tester.getTopLeft(find.text('Good morning')).dy;
    expect(hello, lessThan(tester.getTopLeft(find.text('Arun')).dy));
    expect(text, isNot(contains('%')));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'top numbers: things, water and spent; empty ones say how to start',
    (tester) async {
      await _pump(
        tester,
        const HomeRingCards(),
        day: _day(done: 3, open: 2, water: 900),
        dark: true,
      );
      expect(find.byKey(const ValueKey('home_ring_0')), findsOneWidget);
      expect(find.text('Things'), findsOneWidget);
      expect(find.text('Water'), findsOneWidget);
      // With Money on, the third number is this month's spending.
      expect(find.text('spent'), findsOneWidget);
      final texts = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((r) => r.text.toPlainText())
          .toList();
      expect(texts, contains('3/5'));
      expect(texts, contains('0.9 L'));
      // Nothing spent yet says how to start instead of a dash or ₹0.
      expect(texts, contains('Log spending'));
      expect(texts.any((t) => t.startsWith('0 min')), isFalse);
    },
  );

  testWidgets('app row shows only the features you have on', (tester) async {
    SharedPreferences.setMockInitialValues({
      unlockedFeaturesKey: ['things', 'mind', 'care'],
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(const [])),
          todayMedicineLogsStreamProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(2000)),
          dailyWaterGoalStreamProvider.overrideWith(
            (ref) => Stream.value(2000),
          ),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: const Scaffold(body: HomeAppRow()),
        ),
      ),
    );
    for (final id in ['things', 'medicine', 'water', 'mind']) {
      expect(find.byKey(ValueKey('home_app_$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('home_app_money')), findsNothing);
    expect(find.byKey(const ValueKey('home_app_focus')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('every app fits or scrolls at 320 px, text scale 2', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(const [])),
          todayMedicineLogsStreamProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(2000)),
          dailyWaterGoalStreamProvider.overrideWith(
            (ref) => Stream.value(2000),
          ),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(body: Column(children: [HomeAppRow()])),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('home_app_vault')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('compact bar shows progress and switches tabs', (tester) async {
    int? tapped;
    await _pump(
      tester,
      HomeCompactBar(
        tabs: const ['Now', 'Things', 'Thoughts', 'Life'],
        current: 1,
        onTab: (i) => tapped = i,
      ),
      day: _day(done: 1, open: 3),
    );
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('1 of 4'), findsOneWidget);
    await tester.tap(find.text('Life'));
    expect(tapped, 3);
  });

  testWidgets('live pill counts down to the next thing within 3 hours', (
    tester,
  ) async {
    await _pump(
      tester,
      const HomeLivePill(),
      day: _day(nextAt: _now.add(const Duration(minutes: 42))),
    );
    expect(find.byKey(const ValueKey('home_live_pill')), findsOneWidget);
    expect(find.text('in 42 min'), findsOneWidget);
  });

  testWidgets('live pill hides while a session runs (live bar shows it)', (
    tester,
  ) async {
    await _pump(
      tester,
      const HomeLivePill(),
      day: _day(nextAt: _now.add(const Duration(minutes: 42))),
      tracking: _PausedTracking.new,
    );
    expect(find.byKey(const ValueKey('home_live_pill')), findsNothing);
  });

  testWidgets('live pill stays hidden when nothing is close', (tester) async {
    await _pump(
      tester,
      const HomeLivePill(),
      day: _day(nextAt: _now.add(const Duration(hours: 5))),
    );
    expect(find.byKey(const ValueKey('home_live_pill')), findsNothing);
  });

  testWidgets('header survives 320 px at text scale 2', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(
      tester,
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 1400),
          textScaler: TextScaler.linear(2),
        ),
        child: const Column(
          children: [
            HomeMasthead(name: 'Arun'),
            HomeRingCards(),
          ],
        ),
      ),
      day: _day(done: 3, open: 2, water: 900),
    );
    expect(tester.takeException(), isNull);
  });
}
