import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/medicine/medicine_dose_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine _med(int id, String note) => Medicine(
  id: id,
  name: 'Med $id',
  purpose: '',
  dosage: '${id}0 mg · 1 tablet',
  scheduledTimes: '["08:00"]',
  durationDays: 0,
  startDate: DateTime(2026, 11, 1),
  instructions: note,
  type: 'tablet',
  isActive: true,
  unitsPerDose: 1,
  system: 'allopathy',
  everyDays: 1,
  createdAt: DateTime(2026, 11, 1),
);

MedicineLog _log(int id, int med, String slot, {bool taken = false}) =>
    MedicineLog(
      id: id,
      medicineId: med,
      dateStr: '2026-11-29',
      timeSlot: slot,
      isTaken: taken,
      createdAt: DateTime(2026, 11, 29),
    );

void main() {
  Future<List<List<MedicineLog>>> pump(
    WidgetTester tester,
    List<MedicineLog> logs, {
    void Function(List<MedicineLog>, Duration)? onLater,
  }) async {
    final taken = <List<MedicineLog>>[];
    final meds = {for (var i = 1; i <= 6; i++) i: _med(i, 'After food')};
    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MedicineDoseCards(
              logs: logs,
              byId: meds,
              updating: const {},
              onToggle: (_) {},
              onTakeAll: taken.add,
              onMenu: (_, _) {},
              onLater: onLater,
            ),
          ),
        ),
      ),
    );
    return taken;
  }

  testWidgets('one calm line per time, counted by times, not pills', (
    tester,
  ) async {
    await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, '00:01'),
      _log(5, 5, '23:59'),
    ]);
    expect(find.byKey(const ValueKey('medicine_slot_00:01')), findsOneWidget);
    expect(find.byKey(const ValueKey('medicine_slot_23:59')), findsOneWidget);
    // Four medicines read as a few words, the shared note once.
    expect(find.text('Med 1 · Med 2 · Med 3 · +1'), findsOneWidget);
    expect(find.text('4 medicines · after food'), findsOneWidget);
    // Midnight's doses are late by now: the line says so, like a friend.
    expect(find.byKey(const ValueKey('medicine_summary')), findsOneWidget);
    expect(find.textContaining('are late. Take them'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('one tick takes every due dose of that time', (tester) async {
    final taken = await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, '00:01'),
    ]);
    await tester.tap(find.byKey(const ValueKey('medicine_moment_take_00:01')));
    expect(taken.single.length, 4);
  });

  testWidgets('a tap opens the time: each dose, Take all and Later', (
    tester,
  ) async {
    final asked = <(int, Duration)>[];
    final taken = await pump(tester, [
      _log(1, 1, '00:01', taken: true),
      _log(2, 2, '00:01'),
      _log(3, 3, '00:01'),
    ], onLater: (due, wait) => asked.add((due.length, wait)));
    await tester.tap(find.byKey(const ValueKey('medicine_slot_00:01')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('medicine_dose_1')), findsOneWidget);
    expect(find.text('Take all 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('medicine_later_00:01')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In 10 minutes'));
    await tester.pumpAndSettle();
    expect(asked, [(2, const Duration(minutes: 10))]);
    expect(taken, isEmpty);
  });
}
