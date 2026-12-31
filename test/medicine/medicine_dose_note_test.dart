import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/medicine/medicine_dose_cards.dart';
import 'package:ascent/features/medicine/medicine_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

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

MedicineLog _log(
  int id,
  int med,
  String slot, {
  bool taken = false,
  String? dateStr,
  String? skipReason,
}) => MedicineLog(
  id: id,
  medicineId: med,
  dateStr: dateStr ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
  timeSlot: slot,
  isTaken: taken,
  skipReason: skipReason,
  createdAt: DateTime.now(),
);

String _slotMinutesAgo(int minutes) {
  final t = DateTime.now().subtract(Duration(minutes: minutes));
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

void main() {
  Future<List<List<MedicineLog>>> pump(
    WidgetTester tester,
    List<MedicineLog> logs, {
    void Function(List<MedicineLog>, Duration)? onLater,
    ValueChanged<List<MedicineLog>>? onTakeMissedSlot,
    String? userFirstName,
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
              onTakeMissedSlot: onTakeMissedSlot,
              onMenu: (_, _) {},
              onLater: onLater,
              userFirstName: userFirstName,
            ),
          ),
        ),
      ),
    );
    return taken;
  }

  testWidgets('categorizes missed, upcoming and shows personal hero greeting', (
    tester,
  ) async {
    await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, '00:01'),
      _log(5, 5, '23:59'),
    ], userFirstName: 'Arun');
    expect(find.byKey(const ValueKey('medicine_slot_00:01')), findsOneWidget);
    expect(find.byKey(const ValueKey('medicine_slot_23:59')), findsOneWidget);
    expect(find.byKey(const ValueKey('medicine_summary')), findsOneWidget);
    expect(find.textContaining('Arun'), findsOneWidget);
    expect(find.text('0 of 5 taken today'), findsOneWidget);
    expect(find.text('MISSED EARLIER'), findsOneWidget);
    expect(find.text('NEXT UP TODAY'), findsOneWidget);
    expect(find.text('DUE NOW'), findsNothing);
    expect(find.byKey(const ValueKey('medicine_cat_missed')), findsOneWidget);
    expect(find.byKey(const ValueKey('medicine_cat_upcoming')), findsOneWidget);
    for (var i = 1; i <= 4; i++) {
      expect(find.text('Med $i'), findsOneWidget);
    }
    expect(find.text('After food'), findsWidgets);
  });

  testWidgets('one tap takes every actively due dose of that time', (
    tester,
  ) async {
    final now = DateTime.now();
    if (now.hour == 0 && now.minute < 10) return;
    final dueSlot = _slotMinutesAgo(5);
    final taken = await pump(tester, [
      for (var i = 1; i <= 4; i++) _log(i, i, dueSlot),
    ]);
    expect(find.text('DUE NOW'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('medicine_moment_take_$dueSlot')));
    expect(taken.single.length, 4);
  });

  testWidgets('tapping a due moment opens each dose, Take all and Later', (
    tester,
  ) async {
    final now = DateTime.now();
    if (now.hour == 0 && now.minute < 10) return;
    final dueSlot = _slotMinutesAgo(5);
    final asked = <(int, Duration)>[];
    final taken = await pump(tester, [
      _log(1, 1, dueSlot, taken: true),
      _log(2, 2, dueSlot),
      _log(3, 3, dueSlot),
    ], onLater: (due, wait) => asked.add((due.length, wait)));
    await tester.tap(find.text('After food').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('medicine_dose_1')), findsOneWidget);
    expect(find.byKey(ValueKey('medicine_take_all_$dueSlot')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('medicine_later_$dueSlot')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In 10 minutes'));
    await tester.pumpAndSettle();
    expect(asked, [(2, const Duration(minutes: 10))]);
    expect(taken, isEmpty);
  });

  testWidgets('tapping a missed slot offers separate Took all action', (
    tester,
  ) async {
    final caughtUp = <List<MedicineLog>>[];
    await pump(tester, [
      _log(1, 1, '00:01'),
      _log(2, 2, '00:01'),
    ], onTakeMissedSlot: caughtUp.add);
    await tester.tap(find.byKey(const ValueKey('medicine_moment_take_00:01')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('medicine_take_missed_00:01')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('medicine_take_missed_00:01')));
    await tester.pumpAndSettle();
    expect(caughtUp.single.length, 2);
  });

  test('pure categorization & personal greeting helpers', () {
    final now = DateTime(2026, 12, 28, 10, 0);
    const today = '2026-12-28';
    expect(firstNameOf('  arun singh  '), 'Arun');
    expect(firstNameOf('  '), isNull);
    expect(
      personalMedicineGreeting(
        now,
        firstName: 'Arun',
        allDone: false,
        hasDue: false,
        hasMissed: true,
      ),
      'Good morning, Arun',
    );
    expect(
      personalMedicineGreeting(
        now,
        firstName: 'Arun',
        allDone: true,
        hasDue: false,
        hasMissed: false,
      ),
      'All set for today, Arun',
    );
    expect(
      categorizeSlot([_log(1, 1, '08:00', dateStr: today)], now),
      DoseSlotCategory.missed,
    );
    expect(
      categorizeSlot([_log(2, 2, '09:45', dateStr: today)], now),
      DoseSlotCategory.due,
    );
    expect(
      categorizeSlot([_log(3, 3, '14:00', dateStr: today)], now),
      DoseSlotCategory.upcoming,
    );
    expect(
      categorizeSlot([
        _log(4, 4, '08:00', dateStr: today, taken: true, skipReason: 'Fasting'),
      ], now),
      DoseSlotCategory.done,
    );
  });
}
