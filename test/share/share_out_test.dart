import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/medicine/medicine_share.dart';
import 'package:ascent/features/today/models/things_day.dart';
import 'package:ascent/features/today/things_hub_screen.dart';
import 'package:ascent/shared/share/share_out.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeShare implements ShareOut {
  _FakeShare({this.hasWhatsApp = true});
  final bool hasWhatsApp;
  String? toWhatsApp, toSheet;

  @override
  Future<bool> whatsapp(String text) async {
    if (!hasWhatsApp) return false;
    toWhatsApp = text;
    return true;
  }

  @override
  Future<void> sheet(String text, {String? subject}) async => toSheet = text;
}

Medicine _med(int id, String name, String dose, String times) => Medicine(
  id: id,
  name: name,
  purpose: '',
  dosage: dose,
  scheduledTimes: times,
  durationDays: 30,
  startDate: DateTime(2026, 12, 1),
  instructions: 'After food',
  type: 'tablet',
  isActive: true,
  unitsPerDose: 1,
  system: 'allopathy',
  everyDays: 1,
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  Future<void> openMenu(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showShareMenu(context, 'Hello'),
              child: const Text('share'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('share'));
    await tester.pumpAndSettle();
  }

  testWidgets('WhatsApp first; it goes straight there', (tester) async {
    final fake = _FakeShare();
    shareOut = fake;
    await openMenu(tester);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Other apps'), findsOneWidget);
    expect(find.text('Copy text'), findsOneWidget);
    await tester.tap(find.text('WhatsApp'));
    await tester.pumpAndSettle();
    expect(fake.toWhatsApp, 'Hello');
    expect(fake.toSheet, isNull);
  });

  testWidgets('no WhatsApp: falls back to the share sheet', (tester) async {
    final fake = _FakeShare(hasWhatsApp: false);
    shareOut = fake;
    await openMenu(tester);
    await tester.tap(find.text('WhatsApp'));
    await tester.pumpAndSettle();
    expect(fake.toSheet, 'Hello');
  });

  test('medicine list reads by time with today’s progress', () {
    final text = medicineShareText(
      medicines: [
        _med(1, 'Thyroxine', '50 mcg', '["08:00"]'),
        _med(2, 'Metformin', '500 mg', '["08:00","21:00"]'),
      ],
      today: [
        MedicineLog(
          id: 1,
          medicineId: 1,
          dateStr: '2026-12-02',
          timeSlot: '08:00',
          isTaken: true,
          createdAt: DateTime(2026, 12, 2),
        ),
        MedicineLog(
          id: 2,
          medicineId: 2,
          dateStr: '2026-12-02',
          timeSlot: '08:00',
          isTaken: false,
          createdAt: DateTime(2026, 12, 2),
        ),
      ],
    );
    expect(text, contains('💊 My medicines'));
    expect(text, contains('(after food)'));
    expect(text, contains('• Thyroxine 50 mcg'));
    expect(text.split('Metformin').length - 1, 2, reason: 'morning and night');
    expect(text, contains('Today: 1 of 2 taken'));
  });

  test('a day reads as ticks and times', () {
    final day = DateTime(2026, 12, 2);
    TodayActivityItem item(String t, {int? hour, bool done = false}) =>
        TodayActivityItem(
          id: 'task_$t',
          title: t,
          sourceType: 'task',
          status: done
              ? TodayActivityStatus.done
              : TodayActivityStatus.notStarted,
          elapsedSecondsToday: 0,
          categoryTag: 'Task',
          linkedTaskId: t.hashCode,
          plannedDate: day,
          scheduledTime: hour == null
              ? null
              : DateTime(2026, 12, 2, hour),
        );
    final view = buildThingsDay(
      day: day,
      now: DateTime(2026, 12, 3),
      items: [item('Stand-up', hour: 9, done: true), item('Call mom')],
      reminders: const [],
    );
    final text = thingsDayShareText(day, view);
    expect(text, contains('Wed 2 Dec · 1 left, 1 done'));
    expect(text, contains('✓ 9:00 am Stand-up'));
    expect(text, contains('○ Call mom'));
  });
}
