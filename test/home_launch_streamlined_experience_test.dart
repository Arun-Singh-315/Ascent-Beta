import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/core/streak/study_streak_provider.dart';
import 'package:ascent/features/home/home_screen.dart';
import 'package:ascent/features/home/v7/home_header_v7.dart';
import 'package:ascent/features/home/widgets/day_one_tutorial_card.dart';
import 'package:ascent/features/home/widgets/welcome_back_card.dart';
import 'package:ascent/features/settings/settings_screen.dart';
import 'package:ascent/shared/widgets/feature_guide.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTimeTrackingNotifier extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

class _FakeStudyStreakNotifier extends StudyStreakNotifier {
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

final _testUserProfile = UserProfile(
  id: 1,
  name: 'Arun Singh',
  targetRole: 'Software Engineer',
  targetCompanies: '["Google"]',
  weeklyHoursAvailable: 10,
  preferredStudyWindow: 'morning',
  skillSelfRatings: '{}',
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
  onboardingComplete: true,
  interviewDate: null,
  lastOpenedAt: null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SharedPreferences prefs;

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({
      'ascent_day_one_tutorial_v2_dismissed': true,
      'ascent_daily_briefing_seen_v1': DateTime.now().toIso8601String(),
    });
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildApp({
    Widget? home,
    UserProfile? profile,
    List<Reminder> reminders = const [],
    List<dynamic> extraOverrides = const [],
  }) {
    final effectiveProfile = profile ?? _testUserProfile;
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        timeTrackingProvider.overrideWith(() => _FakeTimeTrackingNotifier()),
        studyStreakProvider.overrideWith(() => _FakeStudyStreakNotifier()),
        userProfileStreamProvider.overrideWith(
          (ref) => Stream.value(effectiveProfile),
        ),
        currentStreakStreamProvider.overrideWith((ref) => Stream.value(3)),
        todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(1000)),
        dailyWaterGoalStreamProvider.overrideWith((ref) => Stream.value(2000)),
        todayWalkDistanceStreamProvider.overrideWith(
          (ref) => Stream.value(1500.0),
        ),
        todaySpendingStreamProvider.overrideWith((ref) => Stream.value(200.0)),
        overallBudgetStreamProvider.overrideWith((ref) => Stream.value(null)),
        activeMedicinesStreamProvider.overrideWith((ref) => Stream.value([])),
        todayMedicineLogsStreamProvider.overrideWith((ref) => Stream.value([])),
        activeMomentumChallengeStreamProvider.overrideWith(
          (ref) => Stream.value(null),
        ),
        todayMomentumCommitmentsStreamProvider.overrideWith(
          (ref) => Stream.value([]),
        ),
        recentThoughtsStreamProvider.overrideWith((ref) => Stream.value([])),
        nextUpcomingReminderProvider.overrideWith((ref) => Stream.value(null)),
        todayFocusTaskProvider.overrideWith((ref) => Future.value(null)),
        todayActivitiesProvider.overrideWith((ref) => Stream.value([])),
        allRemindersProvider.overrideWith((ref) => Stream.value(reminders)),
        ...extraOverrides,
      ],
      child: MaterialApp(
        theme: AscentTheme.light(),
        home: home ?? const HomeScreen(),
      ),
    );
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  group('Part 1: Streamlined App Launch & Zero-Interruption Tests', () {
    testWidgets('1. Launch with overdue reminders: ZERO modal dialogs pop up', (
      tester,
    ) async {
      final overdueReminder = Reminder(
        id: 1,
        title: 'Overdue Project Review',
        scheduledAt: DateTime.now().subtract(const Duration(hours: 3)),
        alarmEnabled: false,
        alertSyncPending: false,
        isActive: true,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(buildApp(reminders: [overdueReminder]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify ZERO modal dialogs or alert dialogs were opened
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Overdue Reminder'), findsNothing);

      // Verify Home Screen loaded cleanly
      expect(find.byType(HomeScreen), findsOneWidget);

      await unmount(tester);
    });

    testWidgets(
      '2. Launch with no data (clean empty state): renders cleanly with zero modals',
      (tester) async {
        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(tester.takeException(), isNull);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(HomeScreen), findsOneWidget);

        await unmount(tester);
      },
    );

    testWidgets(
      '3. Launch after days away: the welcome back card sits in the list, never floating',
      (tester) async {
        // Tall enough that the list builds the card in the evening too, when
        // "Review your day" makes the top card taller.
        tester.view.physicalSize = const Size(800, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          buildApp(
            extraOverrides: [
              daysSinceLastOpenProvider.overrideWith((ref) => 4),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The card is part of Home's list (it never floats over it) and,
        // with nothing missed, draws nothing (so it counts as offstage).
        final card = find.byType(WelcomeBackCard, skipOffstage: false);
        expect(card, findsOneWidget);
        expect(
          find.ancestor(
            of: card,
            matching: find.byKey(const ValueKey('home_scroll')),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('things waiting'), findsNothing);

        // Let Home's start-up timers finish before tearing down.
        await tester.pump(const Duration(milliseconds: 400));
        await unmount(tester);
      },
    );

    testWidgets('Scrolling Home: the bar waits until the top card has '
        'gone, its tab follows the sections, and Now goes back to the top', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      final list = find.byKey(const ValueKey('home_scroll'));
      final position = tester
          .widget<CustomScrollView>(list)
          .controller!
          .position;
      HomeCompactBar bar() =>
          tester.widget<HomeCompactBar>(find.byType(HomeCompactBar));

      position.jumpTo(200);
      await tester.pump();
      expect(find.byType(HomeCompactBar), findsNothing);
      // Go through Home once; every section is measured on the way.
      for (var y = 400.0; y < position.maxScrollExtent; y += 300) {
        position.jumpTo(y);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(bar().tabs[bar().current], isNot('Now'));
      // A tab lands its own section under the bar.
      final life = bar().tabs.indexOf('Life');
      bar().onTab(life);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(bar().current, life);

      bar().onTab(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(position.pixels, 0);
      await unmount(tester);
    });

    testWidgets(
      '4. Resume from background: zero modals or bottom sheets pop up',
      (tester) async {
        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Simulate AppLifecycleState.resumed
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Zero modal sheets or dialogs on resume
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);

        await unmount(tester);
      },
    );

    testWidgets(
      '6. Settings screen allows re-opening DayOneTutorialDialog on demand',
      (tester) async {
        await prefs.setBool(DayOneTutorialDialog.prefKey, true);

        await tester.pumpWidget(buildApp(home: const SettingsScreen()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Help is a drill-down category in the Settings IA hub.
        await tester.scrollUntilVisible(
          find.text('Help'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Help'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Help'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Replay the welcome'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Tutorial dialog is opened intentionally on demand
        expect(find.byType(DayOneTutorialDialog), findsOneWidget);

        await unmount(tester);
      },
    );

    testWidgets('8. FeatureGuideHost does NOT auto-pop dialogs on navigation', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeatureGuideHost(
              feature: 'Today',
              child: const Text('Target Screen Content'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Zero dialogs popped
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Target Screen Content'), findsOneWidget);

      await unmount(tester);
    });
  });
}
