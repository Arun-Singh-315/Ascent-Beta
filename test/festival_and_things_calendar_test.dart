import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/core/services/festival_service.dart';
import 'package:ascent/features/ai_assistant/ai_assistant_screen.dart';
import 'package:ascent/features/reminders/reminders_screen.dart';
import 'package:ascent/features/today/things_hub_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserProfile _makeTestProfile({
  String name = 'Arun Singh visen',
  DateTime? dob,
}) {
  return UserProfile(
    id: 1,
    name: name,
    dateOfBirth: dob ?? DateTime(1998, 6, 15),
    targetRole: 'Software Engineer',
    targetCompanies: '["Google"]',
    weeklyHoursAvailable: 10,
    preferredStudyWindow: 'morning',
    skillSelfRatings: '{}',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    onboardingComplete: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'feature_guide_v1_Reminders & Alerts': true,
      'userName': 'Arun Singh visen',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Festival Catalog & Service Tests', () {
    test('Identifies Diwali 2026 correctly on Nov 8, 2026', () {
      final diwaliDate = DateTime(2026, 11, 8);
      final festival = FestivalService.getFestivalForDate(diwaliDate);
      expect(festival, isNotNull);
      expect(festival!.name, 'Diwali');
      expect(festival.emoji, '🪔');
      expect(festival.thought, contains('Lighting a lamp within'));
      expect(festival.riyaWish, contains('warm light'));
    });

    test('Identifies Dhanteras, Bhai Dooj, Chhath Puja in Nov 2026', () {
      expect(
        FestivalService.getFestivalForDate(DateTime(2026, 11, 6))?.name,
        'Dhanteras',
      );
      expect(
        FestivalService.getFestivalForDate(DateTime(2026, 11, 10))?.name,
        'Bhai Dooj',
      );
      expect(
        FestivalService.getFestivalForDate(DateTime(2026, 11, 15))?.name,
        'Chhath Puja',
      );
    });

    test('Returns null for ordinary non-festival day', () {
      final ordinaryDate = DateTime(2026, 11, 12);
      expect(FestivalService.getFestivalForDate(ordinaryDate), isNull);
    });
  });

  group('Things Hub & Calendar Bidirectional Navigation & Agenda Tests', () {
    testWidgets('Calendar, Reminders and Plans live in the Things menu', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const ThingsHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // One planning place: each is one tap away in the More menu.
      await tester.tap(find.byKey(const ValueKey('things_more_button')));
      await tester.pumpAndSettle();
      expect(find.text('Calendar'), findsOneWidget);
      expect(find.text('Reminders'), findsOneWidget);
      expect(find.text('Routines'), findsOneWidget);
      expect(find.text('Plans'), findsOneWidget);
      // Plans is also right on the header.
      expect(find.byKey(const ValueKey('things_plans_button')), findsOneWidget);
    });

    testWidgets('Reminders opens the one shared Calendar', (tester) async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        initialLocation: '/reminders',
        routes: [
          GoRoute(
            path: '/reminders',
            builder: (_, _) => const RemindersScreen(),
          ),
          GoRoute(
            path: '/calendar',
            builder: (_, _) => const Text('Shared calendar'),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AscentTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reminders_open_calendar')));
      await tester.pumpAndSettle();
      expect(find.text('Shared calendar'), findsOneWidget);
    });
  });

  group('Festive Ambient UI: Home Header, Thought Wall, & Riya Tests', () {
    testWidgets(
      'Riya AI Assistant greets with warm personalized festival wish',
      (tester) async {
        final testProfile = _makeTestProfile();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            aiAssistantDaoProvider.overrideWithValue(db.aiAssistantDao),
            userProfileStreamProvider.overrideWith(
              (ref) => Stream.value(testProfile),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AscentTheme.dark(),
              home: const AiAssistantScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final todayFestival = FestivalService.getTodayFestival();
        if (todayFestival != null) {
          expect(
            find.byKey(const ValueKey('riya_festive_wish_card')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('riya_festive_greeting')),
            findsOneWidget,
          );
          expect(
            find.textContaining('Happy ${todayFestival.name}'),
            findsWidgets,
          );
        }

        // Clean unmount
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}
