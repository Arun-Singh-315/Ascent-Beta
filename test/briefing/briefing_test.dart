import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/services/voice_input.dart';
import 'package:ascent/core/services/voice_output.dart';
import 'package:ascent/features/briefing/briefing_screen.dart';
import 'package:ascent/features/briefing/briefing_script.dart';
import 'package:ascent/features/home/model/home_day.dart';
import 'package:ascent/features/home/model/home_day_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 11, 30, 10);

TodayActivityItem _item(String id, {bool done = false, DateTime? at}) =>
    TodayActivityItem(
      id: id,
      title: id,
      sourceType: 'task',
      status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      categoryTag: 'general',
      plannedDate: DateTime(2026, 11, 30),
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
      waterGoalMl: 2000,
      focusMinutes: 45,
      focusGoalMinutes: 60,
    );

class _FakeVoice implements VoiceOutput {
  final spoken = <String>[];
  bool stopped = false;
  @override
  Future<bool> speak(String text) async {
    spoken.add(text);
    return true;
  }

  @override
  Future<void> stop() async => stopped = true;
}

class _FakeEars implements VoiceInput {
  bool listening = false;
  @override
  Future<bool> start({
    required void Function(String words) onText,
    required void Function() onDone,
  }) async {
    listening = true;
    onText('what is next');
    return true;
  }

  @override
  Future<void> stop() async => listening = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('script', () {
    test('greets by first name, counts, says what is next', () {
      final lines = composeBriefing(
        day: _day(
          done: 1,
          open: 1,
          water: 500,
          nextAt: _now.add(const Duration(minutes: 30)),
        ),
        name: 'arun singh',
        assistant: 'Riya',
      );
      expect(lines.first, startsWith('Good morning, arun.'));
      expect(lines, contains('2 things left today, 1 done.'));
      expect(lines, contains('Next, Standup in 30 minutes.'));
      expect(lines, contains('Water: 0.5 litres of 2 litres.'));
      expect(lines, contains('You’ve focused for 45 minutes today.'));
      expect(lines.last, contains('ask me anything'));
    });

    test('an empty day is wide open; no water says so kindly', () {
      final lines = composeBriefing(day: _day(), name: '', assistant: 'Riya');
      expect(lines.first, startsWith('Good morning. It’s'));
      expect(lines, contains('Your day is wide open. Nothing is planned yet.'));
      expect(
        lines,
        contains('No water logged yet. A glass now is a good start.'),
      );
    });
  });

  group('screen', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<(_FakeVoice, _FakeEars)> pump(
      WidgetTester tester, {
      Size size = const Size(390, 844),
      double scale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final voice = _FakeVoice();
      final ears = _FakeEars();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            homeDayProvider.overrideWithValue(_day(done: 1, open: 2)),
            userProfileStreamProvider.overrideWith((ref) => Stream.value(null)),
            voiceOutputProvider.overrideWithValue(voice),
            voiceInputProvider.overrideWithValue(ears),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const BriefingScreen(),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      return (voice, ears);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('speaks the day line by line with captions', (tester) async {
      final (voice, _) = await pump(tester);
      expect(voice.spoken.length, greaterThan(3));
      expect(voice.spoken.first, startsWith('Good morning.'));
      expect(find.textContaining('ask me anything'), findsOneWidget);
      expect(find.byKey(const ValueKey('briefing_core')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('mute is remembered; the mic listens and shows words', (
      tester,
    ) async {
      final (voice, ears) = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('briefing_mute')));
      await tester.pump();
      expect(prefs.getBool('briefing_muted_v1'), isTrue);
      expect(voice.stopped, isTrue);

      await tester.tap(find.byKey(const ValueKey('briefing_mic')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(ears.listening, isTrue);
      expect(find.text('“what is next”'), findsOneWidget);
      expect(find.text('Listening'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('fits 320 px at text scale 2', (tester) async {
      await pump(tester, size: const Size(320, 640), scale: 2);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}
