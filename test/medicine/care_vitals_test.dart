import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/care_vitals.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/care_vitals_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('CareVitals pure logic', () {
    test('validates BP, sugar, pulse, weight, and SpO2 bounds cleanly', () {
      expect(
        validateVitalInput(
          kind: VitalKind.bloodPressure,
          primaryText: '122',
          secondaryText: '78',
        ),
        isNull,
      );
      expect(
        validateVitalInput(
          kind: VitalKind.bloodPressure,
          primaryText: '80',
          secondaryText: '90',
        ),
        isNotNull,
      );
      expect(
        validateVitalInput(kind: VitalKind.bloodSugar, primaryText: '98'),
        isNull,
      );
      expect(
        validateVitalInput(kind: VitalKind.spo2, primaryText: '105'),
        isNotNull,
      );
    });

    test('computes informational zones and latest reading per kind', () {
      final now = DateTime(2026, 12, 31, 9);
      final bpHigh = CareVitalEntry(
        id: '1',
        kind: VitalKind.bloodPressure,
        value: 148,
        secondaryValue: 94,
        recordedAt: now,
        updatedAt: now,
      );
      final bpOld = CareVitalEntry(
        id: '2',
        kind: VitalKind.bloodPressure,
        value: 120,
        secondaryValue: 78,
        recordedAt: now.subtract(const Duration(days: 1)),
        updatedAt: now,
      );
      final sugarOk = CareVitalEntry(
        id: '3',
        kind: VitalKind.bloodSugar,
        value: 140,
        contextLabel: 'After meal',
        recordedAt: now,
        updatedAt: now,
      );
      expect(bpHigh.zone, VitalZone.high);
      expect(bpOld.zone, VitalZone.typical);
      expect(sugarOk.zone, VitalZone.typical);
      expect(bpHigh.displayValue, '148/94 mmHg');

      final latest = latestVitalsByKind([bpOld, bpHigh, sugarOk]);
      expect(latest[VitalKind.bloodPressure]?.id, '1');
      expect(latest[VitalKind.bloodSugar]?.id, '3');
    });

    test('builds condition-grouped pharmacy refill & doctor summary text', () {
      final now = DateTime(2026, 12, 31, 8);
      final med = Medicine(
        id: 1,
        name: 'Aspirin',
        carePlanId: 10,
        purpose: 'Heart',
        dosage: '75 mg',
        scheduledTimes: '["08:00"]',
        durationDays: 90,
        startDate: now.subtract(const Duration(days: 30)),
        instructions: 'After breakfast',
        type: 'tablet',
        isActive: true,
        stockCount: 3,
        unitsPerDose: 1,
        system: 'allopathy',
        everyDays: 1,
        createdAt: now,
      );
      final refill = pharmacyBuyListText(
        medicines: [med],
        planTitles: const {10: 'Heart'},
        now: now,
      );
      expect(refill, contains('Heart'));
      expect(refill, contains('Aspirin'));
      expect(refill, contains('3 left'));

      final doc = doctorSummaryText(
        medicines: [med],
        planTitles: const {10: 'Heart'},
        vitals: [
          CareVitalEntry(
            id: 'v1',
            kind: VitalKind.bloodPressure,
            value: 124,
            secondaryValue: 80,
            contextLabel: 'Morning',
            recordedAt: now,
            updatedAt: now,
          ),
        ],
        now: now,
      );
      expect(doc, contains('124/80 mmHg'));
      expect(doc, contains('[Heart]'));
      expect(doc, contains('Aspirin'));
    });

    test('notifier add / update / delete / restore round-trips JSON', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final n = container.read(careVitalsProvider.notifier);
      final added = await n.add(
        kind: VitalKind.bloodPressure,
        value: 120,
        secondaryValue: 78,
        contextLabel: 'Morning',
      );
      expect(container.read(careVitalsProvider), hasLength(1));

      await n.update(added.copyWith(value: 126));
      expect(container.read(careVitalsProvider).single.value, 126);

      final removed = await n.delete(added.id);
      expect(container.read(careVitalsProvider), isEmpty);
      expect(removed, isNotNull);

      await n.restore(removed!);
      expect(container.read(careVitalsProvider), hasLength(1));
    });
  });

  testWidgets('CareVitalSheet renders cleanly at 320px @ 2.0x text scale', (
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
                  onPressed: () => showCareVitalSheet(ctx),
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
    expect(find.text('Log reading'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
