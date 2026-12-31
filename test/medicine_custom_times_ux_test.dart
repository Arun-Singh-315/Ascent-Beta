import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/medicine_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (Platform.environment['ASCENT_QA_CAPTURE'] == '1') {
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer container;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({
      'feature_guide_v1_Medicine & Health': true,
    });
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        medicineServiceProvider.overrideWithValue(
          MedicineService(db, syncAlerts: false),
        ),
      ],
    );
  });
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> mount(
    WidgetTester t, {
    bool dark = false,
    double scale = 1,
    double width = 390,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: const ValueKey('medicine_qa'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const MedicineScreen(),
          ),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> cleanup(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    container.dispose();
    await t.pump(const Duration(seconds: 2));
    await t.pump();
  }

  Future<void> capture(WidgetTester t, String name) async {
    if (Platform.environment['ASCENT_QA_CAPTURE'] != '1') return;
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('medicine_qa')),
    );
    await t.runAsync(() async {
      final picture = await boundary.toImage();
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/tmp/ascent-medicine-$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      picture.dispose();
    });
  }

  /// Other, the exact minute, Done.
  Future<void> addTime(WidgetTester t, TimeOfDay time) async {
    final other = find.byKey(const ValueKey('medicine_time_other'));
    await t.ensureVisible(other);
    await t.tap(other);
    await t.pumpAndSettle();
    final wheel = t.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    expect(wheel.minuteInterval, 1);
    wheel.onDateTimeChanged(DateTime(2026, 1, 1, time.hour, time.minute));
    await t.pump();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  }

  /// The medicine's row, its own page, Edit.
  Future<void> openEdit(WidgetTester t) async {
    final row = find.byWidgetPredicate(
      (w) => '${w.key}'.contains('medicine_row_'),
    );
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    final edit = find.byKey(const ValueKey('medicine_edit'));
    await t.scrollUntilVisible(
      edit,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('medicine_detail')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pumpAndSettle();
    await t.tap(edit);
    await t.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder input(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );

  for (final dark in [false, true]) {
    testWidgets(
      'four exact custom medicine times save and reopen in Merlot dark=$dark',
      (t) async {
        await mount(t, dark: dark);
        try {
          await t.tap(find.byTooltip('Add Medicine'));
          await t.pumpAndSettle();
          await t.enterText(input('medicine_line'), 'My prescribed medicine');
          await t.pumpAndSettle();
          await tapKey(t, 'medicine_chip_dose');
          await t.enterText(input('medicine_dose'), 'Recorded dose');
          await t.pumpAndSettle();
          await tapKey(t, 'medicine_chip_times');
          for (final time in const [
            TimeOfDay(hour: 6, minute: 23),
            TimeOfDay(hour: 11, minute: 47),
            TimeOfDay(hour: 17, minute: 16),
            TimeOfDay(hour: 23, minute: 8),
          ]) {
            await addTime(t, time);
          }
          // The usual morning it started with goes.
          await tapKey(t, 'medicine_slot_morning');
          await capture(t, '${dark ? 'night' : 'day'}-times');
          await t.tap(find.byKey(const ValueKey('medicine_save')));
          await settle(t);
          final medicines = await t.runAsync(
            () => db.medicineDao.watchAllMedicines().first,
          );
          expect(medicines, hasLength(1));
          final medicine = medicines!.single;
          expect(jsonDecode(medicine.scheduledTimes), [
            '06:23',
            '11:47',
            '17:16',
            '23:08',
          ]);
          expect(medicine.instructions, '');
          final logs = await t.runAsync(
            () => db.medicineDao.watchLogsForMedicine(medicine.id).first,
          );
          expect(logs, hasLength(28));
          // Each dose's alarm is read from its log at the exact time.
          expect(logs!.map((l) => l.timeSlot).toSet(), {
            '06:23',
            '11:47',
            '17:16',
            '23:08',
          });
          expect(find.text('Add medicine'), findsNothing);
          await capture(t, '${dark ? 'night' : 'day'}-page');
          await t.ensureVisible(
            find.byKey(const ValueKey('medicine_view_plans')),
          );
          await t.tap(find.byKey(const ValueKey('medicine_view_plans')));
          await t.pumpAndSettle();
          await t.tap(find.byKey(const ValueKey('care_plans_mode_all')));
          await t.pumpAndSettle();
          await capture(t, '${dark ? 'night' : 'day'}-medicines');
          await openEdit(t);
          // Its own four times are the usual ones now, or extra chips.
          expect(find.textContaining('6:23 am'), findsOneWidget);
          expect(find.textContaining('11:08 pm'), findsOneWidget);
          await tapKey(t, 'medicine_chip_times');
          // Adding a time twice keeps one.
          await addTime(t, const TimeOfDay(hour: 6, minute: 23));
          expect(
            find.text('6:23 am · 11:47 am · 5:16 pm · 11:08 pm'),
            findsOneWidget,
          );
          expect(t.takeException(), isNull);
        } finally {
          await cleanup(t);
        }
      },
    );

    testWidgets(
      'editing three doses adds and saves a fourth at 320px and 2x dark=$dark',
      (t) async {
        await MedicineService(db, syncAlerts: false).addMedicine(
          name: 'Edit fourth dose',
          dosage: 'Recorded dose',
          scheduledTimes: ['06:23', '11:47', '17:16'],
          durationDays: 1,
          startDate: DateTime.now(),
        );
        await mount(t, dark: dark, scale: 2, width: 320);
        try {
          await t.ensureVisible(
            find.byKey(const ValueKey('medicine_view_plans')),
          );
          await t.tap(find.byKey(const ValueKey('medicine_view_plans')));
          await t.pumpAndSettle();
          await t.tap(find.byKey(const ValueKey('care_plans_mode_all')));
          await t.pumpAndSettle();
          await openEdit(t);
          await tapKey(t, 'medicine_chip_times');
          await addTime(t, const TimeOfDay(hour: 23, minute: 8));
          await t.tap(find.byKey(const ValueKey('medicine_save')));
          await settle(t);
          final rows = await t.runAsync(
            () => db.medicineDao.watchAllMedicines().first,
          );
          expect(jsonDecode(rows!.single.scheduledTimes), [
            '06:23',
            '11:47',
            '17:16',
            '23:08',
          ]);
          expect(t.takeException(), isNull);
        } finally {
          await cleanup(t);
        }
      },
    );

    testWidgets(
      'Medicine headings and fields stay visible with keyboard at 320px and 2x text dark=$dark',
      (t) async {
        await MedicineService(db, syncAlerts: false).addMedicine(
          name:
              'A long medicine name that remains readable on the daily schedule',
          dosage: 'User recorded dose',
          scheduledTimes: ['06:23', '11:47', '17:16', '23:08'],
          durationDays: 7,
          startDate: DateTime.now(),
        );
        await mount(t, dark: dark, scale: 2, width: 320);
        await t.ensureVisible(
          find
              .text(
                'A long medicine name that remains readable on the daily schedule',
              )
              .first,
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await capture(t, '${dark ? 'night' : 'day'}-large-page');
        try {
          await t.tap(find.byTooltip('Add Medicine'));
          await t.pumpAndSettle();
          t.view.viewInsets = const FakeViewPadding(bottom: 270);
          await t.pumpAndSettle();
          await t.enterText(
            input('medicine_line'),
            'A longer medicine name typed by the user',
          );
          await t.pumpAndSettle();
          expect(input('medicine_line').hitTestable(), findsOneWidget);
          expect(
            find.byKey(const ValueKey('medicine_save')).hitTestable(),
            findsOneWidget,
          );
          expect(t.takeException(), isNull);
          await capture(t, '${dark ? 'night' : 'day'}-keyboard');
        } finally {
          await cleanup(t);
        }
      },
    );
  }
}
