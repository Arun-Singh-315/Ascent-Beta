import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/habit_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/services/plan_collection_service.dart';
import 'package:ascent/core/services/routine_from_habit.dart';
import 'package:ascent/features/home/widgets/routine_suggestion_row.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Wednesday 9 Dec 2026, 10:00.
final _now = DateTime(2026, 12, 9, 10);

/// [title] on each of [weekdays] in each of the last [weeks] weeks, at 7 am.
List<TaskSample> _weekly(String title, List<int> weekdays, {int weeks = 4}) {
  final today = DateTime(_now.year, _now.month, _now.day);
  final start = today.subtract(const Duration(days: 28));
  return [
    for (var w = 0; w < weeks; w++)
      for (var d = 0; d < 7; d++)
        if (weekdays.contains(start.add(Duration(days: w * 7 + d)).weekday))
          () {
            final day = start.add(Duration(days: w * 7 + d));
            return TaskSample(
              title: title,
              day: day,
              at: DateTime(day.year, day.month, day.day, 7),
            );
          }(),
  ];
}

const _gym = RoutineSuggestion(
  title: 'Gym',
  weekdays: [1, 3],
  hour: 7,
  minute: 0,
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Learned phrases', () {
    test('twice or more, most frequent first, with the usual time', () {
      final phrases = learnedPhrases([
        ..._weekly('Gym', [1, 3]),
        TaskSample(title: 'Call mom', day: _now),
        TaskSample(title: 'call Mom', day: _now),
        TaskSample(title: 'Once only', day: _now),
      ], _now);
      expect(phrases.map((p) => p.text), ['Gym at 7 am', 'call Mom']);
    });

    test('older than 60 days is forgotten; at most four', () {
      final old = _now.subtract(const Duration(days: 61));
      expect(
        learnedPhrases([
          TaskSample(title: 'Old', day: old),
          TaskSample(title: 'Old', day: old),
        ], _now),
        isEmpty,
      );
      final many = [
        for (var i = 0; i < 6; i++) ...[
          TaskSample(title: 'T$i', day: _now),
          TaskSample(title: 'T$i', day: _now),
        ],
      ];
      expect(learnedPhrases(many, _now), hasLength(4));
    });
  });

  group('Routine suggestions', () {
    test('same weekdays in 3 of 4 weeks becomes a suggestion', () {
      final s = suggestRoutine(_weekly('Gym', [1, 3], weeks: 3), _now)!;
      expect(s.title, 'Gym');
      expect(s.weekdays, [1, 3]);
      expect(s.rule, 'custom_days');
      expect(s.daysLabel, 'on Mon and Wed');
      expect(s.timeLabel, '7 am');
    });

    test('two weeks is not a habit yet; routines and Not now are left out', () {
      expect(suggestRoutine(_weekly('Gym', [1], weeks: 2), _now), isNull);
      expect(
        suggestRoutine(_weekly('Gym', [1, 3]), _now, exclude: {'gym'}),
        isNull,
      );
    });

    test('every day and weekdays use the simple rules', () {
      expect(
        suggestRoutine(_weekly('Walk', [1, 2, 3, 4, 5, 6, 7]), _now)!.rule,
        'daily',
      );
      final w = suggestRoutine(_weekly('Standup', [1, 2, 3, 4, 5]), _now)!;
      expect(w.rule, 'weekdays');
      expect(w.daysLabel, 'on weekdays');
    });

    test('Not now hides a title for 30 days', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await dismissRoutineSuggestion(prefs, 'Gym', _now);
      expect(dismissedRoutineTitles(prefs, _now), {'gym'});
      expect(
        dismissedRoutineTitles(prefs, _now.add(const Duration(days: 31))),
        isEmpty,
      );
    });
  });

  group('Making the routine', () {
    test('first time is the next matching day', () {
      // Wednesday 10:00 is past 7 am, so next is Monday the 14th.
      expect(RoutineFromHabit.firstAt(_gym, _now), DateTime(2026, 12, 14, 7));
      expect(
        RoutineFromHabit.firstAt(_gym, DateTime(2026, 12, 9, 6)),
        DateTime(2026, 12, 9, 7),
      );
    });

    test('repeats only on its weekdays, and Undo removes it all', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final service = RoutineFromHabit(db, clock: () => _now);
      final receipt = await service.create(_gym);
      final plans = await db.select(db.planDefinitionTable).get();
      expect(plans.single.recurrenceRule, 'custom_days');
      final days = await db.select(db.planOccurrenceTable).get();
      expect(days, isNotEmpty);
      for (final o in days) {
        expect([1, 3], contains(DateTime.parse(o.eligibleLocalDate).weekday));
      }
      await service.undo(receipt);
      expect(await db.select(db.planCollectionTable).get(), isEmpty);
    });

    test('custom days need at least one valid weekday', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final at = DateTime(2026, 12, 14, 7);
      expect(
        () => PlanCollectionService(db, clock: () => _now).save(
          title: 'Gym',
          items: [
            PlanItemDraft(
              title: 'Gym',
              at: at,
              recurrence: 'custom_days',
              customDays: const [],
              endDate: at.add(const Duration(days: 30)),
            ),
          ],
          requestId: 'bad',
        ),
        throwsArgumentError,
      );
    });
  });

  for (final dark in [false, true]) {
    testWidgets('suggestion row fits 320 px at text 2.0, dark=$dark', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            routineSuggestionProvider.overrideWith((ref) async => _gym),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: c!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(child: RoutineSuggestionRow()),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('You do Gym on Mon and Wed, usually 7 am.'), findsOne);
      expect(find.text('Make it a routine'), findsOne);
      expect(find.text('Not now'), findsOne);
    });
  }
}
