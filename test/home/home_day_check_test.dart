import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/buddy/day_state.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/widgets/home_now_card.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Idle extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Future<void> pump(
    WidgetTester t,
    DayPicture day, {
    bool dark = false,
    double width = 390,
    double scale = 1,
    bool medicine = false,
  }) async {
    t.view.physicalSize = Size(width, 900);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          timeTrackingProvider.overrideWith(_Idle.new),
          todayActivitiesProvider.overrideWith(
            (ref) => Stream.value([
              if (medicine)
                TodayActivityItem(
                  id: 'med',
                  title: 'Vitamin D',
                  categoryTag: 'Medicine',
                  status: TodayActivityStatus.notStarted,
                  elapsedSecondsToday: 0,
                  sourceType: 'medicine',
                  scheduledTime: now.subtract(const Duration(minutes: 5)),
                  plannedDate: today,
                ),
            ]),
          ),
          homeVisibleRemindersProvider.overrideWith((ref) => const []),
          userProfileStreamProvider.overrideWith((ref) => Stream.value(null)),
          buddyNowPlanProvider.overrideWith((ref) => null),
          dayPictureProvider.overrideWith((ref) => Stream.value(day)),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(child: HomeNowCard()),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  /// Closes the database streams inside the test.
  Future<void> unmount(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  DayStateRow state(DateTime day, DayKind kind) => DayStateRow(
    id: 'x',
    day: day,
    kind: kind.name,
    moved: '{"tasks":{"1":"2030-01-01T08:00:00"}}',
    createdAt: day,
    updatedAt: day,
  );

  final slipped = DayPicture(
    day: today,
    tasks: [
      for (var i = 1; i <= 3; i++)
        PulseTask(
          id: i,
          title: 'Thing $i',
          at: now.subtract(Duration(hours: 5 - i)),
        ),
    ],
  );

  for (final (dark, width, scale) in [
    (false, 390.0, 1.0),
    (true, 320.0, 2.0),
  ]) {
    testWidgets('a slipped day asks, at $width px × $scale', (t) async {
      await pump(t, slipped, dark: dark, width: width, scale: scale);
      expect(find.text('Replan from now'), findsOneWidget);
      expect(find.textContaining('Plan reminders are paused'), findsOneWidget);
      await t.tap(find.text('Not today'));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Down with fever'), findsOneWidget);
      expect(find.text('I’m on it, keep my plan'), findsOneWidget);
      expect(t.takeException(), isNull);
      await unmount(t);
    });
  }

  for (final (dark, width, scale) in [
    (false, 390.0, 1.0),
    (true, 320.0, 2.0),
  ]) {
    testWidgets('due medicine stays first, with the question under it, at '
        '$width px × $scale', (t) async {
      await pump(
        t,
        slipped,
        dark: dark,
        width: width,
        scale: scale,
        medicine: true,
      );
      final ask = find.byKey(const ValueKey('home_day_check'));
      expect(ask, findsOneWidget);
      expect(
        t.getTopLeft(find.text('Vitamin D')).dy,
        lessThan(t.getTopLeft(ask).dy),
      );
      expect(
        find.descendant(of: ask, matching: find.text('Replan from now')),
        findsOneWidget,
      );
      await t.tap(find.text('Not today'));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Down with fever'), findsOneWidget);
      expect(t.takeException(), isNull);
      await unmount(t);
    });
  }

  testWidgets('medicine alone on a normal day asks nothing', (t) async {
    await pump(t, DayPicture(day: today), medicine: true);
    expect(find.text('Vitamin D'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_day_check')), findsNothing);
    await unmount(t);
  });

  testWidgets('a sick day wishes them well', (t) async {
    await pump(t, DayPicture(day: today, state: state(today, DayKind.fever)));
    expect(find.text('Get well soon'), findsOneWidget);
    expect(find.text('Down with fever · 1 moved to tomorrow'), findsOneWidget);
    expect(find.text('I feel better'), findsOneWidget);
    await unmount(t);
  });

  testWidgets('a normal day is left alone', (t) async {
    await pump(t, DayPicture(day: today));
    expect(find.text('Plan your day'), findsOneWidget);
    expect(find.text('Not today'), findsNothing);
    await unmount(t);
  });
}
