import 'support/returning_user_guides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ascent/features/settings/settings_screen.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:drift/native.dart';

void main() {
  testWidgets('SettingsScreen pumps without error', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(returningUserGuidePrefs);
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('typing a name saves by itself, with no Save button', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(returningUserGuidePrefs);
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Save'), findsNothing);
    final name = find.widgetWithText(TextField, 'e.g. Alex Hunter');
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Arun');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();

    final profile = await tester.runAsync(() => db.userProfileDao.getProfile());
    expect(profile?.name, 'Arun');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });
}
