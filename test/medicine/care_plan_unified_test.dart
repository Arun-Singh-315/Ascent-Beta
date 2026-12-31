import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/care_repository.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/care_plans_view.dart';
import 'package:ascent/features/medicine/medicine_screen.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test(
    'CareRepository links medicines, lists all records & deletes safely with Undo',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = CareRepository(db);
      final meds = MedicineService(db, syncAlerts: false);

      final planId = await repo.savePlan(
        title: 'Thyroid care',
        person: 'Arun',
        clinician: 'Dr. Mehta',
        notes: 'Ask about TSH trend',
        nextVisit: DateTime.now().add(const Duration(days: 3)),
      );
      final medId = await meds.addMedicine(
        name: 'Thyronorm',
        dosage: '50 mcg',
        scheduledTimes: const ['07:00'],
        durationDays: 90,
        startDate: DateTime.now(),
      );

      await repo.linkMedicineToPlan(medId, planId);
      expect((await db.medicineDao.getMedicineById(medId))?.carePlanId, planId);

      await repo.addRecord(
        planId: planId,
        title: 'November TSH',
        notes: '2.4 mIU/L',
        recordedAt: DateTime.now(),
      );
      expect(await repo.watchAllRecords().first, hasLength(1));

      final restore = await repo.deletePlanWithUndo(planId);
      expect(await repo.watchPlans().first, isEmpty);
      expect(await repo.watchAllRecords().first, isEmpty);
      // Medicine remains safe and active in Everyday care.
      final medAfter = await db.medicineDao.getMedicineById(medId);
      expect(medAfter?.isActive, isTrue);
      expect(medAfter?.carePlanId, isNull);

      await restore();
      expect(await repo.watchPlans().first, hasLength(1));
      expect(await repo.watchAllRecords().first, hasLength(1));
      expect((await db.medicineDao.getMedicineById(medId))?.carePlanId, planId);
    },
  );

  testWidgets(
    'Care Plan renders unified Today | Plans | Records tabs with Everyday care',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final meds = MedicineService(db, syncAlerts: false);
      final repo = CareRepository(db);

      await tester.runAsync(() async {
        await meds.addMedicine(
          name: 'Homeopathy Drops 1',
          dosage: '15 drops',
          scheduledTimes: const ['08:00', '14:00', '20:00'],
          durationDays: 30,
          startDate: DateTime.now(),
          system: 'homeopathy',
        );
        final planId = await repo.savePlan(
          title: 'Heart check',
          person: 'Arun',
          clinician: 'Dr. Rao',
          notes: 'Bring old ECG',
          nextVisit: DateTime.now().add(const Duration(days: 2)),
        );
        await repo.addRecord(
          planId: planId,
          title: 'Lipid panel',
          notes: 'All normal',
          recordedAt: DateTime.now(),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            medicineServiceProvider.overrideWithValue(meds),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const MedicineScreen(),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }

      expect(find.text('Care Plan'), findsOneWidget);
      expect(find.text('CARE PLAN'), findsOneWidget);
      expect(find.textContaining('Next visit · Heart check'), findsOneWidget);

      // Switch to Plans tab -> sees active plan + Everyday care.
      await tester.tap(find.byKey(const ValueKey('medicine_view_plans')));
      await tester.pumpAndSettle();
      expect(find.text('Heart check'), findsOneWidget);
      expect(find.text('Ungrouped medicines'), findsOneWidget);

      // Switch to Records tab -> sees Lipid panel across plans.
      await tester.tap(find.byKey(const ValueKey('medicine_view_records')));
      await tester.pumpAndSettle();
      expect(find.text('Lipid panel'), findsOneWidget);

      // Open CarePlanScreen directly -> sees Link existing & Delete.
      await tester.tap(find.byKey(const ValueKey('medicine_view_plans')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heart check'));
      await tester.pumpAndSettle();
      expect(find.byType(CarePlanScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('care_plan_link_existing')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('care_plan_delete')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byKey(const ValueKey('care_plan_delete')), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
