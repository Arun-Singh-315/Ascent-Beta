import 'dart:convert';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/focus/focus_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A timer we drive by hand: no ticking, records what the screen asks.
class _FakeTimer extends TimeTrackingNotifier {
  _FakeTimer(this.initial);
  final TimeTrackingState initial;
  String? startedTitle;
  int? startedTask;
  bool? finishedMarkDone;
  bool abandoned = false;

  @override
  TimeTrackingState build() => initial;

  void setElapsed(int s) => state = state.copyWith(elapsedSeconds: s);

  @override
  Future<void> switchToTask({
    required String title,
    int? taskId,
    String sourceType = 'task',
    int? categoryId,
    bool autoStart = true,
  }) async {
    startedTitle = title;
    startedTask = taskId;
    state = TimeTrackingState(
      activeSession: _session(title, taskId),
      isRunning: true,
    );
  }

  @override
  Future<void> pauseSession() async =>
      state = state.copyWith(isRunning: false, isPaused: true);

  @override
  Future<void> resumeSession() async =>
      state = state.copyWith(isRunning: true, isPaused: false);

  @override
  Future<void> finishSession({bool markDone = false}) async {
    finishedMarkDone = markDone;
    state = const TimeTrackingState();
  }

  @override
  Future<void> abandonSession() async {
    abandoned = true;
    state = const TimeTrackingState();
  }
}

TimeSession _session(String label, int? taskId) {
  final now = DateTime.now();
  return TimeSession(
    id: 7,
    label: label,
    activityType: 'study',
    categoryId: 1,
    linkedTaskId: taskId,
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

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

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
    await settle(tester);
    return timer;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('say what, or tap a thing from today, then Start', (
    tester,
  ) async {
    final now = DateTime.now();
    final id = await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Write the report',
        plannedDate: Value(DateTime(now.year, now.month, now.day)),
      ),
    );
    final timer = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('focus_start')));
    await tester.pump();
    expect(find.textContaining('Enter a task or tap Pick'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('focus_pick_task')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('focus_pick_$id')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('focus_start')));
    await settle(tester);
    expect(timer.startedTitle, 'Write the report');
    expect(timer.startedTask, id);
    expect(find.byKey(const ValueKey('focus_running')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Done: write what you did, mark it done, save to the log', (
    tester,
  ) async {
    await prefs.setInt('focus_length_v1', 0);
    final timer = await pump(
      tester,
      state: TimeTrackingState(
        activeSession: _session('Write the report', 3),
        isRunning: true,
        elapsedSeconds: 42 * 60,
      ),
    );
    expect(find.text('42:00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus_done')));
    await settle(tester);
    expect(find.byKey(const ValueKey('focus_finish')), findsOneWidget);
    expect(find.text('42 min on Write the report'), findsOneWidget);
    expect(timer.state.isPaused, isTrue, reason: 'time stops while deciding');

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('focus_note')),
        matching: find.byType(EditableText),
      ),
      'Finished the intro and charts',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('focus_save')));
    await tester.tap(find.byKey(const ValueKey('focus_save')));
    await settle(tester);
    expect(timer.finishedMarkDone, isTrue);
    final notes =
        jsonDecode(prefs.getString('focus_notes_v1')!) as Map<String, dynamic>;
    expect(notes['7'], 'Finished the intro and charts');
    expect(find.byKey(const ValueKey('focus_idle')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a set length ends in Time’s up; Keep going resumes', (
    tester,
  ) async {
    await prefs.setInt('focus_length_v1', 25);
    final timer = await pump(
      tester,
      state: TimeTrackingState(
        activeSession: _session('Read', null),
        isRunning: true,
        elapsedSeconds: 10 * 60,
      ),
    );
    expect(find.text('15:00'), findsOneWidget, reason: 'counts down');
    timer.setElapsed(25 * 60);
    await settle(tester);
    expect(find.textContaining('Time’s up'), findsOneWidget);
    expect(find.byKey(const ValueKey('focus_mark_done')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('focus_keep_going')));
    await settle(tester);
    expect(timer.state.isRunning, isTrue);
    expect(find.byKey(const ValueKey('focus_running')), findsOneWidget);
    // Past the limit it now counts up instead of stopping again.
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('elapsed'), findsOneWidget);
    await unmount(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at 2x (dark $dark)', (tester) async {
      await pump(tester, size: const Size(320, 700), scale: 2, dark: dark);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  testWidgets('running fits a small phone', (tester) async {
    await prefs.setInt('focus_length_v1', 0);
    await pump(
      tester,
      size: const Size(360, 640),
      state: TimeTrackingState(
        activeSession: _session('A long title for a focus session here', 1),
        isRunning: true,
        elapsedSeconds: 3725,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('1:02:05'), findsOneWidget);
    await unmount(tester);
  });
}
