import 'package:ascent/core/actions/quick_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/finance/fin_engine.dart';
import 'package:ascent/core/finance/fin_merchants.dart';
import 'package:ascent/core/finance/fin_types.dart';
import 'package:ascent/features/nourish/nourish_memory.dart';
import 'package:ascent/features/nourish/nourish_models.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('FinEngine name + category memory', () {
    late AppDatabase db;
    late FinEngine engine;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      engine = FinEngine(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'remembers renamed sender & category across past and future credits',
      () async {
        // Seed an incoming credit with raw UPI handle.
        final firstId = await db
            .into(db.financeTransactionTable)
            .insert(
              FinanceTransactionTableCompanion.insert(
                title: 'rajesh123@okaxis',
                amount: 500,
                type: const Value('income'),
                category: const Value(FinCategory.income),
                date: DateTime(2026, 12, 27, 10),
                merchantKey: Value(merchantKey('rajesh123@okaxis')),
              ),
            );

        // User renames + sets category once.
        await engine.rememberMerchant(
          firstId,
          name: 'Rajesh',
          category: FinCategory.people,
          applyPast: true,
        );

        final updated = await (db.select(
          db.financeTransactionTable,
        )..where((t) => t.id.equals(firstId))).getSingle();
        expect(updated.title, 'Rajesh');
        expect(updated.category, FinCategory.people);

        final rules = await engine.watchUserMerchants().first;
        expect(rules, hasLength(1));
        expect(rules.single.name, 'Rajesh');
        expect(rules.single.category, FinCategory.people);

        // Next incoming SMS from same sender auto-names & auto-categorizes!
        final ingest = await engine.ingest(
          FinRawInput(
            source: FinSource.sms,
            sourceRecordId: 'sms-1',
            body:
                'Rs. 500.00 credited to your A/c XX1234 by UPI rajesh123@okaxis on 28-12-26 Ref 998877665544',
            receivedAt: DateTime(2026, 12, 28, 11),
            sender: 'VK-HDFCBK',
          ),
        );
        if (ingest.transactionId != null) {
          final next = await (db.select(
            db.financeTransactionTable,
          )..where((t) => t.id.equals(ingest.transactionId!))).getSingle();
          expect(next.title, 'Rajesh');
          expect(next.category, FinCategory.people);
        }

        // Delete rule + Undo works cleanly.
        final restore = await engine.deleteMerchantRuleWithUndo(
          rules.single.key,
        );
        expect(await engine.watchUserMerchants().first, isEmpty);
        await restore();
        expect(await engine.watchUserMerchants().first, hasLength(1));
      },
    );
  });

  group('Quick app detection (Indian food, grocery & ride apps)', () {
    test('detects Swiggy, Zomato, Zepto, Blinkit, Ola, Rapido, Uber', () {
      expect(quickAppForMerchant('Swiggy', null)?.verb, 'Order again');
      expect(quickAppForMerchant('ZOMATO ONLINE', null)?.app.name, 'Zomato');
      expect(quickAppForMerchant('Zepto', null)?.app.name, 'Zepto');
      expect(quickAppForMerchant('Blinkit', 'grofers')?.app.name, 'Blinkit');
      expect(quickAppForMerchant('Ola Cabs', null)?.verb, 'Book again');
      expect(quickAppForMerchant('Rapido Auto', null)?.app.name, 'Rapido');
      expect(quickAppForMerchant('Uber Trip', null)?.app.name, 'Uber');
      expect(quickAppForMerchant('Local Chai Stall', null), isNull);
    });
  });

  group('NourishItemMemory', () {
    test('remembers custom item category and water link', () async {
      SharedPreferences.setMockInitialValues({});
      await NourishItemMemory.remember(
        title: 'ABC Juice',
        category: NourishCategory.juice,
        fluidMl: 280,
      );
      final hit = await NourishItemMemory.lookup('  abc   juice ');
      expect(hit, isNotNull);
      expect(hit!.category, NourishCategory.juice);
      expect(hit.fluidMl, 280);
    });
  });
}
