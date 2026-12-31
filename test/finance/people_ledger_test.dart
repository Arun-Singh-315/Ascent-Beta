import 'package:ascent/core/finance/people_ledger.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/money/people_ledger_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PeopleLedger pure logic', () {
    test('computes owedToMe, iOwe, net and partial settlement cleanly', () {
      final now = DateTime(2026, 12, 31);
      final entries = [
        LedgerEntry(
          id: '1',
          person: 'Friend A',
          direction: LedgerDirection.lent,
          amountMinor: 150000,
          settledMinor: 50000,
          createdAt: now,
          updatedAt: now,
        ),
        LedgerEntry(
          id: '2',
          person: 'Friend B',
          direction: LedgerDirection.borrowed,
          amountMinor: 40000,
          createdAt: now,
          updatedAt: now,
        ),
        LedgerEntry(
          id: '3',
          person: 'Friend C',
          direction: LedgerDirection.lent,
          amountMinor: 80000,
          settledMinor: 80000,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final net = peopleNetSummary(entries);
      expect(net.owedToMeMinor, 100000);
      expect(net.iOweMinor, 40000);
      expect(net.netMinor, 60000);
      expect(knownLedgerPeople(entries), ['Friend A', 'Friend B', 'Friend C']);
    });

    test('JSON round-trip and due formatting work accurately', () {
      final now = DateTime(2026, 12, 31);
      final entry = LedgerEntry(
        id: 'x1',
        person: 'Colleague',
        direction: LedgerDirection.lent,
        amountMinor: 250000,
        note: 'Dinner split',
        dueDate: DateTime(2027, 1, 2),
        createdAt: now,
        updatedAt: now,
      );
      final decoded = LedgerEntry.fromJson(entry.toJson());
      expect(decoded.person, 'Colleague');
      expect(decoded.remainingMinor, 250000);
      expect(decoded.note, 'Dinner split');
      expect(formatLedgerDueShort(decoded.dueDate!, now), 'In 2 days');
      expect(formatLedgerDueShort(now, now), 'Due today');
      expect(
        formatLedgerDueShort(now.subtract(const Duration(days: 2)), now),
        '2 days overdue',
      );
    });

    test(
      'notifier supports add, partial settle, delete, and restore',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(container.dispose);

        final n = container.read(peopleLedgerProvider.notifier);
        final entry = await n.add(
          person: 'Roommate',
          direction: LedgerDirection.lent,
          amountMinor: 100000,
          note: 'Utilities',
        );
        expect(container.read(peopleLedgerProvider), hasLength(1));

        final before = await n.settle(entry.id, amountMinor: 40000);
        expect(before?.remainingMinor, 100000);
        expect(
          container.read(peopleLedgerProvider).single.remainingMinor,
          60000,
        );
        expect(container.read(peopleLedgerProvider).single.isSettled, isFalse);

        await n.settle(entry.id, amountMinor: 60000);
        expect(container.read(peopleLedgerProvider).single.isSettled, isTrue);

        final removed = await n.delete(entry.id);
        expect(container.read(peopleLedgerProvider), isEmpty);
        await n.restore(removed!);
        expect(container.read(peopleLedgerProvider), hasLength(1));
      },
    );
  });

  testWidgets('PeopleLedgerSheet renders cleanly at 320px @ 2.0x text scale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showPeopleLedgerSheet(ctx),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Add split / IOU'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
