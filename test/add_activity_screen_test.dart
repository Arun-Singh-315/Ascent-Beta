import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/today/screens/add_activity_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildSubject({
    double textScale = 1.0,
    Size size = const Size(390, 844),
  }) {
    return ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AscentTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: const AddActivityScreen(),
        ),
      ),
    );
  }

  testWidgets('AddActivityScreen creates a timed activity via structured row', (
    tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    expect(find.text('Plan something'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('add_activity_title')),
      'Read Clean Code Chapter 4',
    );
    await tester.pumpAndSettle();

    // Open structured Type menu (no upfront chip wall!) and select Timed activity.
    await tester.tap(find.byKey(const ValueKey('add_activity_type_row')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timed activity · with focus timer'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add_activity_save')));
    await tester.pumpAndSettle();

    final tasks = await db.select(db.taskTable).get();
    expect(tasks.length, 1);
    expect(tasks.first.title, 'Read Clean Code Chapter 4');
    expect(tasks.first.estimatedMinutes, 30);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('AddActivityScreen 320px width & 2.0x text scale immunity', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      buildSubject(size: const Size(320, 700), textScale: 2.0),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Plan something'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
