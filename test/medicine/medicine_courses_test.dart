import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/care_repository.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/medicine/medicine_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Idle extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('courses fold; ended medicines start folded', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final medicine = MedicineService(db, syncAlerts: false);
    await t.runAsync(() async {
      final plan = await CareRepository(db).savePlan(
        title: 'Diabetes',
        person: 'My care',
        clinician: '',
        notes: '',
      );
      Future<int> add(String name, {int? planId}) => medicine.addMedicine(
        name: name,
        dosage: '10 mg',
        scheduledTimes: ['08:00'],
        durationDays: 30,
        startDate: DateTime.now(),
        carePlanId: planId,
      );
      await add('Metformin', planId: plan);
      await add('Glimepiride', planId: plan);
      await add('Thyroxine');
      final old = await medicine.addMedicine(
        name: 'Amoxicillin',
        dosage: '10 mg',
        scheduledTimes: ['08:00'],
        durationDays: 5,
        startDate: DateTime.now().subtract(const Duration(days: 10)),
      );
      await (db.update(db.medicineTable)..where((m) => m.id.equals(old))).write(
        const MedicineTableCompanion(isActive: Value(false)),
      );
    });
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          medicineServiceProvider.overrideWithValue(medicine),
          timeTrackingProvider.overrideWith(_Idle.new),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: const MedicineScreen(),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await t.tap(find.byKey(const ValueKey('medicine_view_plans')));
    await settle();
    await t.tap(find.byKey(const ValueKey('care_plans_mode_all')));
    await settle();

    expect(find.text('Diabetes'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('Your medicines'), findsOneWidget);
    expect(find.text('Ended'), findsOneWidget);
    expect(find.text('Metformin'), findsOneWidget);
    expect(find.text('Amoxicillin'), findsNothing, reason: 'ended is folded');

    await t.tap(find.byKey(const ValueKey('group_Diabetes')));
    await settle();
    expect(find.text('Metformin'), findsNothing);
    await t.tap(find.byKey(const ValueKey('group_Ended')));
    await settle();
    expect(find.text('Amoxicillin'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(db.close);
  });
}
