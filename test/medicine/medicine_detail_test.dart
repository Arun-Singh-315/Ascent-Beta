import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_moments.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/medicine_screen.dart';
import 'package:ascent/features/medicine/medicine_today.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AppDatabase> open(
    WidgetTester t,
    Future<void> Function(MedicineService s) seed, {
    double scale = 1,
    double width = 390,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final service = MedicineService(db, syncAlerts: false);
    await t.runAsync(() => seed(service));
    t.view.physicalSize = Size(width, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          medicineServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const MedicineScreen(),
        ),
      ),
    );
    await settle(t);
    await t.tap(key('medicine_view_plans'));
    await settle(t);
    if (key('care_plans_mode_all').evaluate().isNotEmpty) {
      await t.tap(key('care_plans_mode_all'));
      await settle(t);
    }
    return db;
  }

  Future<void> close(WidgetTester t, AppDatabase db) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(db.close);
  }

  Future<int> add(
    MedicineService s,
    String name, {
    int days = 30,
    int ago = 0,
    int every = 1,
    int? stock,
    List<String> times = const ['00:00'],
  }) => s.addMedicine(
    name: name,
    dosage: '1 tablet',
    scheduledTimes: times,
    durationDays: days,
    startDate: DateTime.now().subtract(Duration(days: ago)),
    everyDays: every,
    stockCount: stock,
  );

  test('which days a medicine is taken on', () {
    Medicine m({int every = 7, int days = 28, bool active = true}) => Medicine(
      id: 1,
      name: 'x',
      purpose: '',
      dosage: '1',
      scheduledTimes: '["08:00"]',
      durationDays: days,
      startDate: DateTime(2026, 12, 1),
      instructions: '',
      type: 'tablet',
      isActive: active,
      unitsPerDose: 1,
      system: 'allopathy',
      everyDays: every,
      createdAt: DateTime(2026),
    );
    expect(takenWithin(m(), DateTime(2026, 12, 8, 23)), isTrue);
    expect(takenWithin(m(), DateTime(2026, 12, 9)), isFalse);
    expect(takenWithin(m(), DateTime(2026, 12, 9), days: 7), isTrue);
    expect(takenWithin(m(), DateTime(2026, 11, 30)), isFalse);
    expect(takenWithin(m(days: 5), DateTime(2026, 12, 8)), isFalse);
    expect(takenWithin(m(active: false), DateTime(2026, 12, 8)), isFalse);
    expect(hasEnded(m(days: 5), DateTime(2026, 12, 5, 23)), isFalse);
    expect(hasEnded(m(days: 5), DateTime(2026, 12, 6)), isTrue);
  });

  testWidgets('one sentence, one action, filters for a long list', (t) async {
    final now = DateTime.now();
    final dueSlot =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final db = await open(t, (s) async {
      await add(s, 'Iron', stock: 2, times: [dueSlot]);
      await add(s, 'Vitamin D3', every: 7, ago: 1);
      await add(s, 'Old one', days: 3, ago: 40);
      for (final n in ['Zinc', 'B12', 'Calcium']) {
        await add(s, n, every: 7, ago: 1);
      }
    });
    expect(
      find.textContaining('You take 5 medicines.'),
      findsOneWidget,
      reason: 'the ended one is not counted',
    );
    expect(find.textContaining('Iron runs out'), findsOneWidget);
    expect(find.text('Iron'), findsOneWidget);
    expect(find.text('Old one'), findsNothing, reason: 'ended starts folded');
    await t.tap(key('medicine_show_today'));
    await settle(t);
    expect(find.text('Vitamin D3'), findsNothing);
    await t.tap(key('medicine_show_week'));
    await settle(t);
    expect(find.text('Vitamin D3'), findsOneWidget);
    await t.tap(key('medicine_show_low'));
    await settle(t);
    expect(find.text('Iron'), findsOneWidget);
    expect(find.text('Vitamin D3'), findsNothing);
    // Midnight's dose is always due by now.
    await t.tap(key('medicine_take_due'));
    await settle(t);
    expect(key('medicine_take_due'), findsNothing);
    final logs = (await t.runAsync(
      () => db.select(db.medicineLogTable).get(),
    ))!;
    expect(logs.where((l) => l.isTaken), hasLength(1));
    await close(t, db);
  });

  testWidgets('its own page: history by month, archive, delete and Undo', (
    t,
  ) async {
    late int id;
    final db = await open(t, (s) async {
      id = await add(s, 'Iron', days: 60, ago: 20);
      final logs = await s.db.select(s.db.medicineLogTable).get();
      await s.toggleDose(logs.first.id, true);
      await (s.db.update(
        s.db.medicineLogTable,
      )..where((l) => l.id.equals(logs[1].id))).write(
        const MedicineLogTableCompanion(
          isTaken: Value(true),
          skipReason: Value('Fasting'),
        ),
      );
    });
    await t.tap(key('medicine_row_$id'));
    await settle(t);
    // 21 past doses; a skipped one isn't counted as taken.
    expect(find.text('1/21'), findsNWidgets(2));
    expect(find.text('Days taken'), findsOneWidget);
    expect(find.text('21/60'), findsOneWidget);
    await t.tap(key('medicine_archive'));
    await settle(t);
    expect(find.text('Paused'), findsOneWidget);
    expect(key('medicine_detail_summary'), findsOneWidget);
    await t.tap(key('medicine_delete'));
    await settle(t);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(key('medicine_detail'), findsNothing);
    Future<int> count() async =>
        (await t.runAsync(() => db.select(db.medicineTable).get()))!.length;
    expect(await count(), 0);
    for (
      var i = 0;
      i < 20 && find.text('Iron removed').evaluate().isEmpty;
      i++
    ) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Undo').last);
    await settle(t);
    expect(await count(), 1);
    await close(t, db);
  });

  for (final n in [0, 1, 10, 500]) {
    testWidgets('$n medicines stay readable', (t) async {
      final db = await open(
        t,
        (s) async {
          await s.db.batch(
            (b) => b.insertAll(s.db.medicineTable, [
              for (var i = 0; i < n; i++)
                MedicineTableCompanion.insert(
                  name: 'Medicine $i with quite a long name',
                  dosage: '1 tablet',
                  scheduledTimes: '["08:00","20:00"]',
                  startDate: DateTime.now(),
                ),
            ]),
          );
        },
        scale: 2,
        width: 320,
      );
      expect(t.takeException(), isNull);
      if (n > 0) {
        expect(find.text('Your medicines'), findsOneWidget);
        expect(find.text('$n'), findsWidgets);
      }
      final rows = find.byWidgetPredicate(
        (w) => '${w.key}'.contains('medicine_row_'),
      );
      expect(rows.evaluate().length, lessThanOrEqualTo(5));
      await close(t, db);
    });
  }

  test('medicine words: time until, and the shelf in a sentence', () {
    final now = DateTime(2026, 12, 20, 18, 10);
    expect(doseIn('18:30', now), 'in 20 min');
    expect(doseIn('19:30', now), 'in 1 h 20 min');
    expect(doseIn('21:30', now), 'in 3 h');
    expect(doseIn('08:00', now), 'now');
    expect(
      shelfLine(taking: 1, left: 0, low: const []),
      'You take 1 medicine. Nothing is running low.',
    );
    expect(
      shelfLine(taking: 3, left: 2, low: const [('Iron', 1)]),
      'You take 3 medicines. 2 doses left today. Iron runs out tomorrow.',
    );
  });
}
