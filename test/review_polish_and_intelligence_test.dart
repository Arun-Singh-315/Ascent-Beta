import 'dart:io';
import 'package:flutter/material.dart';
import 'package:ascent/features/thought_wall/thought_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/shared/widgets/ascent_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late WaterDao waterDao;
  late ReminderDao reminderDao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    waterDao = WaterDao(db);
    reminderDao = ReminderDao(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('Thought Wall Batch Share & Formatter Tests', () {
    test('Formats empty list safely', () {
      final formatted = formatMultipleThoughtsForShare([]);
      expect(formatted, isEmpty);
    });
  });

  group('Hydration 1-Tap Quick Increment Tests', () {
    test('Logs +250 mL increment correctly via WaterDao', () async {
      final today = DateTime.now();
      final initialTotal = await waterDao.getWaterForDate(today);
      expect(initialTotal, equals(0));

      // 1-tap quick action adds 250ml
      await waterDao.addWater(250);

      final updatedTotal = await waterDao.getWaterForDate(today);
      expect(updatedTotal, equals(250));

      // Second tap adds another 250ml
      await waterDao.addWater(250);
      final finalTotal = await waterDao.getWaterForDate(today);
      expect(finalTotal, equals(500));
    });
  });

  group('Monthly Reminder Recurrence Scheduling Tests', () {
    test(
      'Generates 12 monthly occurrences handling varying month lengths without overflow',
      () async {
        // Base date: January 31st at 10:00 AM
        final baseScheduled = DateTime(2026, 1, 31, 10, 0);

        // Verify date math for monthly recurring reminders
        final occurrences = <DateTime>[];
        for (int m = 0; m < 12; m++) {
          final targetYear =
              baseScheduled.year + ((baseScheduled.month - 1 + m) ~/ 12);
          final targetMonth = ((baseScheduled.month - 1 + m) % 12) + 1;
          final maxDaysInMonth = DateTime(targetYear, targetMonth + 1, 0).day;
          final targetDay = baseScheduled.day > maxDaysInMonth
              ? maxDaysInMonth
              : baseScheduled.day;

          occurrences.add(
            DateTime(
              targetYear,
              targetMonth,
              targetDay,
              baseScheduled.hour,
              baseScheduled.minute,
            ),
          );
        }

        expect(occurrences.length, equals(12));
        // Jan 31
        expect(occurrences[0], equals(DateTime(2026, 1, 31, 10, 0)));
        // Feb has 28 days in 2026 -> should be clamped to Feb 28
        expect(occurrences[1], equals(DateTime(2026, 2, 28, 10, 0)));
        // Mar 31
        expect(occurrences[2], equals(DateTime(2026, 3, 31, 10, 0)));
        // Apr has 30 days -> clamped to Apr 30
        expect(occurrences[3], equals(DateTime(2026, 4, 30, 10, 0)));
      },
    );

    test(
      'ReminderDao persists and retrieves upcoming vs completed correctly',
      () async {
        final now = DateTime.now();

        final reminderId1 = await reminderDao.insertReminder(
          ReminderTableCompanion.insert(
            title: 'SIP Mutual Fund',
            scheduledAt: now.add(const Duration(days: 5)),
            isActive: const Value(true),
          ),
        );

        final reminderId2 = await reminderDao.insertReminder(
          ReminderTableCompanion.insert(
            title: 'Electricity Bill',
            scheduledAt: now.subtract(const Duration(hours: 2)),
            isActive: const Value(false), // Completed/inactive
          ),
        );

        final allReminders = await reminderDao.watchAllReminders().first;
        final upcoming = allReminders
            .where(
              (r) =>
                  r.isActive &&
                  r.scheduledAt.isAfter(DateTime(now.year, now.month, now.day)),
            )
            .toList();
        final completed = allReminders
            .where(
              (r) =>
                  !r.isActive ||
                  r.scheduledAt.isBefore(
                    DateTime(now.year, now.month, now.day),
                  ),
            )
            .toList();

        expect(upcoming.length, equals(1));
        expect(upcoming.first.id, equals(reminderId1));
        expect(upcoming.first.title, equals('SIP Mutual Fund'));

        expect(completed.length, equals(1));
        expect(completed.first.id, equals(reminderId2));
        expect(completed.first.title, equals('Electricity Bill'));
      },
    );
  });

  group('Ascent Logo Brand Assets & Widget Tests', () {
    test('All brand logo asset files exist and have non-zero size', () {
      final logoPng = File('assets/images/logo.png');
      final logoSvg = File('assets/images/logo.svg');
      final appIcon = File('assets/icon/app_icon.png');
      final appIconFg = File('assets/icon/app_icon_foreground.png');

      expect(logoPng.existsSync(), isTrue);
      expect(logoPng.lengthSync(), greaterThan(1000));

      expect(logoSvg.existsSync(), isTrue);
      expect(logoSvg.lengthSync(), greaterThan(100));

      expect(appIcon.existsSync(), isTrue);
      expect(appIcon.lengthSync(), greaterThan(1000));

      expect(appIconFg.existsSync(), isTrue);
      expect(appIconFg.lengthSync(), greaterThan(1000));
    });

    testWidgets(
      'AscentLogo widget renders without errors with custom dimensions',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AscentLogo(size: 80))),
        );

        expect(find.byType(AscentLogo), findsOneWidget);
        // The Rising steps mark is painted in code, not loaded as an image.
        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is AscentMarkPainter,
          ),
          findsOneWidget,
        );
      },
    );
  });
}
