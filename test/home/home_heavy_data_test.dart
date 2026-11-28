import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/core/streak/study_streak_provider.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/home/home_screen.dart';
import 'package:ascent/features/home/v7/home_thoughts_v7.dart';
import 'package:ascent/features/home/widgets/home_weather.dart';
import 'package:ascent/features/plans/planning_providers.dart';
import 'package:ascent/core/services/plan_collection_service.dart';

class _FakeTimeTrackingNotifier extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

class _FakeStudyStreakNotifier extends StudyStreakNotifier {
  @override
  StudyStreakStatus build() => StudyStreakCalculator().calculate(
    todaySeconds: 2700, // 45 min focus
    yesterdaySeconds: 2400,
    priorStreakDays: 14,
    historicalLongestStreak: 21,
    historicalShortestStreak: 1,
    now: DateTime(2026, 11, 15, 14, 0),
  );
}

final _testProfile = UserProfile(
  id: 1,
  name: 'Arunachalam Venkataraman',
  targetRole: 'Staff Software Engineer',
  targetCompanies: '["Google"]',
  weeklyHoursAvailable: 20,
  preferredStudyWindow: 'morning',
  skillSelfRatings: '{}',
  dateOfBirth: DateTime(1998, 6, 15),
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime.now(),
  onboardingComplete: true,
  interviewDate: null,
  lastOpenedAt: null,
);

const _long =
    'Prepare the quarterly business review deck with all regional numbers and the hiring plan';

DateTime _t(int h, [int m = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, h, m);
}

final _heavyActivities = <TodayActivityItem>[
  for (var i = 0; i < 15; i++)
    TodayActivityItem(
      id: 'od_$i',
      title: i.isEven ? _long : 'Overdue thing number $i',
      sourceType: 'task',
      categoryTag: 'Work and very long category name',
      status: TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      kind: ActivityKind.todo,
      isOverdue: true,
      linkedTaskId: 1000 + i,
      plannedDate: DateTime.now().subtract(Duration(days: 1 + i)),
      scheduledTime: DateTime.now().subtract(Duration(days: 1 + i)),
    ),
  for (var i = 0; i < 120; i++)
    TodayActivityItem(
      id: 'td_$i',
      title: i % 3 == 0
          ? '$_long ($i)'
          : 'Thing $i with a moderately long title',
      sourceType: 'task',
      categoryTag: 'Study',
      status: i % 4 == 0
          ? TodayActivityStatus.done
          : TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      kind: i % 5 == 0 ? ActivityKind.duration : ActivityKind.todo,
      targetMinutes: i % 5 == 0 ? 245 : null,
      linkedTaskId: i,
      plannedDate: _t(6 + i % 18, (i * 7) % 60),
      scheduledTime: i % 6 == 0 ? null : _t(6 + i % 18, (i * 7) % 60),
    ),
];

Thought _thought(
  int id,
  String c, {
  int minsAgo = 0,
  String cat = 'general',
  bool pin = false,
}) => Thought(
  id: id,
  content: c,
  mood: 'thought',
  category: cat,
  colorHex: '#2F6F6A',
  isPinned: pin,
  isArchived: false,
  isCompleted: false,
  createdAt: DateTime.now().subtract(Duration(minutes: minsAgo)),
);

final _heavyThoughts = [
  _thought(
    1,
    'Supercalifragilisticexpialidocious_unbroken_word_without_spaces_that_never_wraps_anywhere_at_all',
    minsAgo: 3000,
    cat: 'a very long space name for ideas and plans',
    pin: true,
  ),
  _thought(
    2,
    [
      for (var i = 0; i < 30; i++)
        '- [${i.isEven ? 'x' : ' '}] checklist item number $i with extra words',
    ].join('\n'),
    minsAgo: 1500,
  ),
  _thought(
    3,
    List.filled(40, 'A long paragraph of thinking that keeps going.').join(' '),
    minsAgo: 60,
  ),
  for (var i = 0; i < 14; i++)
    _thought(
      10 + i,
      'Extra thought \$i about plans for the week ahead',
      minsAgo: 600 - i * 30,
    ),
  _thought(
    4,
    '😀🎉🔥 emoji heavy thought 💡💡💡 and हिन्दी text मिश्रित',
    minsAgo: 1,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SharedPreferences prefs;

  setUpAll(() async {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    GoogleFonts.config.allowRuntimeFetching = false;
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({
      'ascent_new_day_shown': '2026-11-15',
      'ascent_daily_briefing_seen_v1': '2026-11-15',
    });
    prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final day = DateFormat('yyyy-MM-dd').format(now);
    await db
        .into(db.financeBudgetTable)
        .insert(FinanceBudgetTableCompanion.insert(monthlyLimit: 50000.0));
    for (var m = 0; m < 12; m++) {
      final id = await db
          .into(db.medicineTable)
          .insert(
            MedicineTableCompanion.insert(
              name: m == 0
                  ? 'Extremely long medicine name with extended release formula'
                  : 'Medicine $m',
              dosage: '2 tablets after food with water',
              scheduledTimes: '["08:00", "14:00", "21:00"]',
              startDate: DateTime(2026, 11, 1),
            ),
          );
      for (final slot in ['08:00', '14:00', '21:00']) {
        await db
            .into(db.medicineLogTable)
            .insert(
              MedicineLogTableCompanion.insert(
                medicineId: id,
                dateStr: day,
                timeSlot: slot,
                isTaken: drift.Value(m.isEven),
              ),
            );
      }
    }
    for (var i = 0; i < 20; i++) {
      await db.financeDao.insertTransaction(
        FinanceTransactionTableCompanion.insert(
          title: i == 0
              ? 'A very long merchant name for an expensive purchase at the mall'
              : 'Spend $i',
          amount: 123456789.0 / (i + 1),
          date: DateTime(now.year, now.month, now.day, 8 + i % 12),
        ),
      );
    }
    for (var i = 0; i < 40; i++) {
      await db.waterDao.addWater(250);
    }
  });

  tearDown(() async => db.close());

  for (final width in [390.0, 320.0]) {
    for (final scale in [1.0, 1.6]) {
      for (final dark in [false, true]) {
        testWidgets('Home holds heavy data: w=$width s=$scale dark=$dark', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width * 2, 7000);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          final errors = <String>[];
          final old = FlutterError.onError;
          FlutterError.onError = (d) {
            final where = d.informationCollector
                ?.call()
                .take(1)
                .map((e) => e.toString().split('\n').first)
                .join();
            errors.add('${d.exceptionAsString().split('\n').first} @ $where');
          };
          addTearDown(() => FlutterError.onError = old);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWithValue(db),
                sharedPreferencesProvider.overrideWithValue(prefs),
                timeTrackingProvider.overrideWith(
                  () => _FakeTimeTrackingNotifier(),
                ),
                studyStreakProvider.overrideWith(_FakeStudyStreakNotifier.new),
                dailyWaterGoalStreamProvider.overrideWith(
                  (ref) => Stream.value(3000),
                ),
                recentThoughtsStreamProvider.overrideWith(
                  (ref) => Stream.value(_heavyThoughts),
                ),
                homeChatThoughtsProvider.overrideWith(
                  (ref) => Stream.value(_heavyThoughts),
                ),
                latestHomeThoughtProvider.overrideWith(
                  (ref) => Stream.value(_heavyThoughts.last),
                ),
                nextUpcomingReminderProvider.overrideWith(
                  (ref) => Stream.value(null),
                ),
                userProfileStreamProvider.overrideWith(
                  (ref) => Stream.value(_testProfile),
                ),
                todayFocusTaskProvider.overrideWith(
                  (ref) => Future.value(null),
                ),
                homeWeatherProvider.overrideWith(
                  (ref) => Future.value({
                    'current': {'temperature_2m': -12.5, 'weather_code': 95},
                  }),
                ),
                todayActivitiesProvider.overrideWith(
                  (ref) => Stream.value(_heavyActivities),
                ),
                planCollectionsProvider.overrideWith(
                  (ref) => Stream.value(<PlanCollectionView>[]),
                ),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: dark ? AscentTheme.dark() : AscentTheme.light(),
                builder: (c, child) => MediaQuery(
                  data: MediaQuery.of(
                    c,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: const Scaffold(body: HomeScreen()),
              ),
            ),
          );
          for (var i = 0; i < 14; i++) {
            await tester.pump(const Duration(milliseconds: 120));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
          }
          // Open every Life row once so its body is laid out too.
          for (final name in ['Medicine', 'Money', 'Focus']) {
            final f = find.text(name);
            if (f.evaluate().isNotEmpty) {
              await tester.ensureVisible(f.last);
              await tester.tap(f.last, warnIfMissed: false);
              await tester.pump(const Duration(milliseconds: 400));
            }
          }
          await tester.drag(
            find.byKey(const ValueKey('home_scroll')),
            const Offset(0, 3000),
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          // Long lists scroll inside their sections; the page does not grow.
          expect(
            find.byKey(const ValueKey('home_things_scroll_evening')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('home_thoughts_list')),
            findsOneWidget,
          );
          expect(errors.toSet(), isEmpty, reason: errors.toSet().join('\n'));
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        });
      }
    }
  }
}
