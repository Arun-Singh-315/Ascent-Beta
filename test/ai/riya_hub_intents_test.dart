import 'package:ascent/core/ai/riya_capabilities.dart';
import 'package:ascent/core/ai/riya_intents.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Riya asks confirmation & connects "delhi" to Travel instead of Todo', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final resolver = RiyaIntentResolver(
      db,
      clock: () => DateTime(2026, 12, 25, 18, 0),
    );

    final res = await resolver.resolve('delhi');
    expect(res, isNotNull);
    expect(res!.command, isNull);
    expect(res.options, contains('Plan trip to Delhi'));
    expect(res.options, contains('Upload ticket PDF'));
    expect(res.options, contains('Add as a Todo instead'));

    final pick = await resolver.resolve('Plan trip to Delhi');
    expect(pick?.command?.id, 'navigation.open');
    expect(pick?.command?.arguments['route'], '/travel/v2/basics?name=Delhi');
    // Must pass RiyaExecutor validation allowlist!
    RiyaExecutor(db).validate(pick!.command!);
  });

  test('Riya finds existing saved trip in DB and offers to open it', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime(2026, 12, 25, 18, 0);
    await db.into(db.tripTable).insert(
      TripTableCompanion.insert(
        id: 'trip_delhi_1',
        name: 'Delhi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final resolver = RiyaIntentResolver(db, clock: () => now);

    final res = await resolver.resolve('delhi');
    expect(res, isNotNull);
    expect(res!.command, isNull);
    expect(res.message, contains('Delhi'));
    expect(res.options, contains('Open Delhi trip'));

    final open = await resolver.resolve('Open Delhi trip');
    expect(open?.command?.id, 'navigation.open');
    expect(
      open?.command?.arguments['route'],
      '/travel/v2/bookings?id=trip_delhi_1',
    );
    RiyaExecutor(db).validate(open!.command!);
  });

  test('Riya connects promises, medicine, vault & money instead of making todos', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final resolver = RiyaIntentResolver(
      db,
      clock: () => DateTime(2026, 12, 25, 18, 0),
    );

    final med = await resolver.resolve('my medicine doses');
    expect(med?.command, isNull);
    expect(med?.options, contains('Open Medicine'));

    final vault = await resolver.resolve('passport copy');
    expect(vault?.command, isNull);
    expect(vault?.options, contains('Open Travel'));

    final money = await resolver.resolve('check budget');
    expect(money?.command, isNull);
    expect(money?.options, contains('Open Money'));

    final openMoney = await resolver.resolve('Open Money');
    expect(openMoney?.command?.id, 'navigation.open');
    expect(openMoney?.command?.arguments['route'], '/money');
  });
}
