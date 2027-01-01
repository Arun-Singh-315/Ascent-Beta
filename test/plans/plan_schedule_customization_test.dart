import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/services/plan_collection_service.dart';
import 'package:ascent/features/plans/widgets/plan_schedule_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PlanCollectionService service;
  final now = DateTime(2027, 1, 1, 10, 0);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = PlanCollectionService(db, clock: () => now);
  });

  tearDown(() async {
    await db.close();
  });

  test('adjustSchedule updates time, recurrence, alert and duration', () async {
    final collectionId = await service.save(
      title: 'Morning focus track',
      requestId: 'req_1',
      items: [
        PlanItemDraft(
          title: 'Deep reading',
          at: DateTime(2027, 1, 2, 8, 0),
          recurrence: 'daily',
          endDate: DateTime(2027, 1, 31),
          alert: 'reminder',
          minutes: 30,
        ),
      ],
    );

    final updated = await service.adjustSchedule(
      collectionId,
      shiftMinutes: 30,
      recurrence: 'weekdays',
      alert: 'none',
      minutes: 45,
    );
    expect(updated, 1);

    final items = await service.watchItems(collectionId).first;
    expect(items, hasLength(1));
    final item = items.single;
    expect(item.at?.hour, 8);
    expect(item.at?.minute, 30);
    expect(item.recurrence, 'weekdays');
    expect(item.alert, 'none');
    expect(item.minutes, 45);
  });

  test('adjustSchedule rejects paused plans', () async {
    final collectionId = await service.save(
      title: 'Paused track',
      requestId: 'req_2',
      items: [
        PlanItemDraft(
          title: 'Stretch',
          at: DateTime(2027, 1, 2, 7, 30),
          recurrence: 'daily',
          endDate: DateTime(2027, 1, 31),
        ),
      ],
    );
    await service.setStatus(collectionId, 'paused');

    expect(
      () => service.adjustSchedule(collectionId, shiftMinutes: 15),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'adjustSchedule promotes once item to daily with 30-day end date',
    () async {
      final collectionId = await service.save(
        title: 'One-off turned daily',
        requestId: 'req_3',
        items: [
          PlanItemDraft(
            title: 'Evening walk',
            at: DateTime(2027, 1, 2, 18, 0),
            recurrence: 'once',
          ),
        ],
      );

      final updated = await service.adjustSchedule(
        collectionId,
        recurrence: 'daily',
      );
      expect(updated, 1);

      final item = (await service.watchItems(collectionId).first).single;
      expect(item.recurrence, 'daily');
      expect(item.endDate, isNotNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('PlanScheduleSheet fits 320 px at 2x (dark=$dark)', (t) async {
      t.view.physicalSize = const Size(320, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      late PlanCollectionView plan;
      await t.runAsync(() async {
        final id = await service.save(
          title: 'Evening habit loop',
          requestId: 'req_ui_$dark',
          items: [
            PlanItemDraft(
              title: 'Journal',
              at: DateTime(2027, 1, 2, 21, 0),
              recurrence: 'daily',
              endDate: DateTime(2027, 1, 31),
            ),
          ],
        );
        plan = (await service.watchCollections().first).firstWhere(
          (c) => c.id == id,
        );
      });

      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showPlanScheduleSheet(ctx, plan),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await t.tap(find.text('Open'));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('plan_schedule_time')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plan_schedule_repeat')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('plan_schedule_alert')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plan_schedule_duration')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('plan_schedule_apply')), findsOneWidget);
      expect(t.takeException(), isNull);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
