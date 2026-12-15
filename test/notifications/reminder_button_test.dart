import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:ascent/core/notifications/reminder_button.dart';
import 'package:ascent/features/reminders/remind_later_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> remind({int? task, String? repeat}) =>
      db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Call mom',
          scheduledAt: DateTime.now().subtract(const Duration(minutes: 1)),
          linkedTaskId: Value(task),
          repeatRule: Value(repeat),
        ),
      );

  test('Done finishes the reminder and its to-do, once', () async {
    final task = await db.taskDao.insertTask(
      TaskTableCompanion.insert(title: 'Call mom'),
    );
    final id = await remind(task: task);
    final synced = <int>[];
    Future<void> sync(int id) async => synced.add(id);
    expect(await finishReminder(db, id, sync: sync), isTrue);
    expect(
      (await db.taskDao.getTaskById(task))!.actualCompletedDate,
      isNotNull,
    );
    expect((await db.reminderDao.getReminderById(id))!.isActive, isFalse);
    expect(synced, [id]);
    expect(await finishReminder(db, id, sync: sync), isFalse);
  });

  test('Done on a repeating reminder moves it to its next time', () async {
    final id = await remind(repeat: 'daily');
    await finishReminder(db, id, sync: (_) async {});
    final row = (await db.reminderDao.getReminderById(id))!;
    expect(row.isActive, isTrue);
    expect(row.scheduledAt.isAfter(DateTime.now()), isTrue);
  });

  test('the buttons and where Later goes', () {
    expect(reminderDoneId('reminder_done:42'), 42);
    expect(reminderDoneId('medicine_taken'), isNull);
    for (final about in [
      {'reminder': '42'},
      {'logIds': '1,2'},
      {'checkin': '3', 'at': '100', 'occ': 'a:1'},
    ]) {
      final route = remindLaterRoute(about: about);
      final to = NotificationService.destinationForPayload(route);
      expect(Uri.parse(to).path, remindLaterPath);
      expect(Uri.parse(to).queryParameters, about);
    }
    // Several doses open Medicine, not Home.
    expect(
      NotificationService.destinationForPayload('/medicine?logIds=1,2&logId=1'),
      startsWith('/medicine'),
    );
  });

  for (final about in [
    {'reminder': '1'},
    {'checkin': '3', 'at': '100'},
  ]) {
    testWidgets('Later fits a small phone with large text: $about', (t) async {
      t.view.physicalSize = const Size(320, 560);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: RemindLaterScreen(about: about),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(
        find.text(about.containsKey('checkin') ? 'Skip it' : '1 hour'),
        findsOneWidget,
      );
    });
  }
}
