import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/day_state.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/calendar/your_days.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer container;
  final today = DateTime.now();
  final d0 = DateTime(today.year, today.month, today.day);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester t, {
    bool dark = false,
    double scale = 1,
  }) async {
    if (t.view.physicalSize.width > 700) {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: const YourDaysScreen(),
        ),
      ),
    );
  }

  testWidgets('a day shows its summary and everything on it', (t) async {
    await t.runAsync(() async {
      await db.taskDao.insertTask(
        TaskTableCompanion.insert(
          title: 'Call mom',
          plannedDate: Value(d0.add(const Duration(hours: 18))),
        ),
      );
      await db
          .into(db.waterLogTable)
          .insert(WaterLogTableCompanion.insert(amountMl: 750, date: d0));
    });
    await pump(t);
    await flush(t);
    expect(find.byKey(const ValueKey('days_summary')), findsOneWidget);
    expect(find.text('0/1'), findsOneWidget);
    expect(find.text('0.8 L'), findsOneWidget);
    expect(find.text('Call mom'), findsOneWidget);
    expect(find.byKey(const ValueKey('days_add')), findsOneWidget);
  });

  testWidgets('tapping another day moves the summary there', (t) async {
    await pump(t);
    await flush(t);
    final other = d0.weekday == DateTime.sunday
        ? d0.subtract(const Duration(days: 1))
        : d0.add(const Duration(days: 1));
    await t.tap(
      find.byKey(
        ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(other)}'),
      ),
    );
    await flush(t);
    expect(find.text('Nothing on this day yet.'), findsOneWidget);
  });

  testWidgets('arrows page the month; Week shows one row', (t) async {
    await pump(t);
    await flush(t);
    final title = find.byKey(const ValueKey('days_month_title'));
    final now = DateFormat('MMMM y').format(d0);
    expect(t.widget<Text>(title).data, now);
    await t.tap(find.byKey(const ValueKey('days_next')));
    await t.pumpAndSettle();
    expect(
      t.widget<Text>(title).data,
      DateFormat('MMMM y').format(DateTime(d0.year, d0.month + 1)),
    );
    expect(find.byKey(const ValueKey('days_today')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('days_today')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(title).data, now);

    await t.tap(find.text('Week'));
    await t.pumpAndSettle();
    final monday = d0.subtract(Duration(days: d0.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    expect(
      find.byKey(
        ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(monday)}'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        ValueKey(
          'days_cell_${DateFormat('yyyy-MM-dd').format(sunday.add(const Duration(days: 1)))}',
        ),
      ),
      findsNothing,
    );
  });

  testWidgets('Select days picks several and offers Add to-do', (t) async {
    await pump(t);
    await flush(t);
    await t.tap(find.byKey(const ValueKey('days_select')));
    await t.pump();
    expect(find.text('1 day selected'), findsOneWidget);
    final other = d0.weekday == DateTime.sunday
        ? d0.subtract(const Duration(days: 1))
        : d0.add(const Duration(days: 1));
    await t.tap(
      find.byKey(
        ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(other)}'),
      ),
    );
    await t.pump();
    expect(find.text('2 days selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('days_add_to_days')), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pump();
    expect(find.byKey(const ValueKey('days_multi_bar')), findsNothing);
  });

  testWidgets('a day with things shows a dot under its date', (t) async {
    await t.runAsync(
      () => db.taskDao.insertTask(
        TaskTableCompanion.insert(title: 'Gym', plannedDate: Value(d0)),
      ),
    );
    await pump(t);
    await flush(t);
    final cell = find.byKey(
      ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(d0)}'),
    );
    expect(t.getSemantics(cell).label, contains('1 thing'));
  });

  testWidgets('a fever day stays on record, and can be taken off', (t) async {
    await t.runAsync(() => DayStates(db).record(d0, DayKind.fever));
    await pump(t);
    await flush(t);
    final cell = find.byKey(
      ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(d0)}'),
    );
    expect(
      t.getSemantics(cell).label,
      contains('Rest day, ${DayKind.fever.label}'),
    );
    final row = find.byKey(const ValueKey('days_rest'));
    expect(
      find.descendant(of: row, matching: find.text(DayKind.fever.label)),
      findsOneWidget,
    );
    await t.ensureVisible(row);
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.text('Not a rest day'));
    await flush(t);
    expect(row, findsNothing);
    expect(find.text('Rest day removed'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await flush(t);
    expect(row, findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at 2x text (${dark ? 'dark' : 'light'})', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(
        () => db.taskDao.insertTask(
          TaskTableCompanion.insert(
            title: 'A long task title that wraps onto two lines here',
            plannedDate: Value(d0),
          ),
        ),
      );
      await t.runAsync(() => DayStates(db).record(d0, DayKind.fever));
      await pump(t, dark: dark, scale: 2);
      await flush(t);
      expect(t.takeException(), isNull);
    });
  }
}
