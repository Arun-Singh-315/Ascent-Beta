import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/tour/feature_tour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<SharedPreferences> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                const SizedBox(height: 80),
                const TourTarget(id: 'home_date', child: Text('Mon 30 Nov')),
                const Spacer(),
                TextButton(
                  onPressed: () => startFeatureTour(
                    context,
                    steps: ascentTourSteps('Riya'),
                    prefs: prefs,
                  ),
                  child: const Text('go'),
                ),
                const TourTarget(
                  id: 'tab_things',
                  child: SizedBox(height: 56, child: Text('Things')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return prefs;
  }

  testWidgets('spotlights what is on screen, step by step, then remembers', (
    tester,
  ) async {
    final prefs = await pump(tester);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    // Only the two targets on screen are toured (others are skipped).
    expect(find.text('Your calendar'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tour_next')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Plan your day'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tour_next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tour_card')), findsNothing);
    expect(prefs.getBool(featureTourSeenKey), isTrue);
  });

  testWidgets('Skip ends the tour at once', (tester) async {
    final prefs = await pump(tester);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tour_skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tour_card')), findsNothing);
    expect(prefs.getBool(featureTourSeenKey), isTrue);
  });

  for (final dark in [false, true]) {
    testWidgets('the card fits 320 px at 2x (dark $dark)', (tester) async {
      await pump(tester, size: const Size(320, 700), scale: 2, dark: dark);
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('tour_next')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
