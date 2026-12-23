import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/hydration/hydration_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'Hydration fits in single view with zero scroll and exposes reminders via bell',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AscentTheme.dark(),
            home: const HydrationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Single-view: no scroll container needed at 390x844.
      expect(
        find.byKey(const ValueKey('hydration_compact_scroll')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('water_log_bar')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('water_today_view_more')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('water_week_row')), findsOneWidget);

      // Typing updates button label dynamically from "+ 250 ml" -> "Log 350 ml".
      expect(find.text('+ 250 ml'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('hydration_amount_input')),
        '350',
      );
      await tester.pump();
      expect(find.text('Log 350 ml'), findsOneWidget);

      // Tapping bell opens Reminders sheet right away.
      await tester.tap(find.byKey(const ValueKey('water_reminders_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('water_reminders_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('water_alerts_on')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
