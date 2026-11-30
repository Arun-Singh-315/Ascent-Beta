import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/core/streak/study_streak_provider.dart';
import 'package:ascent/features/today/things_hub_screen.dart';
import 'package:ascent/features/today/things_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _IdleTimer extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

class _NoStreak extends StudyStreakNotifier {
  @override
  StudyStreakStatus build() => StudyStreakCalculator().calculate(
    todaySeconds: 0,
    yesterdaySeconds: 0,
    priorStreakDays: 0,
    historicalLongestStreak: 0,
    historicalShortestStreak: 1,
    now: DateTime.now(),
  );
}

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

TodayActivityItem _row(
  int taskId,
  String title, {
  DateTime? planned,
  ActivityKind kind = ActivityKind.todo,
  int? minutes,
  TodayActivityStatus status = TodayActivityStatus.notStarted,
}) => TodayActivityItem(
  id: 'task_$taskId',
  title: title,
  sourceType: 'task',
  status: status,
  elapsedSecondsToday: 0,
  categoryTag: 'Task',
  linkedTaskId: taskId,
  plannedDate: planned,
  kind: kind,
  targetMinutes: minutes,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    List<TodayActivityItem> rows, {
    String? tab,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          timeTrackingProvider.overrideWith(_IdleTimer.new),
          studyStreakProvider.overrideWith(_NoStreak.new),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(rows)),
          upcomingThingsProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: ThingsHubScreen(initialTab: tab),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
  }

  DateTime at(int h, [int m = 0]) {
    final d = _day(0);
    return DateTime(d.year, d.month, d.day, h, m);
  }

  TodayActivityItem timed(
    int id,
    String title,
    DateTime when, {
    int? minutes,
    bool starred = false,
    bool reminder = false,
  }) => TodayActivityItem(
    id: 'task_$id',
    title: title,
    sourceType: 'task',
    status: TodayActivityStatus.notStarted,
    elapsedSecondsToday: 0,
    categoryTag: 'Task',
    linkedTaskId: id,
    plannedDate: _day(0),
    scheduledTime: when,
    kind: minutes == null ? ActivityKind.todo : ActivityKind.duration,
    targetMinutes: minutes,
    priority: starred ? 'high' : null,
    hasReminder: reminder,
  );

  List<TodayActivityItem> day() => [
    timed(1, 'Late lunch', at(23, 50)),
    timed(2, 'Gym', at(23, 40), minutes: 45, starred: true),
    timed(3, 'Call mom', at(23, 55), reminder: true),
    _row(4, 'Buy milk', planned: _day(0)),
  ];

  testWidgets('Up next leads with the earliest thing, shown once', (
    tester,
  ) async {
    await pump(tester, day());
    final card = find.byKey(const ValueKey('things_up_next'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Gym')),
      findsOneWidget,
    );
    // Its row moved up into the card, not repeated below.
    expect(find.text('Gym'), findsOneWidget);
    expect(find.byKey(const ValueKey('things_up_next_start')), findsOneWidget);
    expect(find.textContaining('Then: Late lunch'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('no Up next card for one or two things', (tester) async {
    await pump(tester, day().take(2).toList());
    expect(find.byKey(const ValueKey('things_up_next')), findsNothing);
    await unmount(tester);
  });

  Future<void> menu(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const ValueKey('things_view_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('no chip row; the View menu filters, one chip clears it', (
    tester,
  ) async {
    await pump(tester, day());
    expect(find.byKey(const ValueKey('things_filters')), findsNothing);
    await menu(tester, 'Only reminder');
    expect(find.text('Call mom'), findsOneWidget);
    expect(find.text('Buy milk'), findsNothing);
    // A filter hides Up next so the list is only what you asked for.
    expect(find.byKey(const ValueKey('things_up_next')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('things_filter_reminder')));
    await tester.pumpAndSettle();
    expect(find.text('Buy milk'), findsOneWidget);
    expect(find.byKey(const ValueKey('things_filters')), findsNothing);
    await unmount(tester);
  });

  testWidgets('timeline puts things on a rail with a Now line; it sticks', (
    tester,
  ) async {
    await pump(tester, day());
    await menu(tester, 'As a timeline');
    expect(find.byKey(const ValueKey('things_timeline')), findsOneWidget);
    expect(find.byKey(const ValueKey('things_timeline_now')), findsOneWidget);
    expect(find.textContaining('Any time today'), findsOneWidget);
    expect(prefs.getBool('things_today_timeline'), isTrue);
    await menu(tester, 'As a list');
    expect(find.byKey(const ValueKey('things_timeline')), findsNothing);
    await unmount(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('Up next and timeline fit 320 px at 2x (dark: $dark)', (
      tester,
    ) async {
      await prefs.setBool('things_today_timeline', true);
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            timeTrackingProvider.overrideWith(_IdleTimer.new),
            studyStreakProvider.overrideWith(_NoStreak.new),
            todayActivitiesProvider.overrideWith((ref) => Stream.value(day())),
            upcomingThingsProvider.overrideWith((ref) => Stream.value([])),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(2),
              ),
              child: const ThingsHubScreen(),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('things_up_next')), findsOneWidget);
      await unmount(tester);
    });
  }
}
