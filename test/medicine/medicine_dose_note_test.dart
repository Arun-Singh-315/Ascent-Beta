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

  testWidgets('one card per time; shared note once; quiet rows', (
    tester,
  ) async {
    await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, '00:01'),
      _log(5, 5, '23:59'),
    ]);
    expect(find.byKey(const ValueKey('medicine_slot_00:01')), findsOneWidget);
    expect(find.byKey(const ValueKey('medicine_slot_23:59')), findsOneWidget);
    // The open card says "4 medicines · after food" once, not per row.
    expect(find.text('4 medicines · after food'), findsOneWidget);
    expect(find.textContaining('Med 4', findRichText: true), findsOneWidget);
    // Strength shows; the "1 tablet" part and the time do not repeat.
    expect(find.textContaining('40 mg', findRichText: true), findsOneWidget);
    expect(find.textContaining('1 tablet', findRichText: true), findsNothing);
    expect(find.text('0 of 5'), findsNothing);
    expect(find.textContaining('0 of 5', findRichText: true), findsOneWidget);
  });

  testWidgets('Take all takes every due dose of that time', (tester) async {
    final taken = await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, '00:01'),
    ]);
    await tester.tap(find.byKey(const ValueKey('medicine_take_all_00:01')));
    expect(taken.single.length, 4);
  });

  testWidgets('a time with everything taken folds to one line', (tester) async {
    await pump(tester, [
      _log(1, 1, '00:01', taken: true),
      _log(2, 2, '00:01', taken: true),
      _log(3, 3, '23:59'),
    ]);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('2 taken · Med 1, Med 2'), findsOneWidget);
    // Folded: its rows are hidden until the card is opened.
    expect(find.byKey(const ValueKey('medicine_dose_1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('medicine_slot_toggle_00:01')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('medicine_dose_1')), findsOneWidget);
  });

  testWidgets('Later asks when, then reminds about every due dose', (
    tester,
  ) async {
    final asked = <(int, Duration)>[];
    await pump(tester, [
      _log(1, 1, '00:01'),
      _log(2, 2, '00:01'),
    ], onLater: (due, wait) => asked.add((due.length, wait)));
    await tester.tap(find.byKey(const ValueKey('medicine_later_00:01')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In 10 minutes'));
    await tester.pumpAndSettle();
    expect(asked, [(2, const Duration(minutes: 10))]);
  });
}
