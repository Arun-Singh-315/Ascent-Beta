import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/medicine/medicine_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine _med(int id, String note) => Medicine(
  id: id,
  name: 'Med $id',
  purpose: '',
  dosage: '1 tablet',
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

MedicineLog _log(int id, int med) => MedicineLog(
  id: id,
  medicineId: med,
  dateStr: '2026-11-29',
  timeSlot: '08:00',
  isTaken: false,
  createdAt: DateTime(2026, 11, 29),
);

void main() {
  testWidgets('a care note shared by a group shows once', (tester) async {
    final meds = {for (var i = 1; i <= 4; i++) i: _med(i, 'After food')};
    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MedicineDoseList(
              logs: [for (var i = 1; i <= 4; i++) _log(i, i)],
              byId: meds,
              updating: const {},
              onToggle: (_) {},
              onMore: (_, _) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('After food'), findsOneWidget);
    expect(find.text('Med 4'), findsOneWidget);
  });
}
