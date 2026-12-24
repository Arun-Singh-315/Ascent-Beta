import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/settings/settings_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/returning_user_guides.dart';

void main() {
  testWidgets('Settings IA Hub shows profile row, search, and 7 categories', (
    tester,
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_profile_row')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_search')), findsOneWidget);
    expect(find.text('Personalize'), findsOneWidget);
    expect(find.text('Permissions'), findsOneWidget);
    expect(find.text('Features'), findsOneWidget);
    expect(find.text('Privacy & security'), findsOneWidget);
    expect(find.text('Data'), findsOneWidget);
    expect(find.text('What’s new'), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('Profile name saves only when Save profile is tapped', (
    tester,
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

    await tester.tap(find.byKey(const ValueKey('settings_profile_row')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('settings_profile_name')),
      'Arun',
    );
    await tester.pump(const Duration(milliseconds: 700));
    final before = await tester.runAsync(() => db.userProfileDao.getProfile());
    expect(before?.name, isNot('Arun'));

    await tester.tap(find.byKey(const ValueKey('settings_profile_save')));
    await tester.pumpAndSettle();
    final after = await tester.runAsync(() => db.userProfileDao.getProfile());
    expect(after?.name, 'Arun');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('Assistant name saves only when Save is tapped (no auto-save)', (
    tester,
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
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings_cat_personalize')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('assistant_preset_Nova')));
    await tester.pump();
    // Preset fills draft only — not committed yet.
    expect(prefs.getString('assistant_name'), isNot('Nova'));

    await tester.tap(find.byKey(const ValueKey('assistant_name_save')));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('assistant_name_save'))),
    );
    expect(container.read(assistantNameProvider), 'Nova');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
