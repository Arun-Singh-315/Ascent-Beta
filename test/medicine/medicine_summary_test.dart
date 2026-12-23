import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_summary.dart';
import 'package:flutter_test/flutter_test.dart';

Medicine _med({
  required int id,
  required String name,
  bool active = true,
  int durationDays = 30,
  DateTime? start,
}) => Medicine(
  id: id,
  name: name,
  purpose: '',
  dosage: '1 tablet',
  scheduledTimes: '["08:00"]',
  durationDays: durationDays,
  startDate: start ?? DateTime(2026, 12, 1),
  instructions: 'After food',
  type: 'tablet',
  isActive: active,
  unitsPerDose: 1,
  system: 'allopathy',
  everyDays: 1,
  createdAt: DateTime(2026, 12, 1),
);

MedicineLog _log({
  required int id,
  required int medicineId,
  required String date,
  String slot = '08:00',
  bool taken = false,
  String? skipReason,
}) => MedicineLog(
  id: id,
  medicineId: medicineId,
  dateStr: date,
  timeSlot: slot,
  isTaken: taken,
  skipReason: skipReason,
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  final now = DateTime(2026, 12, 23, 18, 0);

  test('computes days taken, streaks, skips, misses and paused ranking', () {
    final iron = _med(id: 1, name: 'Iron');
    final vitD = _med(id: 2, name: 'Vitamin D', active: false);
    final logs = [
      // Iron: taken 20, 21, 22, 23 (4-day streak), skipped 19, missed 18.
      _log(id: 1, medicineId: 1, date: '2026-12-23', taken: true),
      _log(id: 2, medicineId: 1, date: '2026-12-22', taken: true),
      _log(id: 3, medicineId: 1, date: '2026-12-21', taken: true),
      _log(id: 4, medicineId: 1, date: '2026-12-20', taken: true),
      _log(
        id: 5,
        medicineId: 1,
        date: '2026-12-19',
        taken: true,
        skipReason: 'Fasting',
      ),
      _log(id: 6, medicineId: 1, date: '2026-12-18', taken: false),
      // Future dose ignored.
      _log(id: 7, medicineId: 1, date: '2026-12-24', taken: false),
      // Vitamin D (paused): taken 15 days ago -> included only in 30d/All.
      _log(id: 8, medicineId: 2, date: '2026-12-08', taken: true),
    ];

    final week = computeCareSummary(
      medicines: [vitD, iron],
      logs: logs,
      range: MedicineSummaryRange.week,
      now: now,
    );
    expect(week.items.first.medicine.name, 'Iron', reason: 'active first');
    final ironSummary = week.items.first;
    expect(ironSummary.daysTaken, 4);
    expect(ironSummary.daysScheduled, 6);
    expect(ironSummary.dosesTaken, 4);
    expect(ironSummary.dosesSkipped, 1);
    expect(ironSummary.dosesMissed, 1);
    expect(ironSummary.streakDays, 4);
    expect(ironSummary.recentDays.length, 7);
    expect(ironSummary.recentDays.last.$2, DayAdherence.taken);

    expect(week.totalDaysTaken, 4);
    expect(week.totalDaysScheduled, 6);
    expect(week.totalDosesTaken, 4);
    expect(week.totalSkipped, 1);
    expect(week.totalMissed, 1);

    final month = computeCareSummary(
      medicines: [vitD, iron],
      logs: logs,
      range: MedicineSummaryRange.month,
      now: now,
    );
    expect(month.totalDaysTaken, 5);
    expect(month.totalDaysScheduled, 7);
    expect(month.items.last.isPaused, isTrue);

    final text = careSummaryShareText(month);
    expect(text, contains('Days taken: 5 of 7'));
    expect(text, contains('Vitamin D (paused)'));
  });

  test('marks partial days accurately when only one of two doses is taken', () {
    final m = _med(id: 1, name: 'Amoxicillin');
    final logs = [
      _log(
        id: 1,
        medicineId: 1,
        date: '2026-12-23',
        slot: '08:00',
        taken: true,
      ),
      _log(
        id: 2,
        medicineId: 1,
        date: '2026-12-23',
        slot: '14:00',
        taken: false,
      ),
    ];
    final summary = computeCareSummary(
      medicines: [m],
      logs: logs,
      range: MedicineSummaryRange.week,
      now: now,
    );
    final item = summary.items.single;
    expect(item.daysTaken, 1);
    expect(item.daysScheduled, 1);
    expect(item.dosesTaken, 1);
    expect(item.dosesScheduled, 2);
    expect(item.percent, 50);
    expect(item.recentDays.last.$2, DayAdherence.partial);
  });
}
