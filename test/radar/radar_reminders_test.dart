import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/core/radar/radar_parser.dart';
import 'package:ascent/core/radar/radar_reminders.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 15, 14);

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<List<Reminder>> reminders() => db.select(db.reminderTable).get();

  test('a monthly mandate rings the morning before, repeating, once', () async {
    final radar = RadarReminders(db, clock: () => now);
    // Found in last month's message: its next date is worked out from now.
    final found = RadarSignal(
      kind: RadarKind.mandate,
      merchant: 'Anthropic',
      amountMinor: 239900,
      dueDate: DateTime(2026, 11, 20),
      cycle: RadarCycle.monthly,
    );
    final id = await radar.take(found, receivedAt: DateTime(2026, 11, 20));
    expect(id, isNotNull);
    final r = (await reminders()).single;
    expect(r.title, 'Anthropic · ₹2,399');
    expect(r.scheduledAt, DateTime(2026, 12, 19, 10));
    expect(r.repeatRule, 'monthly:19');
    expect(r.alarmEnabled, isTrue);

    // The same thing found again: no copy.
    expect(await radar.take(found, receivedAt: now), isNull);
    expect(await reminders(), hasLength(1));
  });

  test('past dues and old failures add nothing; a fresh failure rings soon',
      () async {
    final radar = RadarReminders(db, clock: () => now);
    expect(
      await radar.take(
        RadarSignal(
          kind: RadarKind.bill,
          merchant: 'Electricity',
          amountMinor: 124000,
          dueDate: DateTime(2026, 12, 1),
        ),
        receivedAt: DateTime(2026, 11, 25),
      ),
      isNull,
    );
    expect(
      await radar.take(
        RadarSignal(
          kind: RadarKind.failedPayment,
          merchant: 'A payment',
          dueDate: DateTime(2026, 12, 10),
          cardLast4: '9469',
        ),
        receivedAt: DateTime(2026, 12, 10),
      ),
      isNull,
    );
    await radar.take(
      RadarSignal(
        kind: RadarKind.failedPayment,
        merchant: 'A payment',
        dueDate: DateTime(2026, 12, 15),
        cardLast4: '9469',
      ),
      receivedAt: now,
    );
    final r = (await reminders()).single;
    expect(r.title, 'Payment failed · card 9469');
    expect(r.scheduledAt, now.add(const Duration(minutes: 10)));
  });

  test('the money engine hands set-aside messages to the radar', () async {
    final found = <RadarSignal>[];
    final engine = FinEngine(
      db,
      onRadar: (s, at) async => found.add(s),
      clock: () => now,
    );
    final res = await engine.ingest(
      FinRawInput(
        source: FinSource.sms,
        sourceRecordId: 'sms-1',
        sender: 'VM-HDFCBK',
        body:
            'Rs 649.00 will be debited from your HDFC Bank Card ending 9469 '
            'towards NETFLIX on 18-Dec-26.',
        receivedAt: now,
      ),
    );
    expect(res.outcome, FinOutcome.ignored);
    expect(found.single.merchant, 'Netflix');
    expect(found.single.kind, RadarKind.preDebit);
  });
}
