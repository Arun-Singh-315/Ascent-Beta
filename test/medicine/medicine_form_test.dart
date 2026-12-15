import 'dart:convert';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/entry/photo_text.dart';
import 'package:ascent/core/medicine/care_repository.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/services/voice_input.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/medicine_form_screen.dart';
import 'package:ascent/features/medicine/medicine_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Photo implements PhotoText {
  _Photo(this.text);
  final String? text;
  @override
  Future<String?> read({required bool camera}) async => text;
}

class _Voice implements VoiceInput {
  _Voice(this.words);
  final String? words;
  @override
  Future<bool> start({
    required void Function(String words) onText,
    required void Function() onDone,
  }) async {
    if (words == null) return false;
    onText(words!);
    onDone();
    return true;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  test('doses group by part of day', () {
    expect(partOfDay('06:30'), 'Morning');
    expect(partOfDay('13:00'), 'Afternoon');
    expect(partOfDay('18:15'), 'Evening');
    expect(partOfDay('22:00'), 'Night');
    expect(partOfDay('02:00'), 'Night');
  });

  Future<AppDatabase> pump(
    WidgetTester tester, {
    double scale = 1,
    Size size = const Size(390, 900),
    bool dark = false,
    String? photo,
    String? voice,
    Future<Medicine?> Function(AppDatabase db)? seed,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final medicine = seed == null
        ? null
        : await tester.runAsync(() => seed(db));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          medicineServiceProvider.overrideWithValue(
            MedicineService(db, syncAlerts: false),
          ),
          photoTextProvider.overrideWithValue(_Photo(photo)),
          voiceInputProvider.overrideWithValue(_Voice(voice)),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: MedicineFormScreen(medicine: medicine)),
        ),
      ),
    );
    return db;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> type(WidgetTester t, String field, String text) async {
    await t.enterText(
      find.descendant(of: key(field), matching: find.byType(EditableText)),
      text,
    );
    await t.pump();
  }

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pump();
    await t.tap(key(k));
    await t.pump();
  }

  Future<List<Medicine>> saved(WidgetTester t, AppDatabase db) async =>
      (await t.runAsync(() => db.select(db.medicineTable).get()))!;

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('type a prescription line and save it in one tap', (t) async {
    final db = await pump(t);
    await type(
      t,
      'medicine_line',
      'Dolo 650 twice a day after food for 5 days',
    );
    expect(find.text('Daily'), findsOneWidget);
    expect(find.text('8:30 am · 9:30 pm'), findsOneWidget);
    expect(find.text('650 mg tablet'), findsOneWidget);
    await tap(t, 'medicine_save');
    await settle(t);
    final m = (await saved(t, db)).single;
    expect(
      (m.name, m.dosage, m.durationDays),
      ('Dolo 650', '650 mg tablet', 5),
    );
    expect(jsonDecode(m.scheduledTimes), ['08:30', '21:30']);
    expect((m.instructions, m.purpose), ('After food', 'Fever and pain'));
    await close(t);
  });

  testWidgets('a name and a few chips; typing on keeps what was chosen', (
    t,
  ) async {
    final db = await pump(t);
    await type(t, 'medicine_line', 'Foobar');
    await tap(t, 'medicine_chip_times');
    await tap(t, 'medicine_slot_night');
    await tap(t, 'medicine_slot_morning');
    // The last time can't be taken away.
    await tap(t, 'medicine_slot_night');
    await tap(t, 'medicine_chip_days');
    await type(t, 'medicine_days_exact', '12');
    await tap(t, 'medicine_chip_food');
    await tap(t, 'medicine_food_before');
    await type(t, 'medicine_line', 'Foobarin');
    await tap(t, 'medicine_save');
    await settle(t);
    final m = (await saved(t, db)).single;
    expect((m.name, m.durationDays), ('Foobarin', 12));
    expect(jsonDecode(m.scheduledTimes), ['21:30']);
    expect(m.instructions, 'Before food');
    await close(t);
  });

  testWidgets('pick a suggestion: its usual schedule is filled in', (t) async {
    await pump(t);
    await type(t, 'medicine_line', 'thyro');
    await tap(t, 'medicine_suggestion_Levothyroxine');
    expect(find.text('50 mcg tablet'), findsOneWidget);
    expect(find.text('Empty stomach'), findsOneWidget);
    expect(key('medicine_suggestion_Levothyroxine'), findsNothing);
    await close(t);
  });

  testWidgets('a finished course comes back as it was, for whom it was', (
    t,
  ) async {
    final db = await pump(
      t,
      seed: (db) async {
        final plan = await CareRepository(
          db,
        ).savePlan(title: 'Fever', person: 'Mum', clinician: '', notes: '');
        await MedicineService(db, syncAlerts: false).addMedicine(
          name: 'Foobar',
          dosage: 'Half a tablet',
          scheduledTimes: ['07:15'],
          durationDays: 3,
          startDate: DateTime.now().subtract(const Duration(days: 40)),
          carePlanId: plan,
        );
        return null;
      },
    );
    await settle(t);
    await tap(t, 'medicine_before_1');
    await settle(t);
    expect(find.text('Filled in as you had it last time.'), findsOneWidget);
    expect(find.text('For Mum · Fever'), findsOneWidget);
    await tap(t, 'medicine_save');
    await settle(t);
    final m = (await saved(t, db)).last;
    expect((m.dosage, m.durationDays, m.carePlanId), ('Half a tablet', 3, 1));
    expect(jsonDecode(m.scheduledTimes), ['07:15']);
    await close(t);
  });

  testWidgets('a pasted list: untick one, add the rest', (t) async {
    final db = await pump(t);
    await type(
      t,
      'medicine_line',
      'Dolo 650 twice a day\nCetirizine at night\nZinc',
    );
    expect(find.text('Add all 3'), findsOneWidget);
    await tap(t, 'medicine_row_1');
    expect(find.text('Add 2'), findsOneWidget);
    await tap(t, 'medicine_save');
    await settle(t);
    expect((await saved(t, db)).map((m) => m.name), ['Dolo 650', 'Zinc']);
    await close(t);
  });

  testWidgets('a photo of a prescription becomes a list to check', (t) async {
    await pump(
      t,
      photo:
          'Dr. Asha Rao\nTab. Dolo 650 1-0-1 x 5 days\nPantocid 40 mg\nThanks',
    );
    await tap(t, 'medicine_scan');
    await settle(t);
    await t.tap(find.text('Take a photo'));
    await settle(t);
    expect(key('medicine_scan_check'), findsOneWidget);
    expect(find.text('Add all 2'), findsOneWidget);
    expect(find.text('Pantoprazole'), findsOneWidget);
    await close(t);
  });

  testWidgets('speak it; say so when voice is not available', (t) async {
    await pump(t, voice: 'Dolo 650 at night for 3 days');
    await tap(t, 'medicine_speak');
    await settle(t);
    expect(find.text('9:30 pm'), findsOneWidget);
    expect(find.text('3 days'), findsOneWidget);
    await close(t);
    await pump(t);
    await tap(t, 'medicine_speak');
    await settle(t);
    expect(find.textContaining('Voice isn’t available'), findsOneWidget);
    await close(t);
  });

  testWidgets('save needs only a name, and says what is wrong', (t) async {
    final db = await pump(t);
    await t.tap(key('medicine_save'));
    await t.pump();
    expect(await saved(t, db), isEmpty);
    await type(t, 'medicine_line', 'Foobar');
    await tap(t, 'medicine_chip_days');
    await type(t, 'medicine_days_exact', '400');
    await tap(t, 'medicine_save');
    await settle(t);
    expect(find.text('Use 1 to 366 days.'), findsOneWidget);
    expect(await saved(t, db), isEmpty);
    await close(t);
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at 2.0x text with everything open dark=$dark', (
      t,
    ) async {
      await pump(t, scale: 2, size: const Size(320, 800), dark: dark);
      expect(t.takeException(), isNull);
      await type(t, 'medicine_line', 'Amoxicillin 500 mg thrice 7 days');
      await tap(t, 'medicine_more');
      for (final c in ['often', 'times', 'dose', 'days', 'food']) {
        await tap(t, 'medicine_chip_$c');
        expect(t.takeException(), isNull, reason: c);
      }
      await type(t, 'medicine_line', 'Dolo 650\nZinc');
      expect(t.takeException(), isNull);
      await close(t);
    });
  }

  testWidgets('editing changes only what was touched', (t) async {
    final start = DateTime(2026, 11, 1);
    final db = await pump(
      t,
      seed: (db) async {
        final id = await MedicineService(db, syncAlerts: false).addMedicine(
          name: 'QA existing',
          dosage: 'Recorded dose',
          scheduledTimes: ['07:15', '12:45', '18:10', '23:05'],
          durationDays: 42,
          startDate: start,
          instructions: 'Recorded instructions',
          type: 'drops',
        );
        return db.medicineDao.getMedicineById(id);
      },
    );
    await settle(t);
    await type(t, 'medicine_line', 'QA renamed');
    await tap(t, 'medicine_save');
    await settle(t);
    final m = (await saved(t, db)).single;
    expect(
      (m.name, m.dosage, m.type),
      ('QA renamed', 'Recorded dose', 'drops'),
    );
    expect(jsonDecode(m.scheduledTimes), ['07:15', '12:45', '18:10', '23:05']);
    expect((m.durationDays, m.startDate), (42, start));
    expect(m.instructions, 'Recorded instructions');
    await close(t);
  });

  testWidgets('moving to another care plan keeps every dose', (t) async {
    final db = await pump(
      t,
      seed: (db) async {
        final repo = CareRepository(db);
        Future<int> plan(String title) => repo.savePlan(
          title: title,
          person: 'My care',
          clinician: '',
          notes: '',
        );
        final first = await plan('First concern');
        await plan('Recovery care');
        final id = await MedicineService(db, syncAlerts: false).addMedicine(
          name: 'My medicine',
          dosage: 'Recorded dose',
          scheduledTimes: ['07:15'],
          durationDays: 7,
          startDate: DateTime.now(),
          carePlanId: first,
        );
        return db.medicineDao.getMedicineById(id);
      },
    );
    await settle(t);
    Future<List<MedicineLog>> logs() async =>
        (await t.runAsync(() => db.select(db.medicineLogTable).get()))!;
    final before = await logs();
    await tap(t, 'medicine_more');
    await tap(t, 'medicine_course_Recovery care');
    await type(t, 'medicine_purpose', 'From my prescription');
    await tap(t, 'medicine_save');
    await settle(t);
    final m = (await saved(t, db)).single;
    expect((m.carePlanId, m.purpose), (2, 'From my prescription'));
    expect(await logs(), before);
    await close(t);
  });

  testWidgets('delete is there when editing', (t) async {
    final db = await pump(
      t,
      seed: (db) async {
        final id = await MedicineService(db, syncAlerts: false).addMedicine(
          name: 'Foobar',
          dosage: '1 tablet',
          scheduledTimes: ['07:15'],
          durationDays: 7,
          startDate: DateTime.now(),
        );
        return db.medicineDao.getMedicineById(id);
      },
    );
    await tap(t, 'medicine_edit_delete');
    await settle(t);
    expect(await saved(t, db), isEmpty);
    await close(t);
  });
}
