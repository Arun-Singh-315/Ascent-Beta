import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/focus/focus_rounds.dart';
import 'package:ascent/features/focus/focus_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A timer we drive by hand: no database, no ticking.
class _FakeTimer extends TimeTrackingNotifier {
  _FakeTimer(this.initial);
  final TimeTrackingState initial;
  int pauses = 0;

  @override
  TimeTrackingState build() => initial;

  void setElapsed(int s) => state = state.copyWith(elapsedSeconds: s);

  @override
  Future<void> pauseSession() async {
    pauses++;
    state = state.copyWith(isRunning: false, isPaused: true);
  }

  @override
  Future<void> resumeSession() async {
    state = state.copyWith(isRunning: true, isPaused: false);
  }
}

TimeSession _session() {
  final now = DateTime.now();
  return TimeSession(
    id: 1,
    label: 'Write the report',
    activityType: 'study',
    categoryId: 1,
    startedAt: now,
    pausedIntervals: '[]',
    status: 'running',
    durationSeconds: 0,
    activityRefType: 'task',
    createdAt: now,
  );
}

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

  Future<_FakeTimer> pump(
    WidgetTester tester, {
    TimeTrackingState state = const TimeTrackingState(),
    Size size = const Size(390, 900),
    double scale = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final timer = _FakeTimer(state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          timeTrackingProvider.overrideWith(() => timer),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const FocusScreen(),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    return timer;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('pick a pace: the clock shows the round and it is kept', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.byKey(const ValueKey('focus_week')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_mode_deep')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('50:00'), findsOneWidget);
    expect(find.text('50 min · 10 min break'), findsOneWidget);
    expect(prefs.getString('focus_mode_v1'), 'deep');
    await unmount(tester);
  });

  testWidgets('a round counts down, then pauses into a breathing break', (
    tester,
  ) async {
    final timer = await pump(
      tester,
      state: TimeTrackingState(
        activeSession: _session(),
        isRunning: true,
        elapsedSeconds: 60,
      ),
    );
    expect(find.byKey(const ValueKey('focus_round_dots')), findsOneWidget);
    expect(find.text('25:00'), findsOneWidget);

    timer.setElapsed(60 + 10 * 60);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('15:00'), findsOneWidget);

    timer.setElapsed(60 + 25 * 60);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(timer.pauses, 1);
    expect(find.byKey(const ValueKey('focus_break')), findsOneWidget);
    expect(find.text('Skip break'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('focus_next_round')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const ValueKey('focus_break')), findsNothing);
    expect(timer.state.isRunning, isTrue);
    expect(find.text('25:00'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('one screen on a phone: nothing scrolls, all on screen', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 760));
    expect(find.byType(Scrollable), findsNothing);
    final height = tester.view.physicalSize.height;
    for (final key in ['focus_start', 'focus_week', 'focus_mode_deep']) {
      final r = tester.getRect(find.byKey(ValueKey(key)));
      expect(r.bottom, lessThanOrEqualTo(height), reason: key);
    }
    expect(find.byKey(const ValueKey('focus_music')), findsOneWidget);
    await unmount(tester);
  });

  for (final (w, h, sc) in [(360.0, 640.0, 1.0), (390.0, 844.0, 1.3)]) {
    testWidgets('fits ${w.round()}x${h.round()} at ${sc}x', (tester) async {
      await pump(tester, size: Size(w, h), scale: sc);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('Focus fits 320 px at 2x (dark $dark)', (tester) async {
      await pump(tester, size: const Size(320, 700), scale: 2, dark: dark);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  test('modes: Open has no rounds; others have a break', () {
    expect(FocusMode.open.rounds, isFalse);
    expect(FocusMode.pomodoro.minutes, 25);
    expect(FocusMode.pomodoro.breakMinutes, 5);
  });
}
