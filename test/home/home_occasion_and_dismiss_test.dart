import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/calendar/special_occasion.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/v7/home_header_dismissed.dart';
import 'package:ascent/features/home/v7/home_occasion_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'HeaderFeedDismissedNotifier persists across rebuilds and restores cleanly',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final c1 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c1.dispose);

      c1.read(headerFeedDismissedProvider.notifier).dismissAll([
        'tx:90',
        'money_bill:70',
      ]);
      expect(
        c1.read(headerFeedDismissedProvider),
        containsAll(['tx:90', 'money_bill:70']),
      );

      // Simulate reopening the app with a fresh ProviderContainer reading same prefs.
      final c2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c2.dispose);
      expect(
        c2.read(headerFeedDismissedProvider),
        containsAll(['tx:90', 'money_bill:70']),
      );

      c2.read(headerFeedDismissedProvider.notifier).undismissAll([
        'money_bill:70',
      ]);
      expect(c2.read(headerFeedDismissedProvider), contains('tx:90'));
      expect(
        c2.read(headerFeedDismissedProvider),
        isNot(contains('money_bill:70')),
      );

      c2.read(headerFeedDismissedProvider.notifier).restoreAll();
      expect(c2.read(headerFeedDismissedProvider), isEmpty);
    },
  );

  testWidgets('HomeOccasionBanner renders without overflow at 320 px @ 2.0x', (
    tester,
  ) async {
    var acted = false;
    var dismissed = false;
    final occasion = specialOccasionFor(
      DateTime(2027, 1, 1),
      firstName: 'Sam',
    )!;

    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2.0),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: HomeOccasionBanner(
                occasion: occasion,
                onAction: () => acted = true,
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Happy New Year, Sam'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('home_occasion_action')));
    await tester.tap(find.byKey(const ValueKey('home_occasion_dismiss')));
    expect(acted, isTrue);
    expect(dismissed, isTrue);
  });
}
