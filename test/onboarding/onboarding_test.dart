import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/onboarding/onboarding_shell.dart';
import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<(AppDatabase, SharedPreferences)> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (_, _) => const OnboardingShell(),
        ),
        GoRoute(path: '/home', builder: (_, _) => const Text('home page')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    return (db, prefs);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('onboarding_name')),
        matching: find.byType(EditableText),
      ),
      name,
    );
    await tester.pump();
  }

  void setBirthday(WidgetTester tester, DateTime d) => tester
      .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
      .onDateTimeChanged(d);

  Future<void> next(WidgetTester tester) async {
    final f = find.byKey(const ValueKey('onboarding_next'));
    await tester.tap(f);
    await settle(tester);
  }

  testWidgets('no skip: name and birthday are required', (tester) async {
    await pump(tester);
    expect(find.text('One calm place\nfor your day.'), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding_skip')), findsNothing);
    expect(find.byKey(const ValueKey('onboarding_back')), findsNothing);
    await next(tester);

    // Name page: Continue without a name shakes and explains.
    expect(find.text('Add your name'), findsOneWidget);
    await next(tester);
    expect(find.text('Add your name to continue'), findsOneWidget);
    expect(find.text('What’s your name?'), findsOneWidget);

    // A forward swipe cannot pass it either.
    await tester.drag(
      find.byKey(const ValueKey('onboarding_pages')),
      const Offset(-300, 0),
    );
    await settle(tester);
    expect(find.text('What’s your name?'), findsOneWidget);

    await typeName(tester, 'arun');
    expect(find.textContaining('Arun.'), findsOneWidget);
    await next(tester);

    // Birthday page: gated until the wheel is turned.
    expect(find.text('When’s your birthday?'), findsOneWidget);
    expect(find.text('Set your birthday'), findsOneWidget);
    await next(tester);
    expect(find.text('Set your birthday to continue'), findsOneWidget);
    setBirthday(tester, DateTime(1998, 11, 5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Scorpio'), findsOneWidget);
    expect(find.textContaining('years'), findsOneWidget);

    // Back goes back.
    await tester.tap(find.byKey(const ValueKey('onboarding_back')));
    await settle(tester);
    expect(find.text('What’s your name?'), findsOneWidget);
    await done(tester);
  });

  testWidgets('five screens save name, birthday, look and features', (
    tester,
  ) async {
    final (db, prefs) = await pump(tester);
    await next(tester);
    await typeName(tester, 'arun singh');
    await next(tester);
    setBirthday(tester, DateTime(1998, 11, 5));
    await tester.pump();
    await next(tester);

    expect(find.text('Make it yours'), findsOneWidget);
    final dark = find.text('Dark');
    await tester.ensureVisible(dark);
    await tester.tap(dark);
    await tester.pump();
    expect(prefs.getString('ascent_theme_mode'), contains('dark'));
    // Plan + Thoughts start on; swap Thoughts for Care.
    for (final key in ['onboarding_pick_mind', 'onboarding_pick_care']) {
      final f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pump();
    }
    await next(tester);

    expect(find.text('You’re set, Arun.'), findsOneWidget);
    expect(find.text('5 November 1998'), findsOneWidget);
    expect(find.text('Enter Ascent'), findsOneWidget);
    await next(tester);
    expect(find.text('home page'), findsOneWidget);
    expect(prefs.getStringList(unlockedFeaturesKey), ['things', 'care']);
    expect(prefs.getBool('ascent_quick_start_v1'), isTrue);
    final profile = await tester.runAsync(() => db.userProfileDao.getProfile());
    expect(profile!.name, 'Arun Singh');
    expect(profile.dateOfBirth, DateTime(1998, 11, 5));
    await done(tester);
  });

  test('birthday facts: sign, age and days to go', () {
    final f = birthdayFacts(DateTime(1998, 11, 5), DateTime(2026, 11, 30));
    expect(f.sign.name, 'Scorpio');
    expect(f.age, 28);
    expect(f.daysToGo, 340);
    expect(
      birthdayFacts(DateTime(2000, 11, 30), DateTime(2026, 11, 30)).daysToGo,
      0,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at 2.0x text (dark=$dark)', (tester) async {
      await pump(tester, size: const Size(320, 640), scale: 2, dark: dark);
      expect(tester.takeException(), isNull);
      await next(tester);
      await typeName(tester, 'Arun');
      await next(tester);
      setBirthday(tester, DateTime(1998, 11, 5));
      await tester.pump();
      await next(tester);
      expect(tester.takeException(), isNull);
      await next(tester);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  }
}
