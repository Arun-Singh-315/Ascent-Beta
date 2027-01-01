import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/today/screens/add_activity_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'AddActivityScreen shows structured rows, live Understood preview, STT mics, and zero overflow at 320 px @ 2.0x',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 700),
                textScaler: TextScaler.linear(2.0),
                disableAnimations: true,
              ),
              child: AddActivityScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Structured rows & mic buttons exist (zero upfront chip walls!)
      expect(
        find.byKey(const ValueKey('add_activity_type_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add_activity_date_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add_activity_time_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add_activity_reminder_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add_activity_title_mic')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('add_activity_notes_mic')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Typing a natural phrase shows the live Understood preview card.
      await tester.enterText(
        find.byKey(const ValueKey('add_activity_title')),
        'Deep work 45m tomorrow at 7 pm',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('add_activity_understood')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
