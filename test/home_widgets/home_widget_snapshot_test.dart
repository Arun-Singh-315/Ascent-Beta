import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/home_widgets/home_widget_snapshot.dart';
import 'package:ascent/features/home_widgets/home_widget_sync.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 6, 9);

  TodayActivityItem thing(
    String id,
    int hour, {
    bool done = false,
    String source = 'task',
  }) => TodayActivityItem(
    id: id,
    title: id,
    sourceType: source,
    status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
    elapsedSecondsToday: 0,
    linkedTaskId: id.hashCode,
    categoryTag: 'Task',
    kind: ActivityKind.todo,
    plannedDate: DateTime(2026, 12, 6, hour),
    scheduledTime: DateTime(2026, 12, 6, hour),
  );

  Map<String, Object?> snap(List<TodayActivityItem> items, {int water = 0}) =>
      homeWidgetSnapshot(
        activities: items,
        reminders: const [],
        hasLiveSession: false,
        waterMl: water,
        waterGoalMl: 2000,
        now: now,
      );

  test('an empty day invites planning', () {
    final s = snap(const []);
    expect(s['day'], '2026-12-06');
    expect((s['now'] as Map)['title'], 'Your day is wide open');
    expect((s['today'] as Map)['summary'], 'Nothing planned');
  });

  test('Now and Then match Home; Today lists open things first', () {
    final s = snap([
      thing('Breakfast', 8, done: true),
      thing('Gym', 10),
      thing('Call mom', 18),
    ]);
    final now = s['now'] as Map;
    expect(now['eyebrow'], 'Up next');
    expect(now['title'], 'Gym');
    expect(now['meta'], '10:00 AM  ·  Then: Call mom · 6:00 PM');
    final today = s['today'] as Map;
    expect(today['summary'], '2 left · 1 done');
    expect(
      [for (final r in today['rows'] as List) r['title']],
      ['Gym', 'Call mom', 'Breakfast'],
    );
  });

  test('Today shows at most 4 rows and counts the rest; doses stay out', () {
    final s = snap([
      for (var h = 10; h < 17; h++) thing('Thing $h', h),
      thing('Iron', 11, source: 'medicine'),
    ]);
    final today = s['today'] as Map;
    expect(today['rows'] as List, hasLength(homeWidgetRows));
    expect(today['more'], 3);
    expect(today['summary'], '7 left');
  });

  test(
    'water taps from the widget are logged at the time they were made',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final at = DateTime(2026, 12, 6, 7, 30);
      final n = await logWidgetWater(db.waterDao, [
        {'ml': 250, 'at': at.millisecondsSinceEpoch},
        {'ml': 0, 'at': at.millisecondsSinceEpoch},
        'junk',
      ]);
      expect(n, 1);
      final logs = await db.select(db.waterLogTable).get();
      expect(logs.single.amountMl, 250);
      expect(logs.single.timestamp, at);
    },
  );

  test('widget links open real screens', () {
    expect(
      NotificationService.destinationForPayload('/home?mode=capture'),
      '/home?mode=capture',
    );
    expect(
      NotificationService.destinationForPayload('/hydration'),
      '/hydration',
    );
  });
}
