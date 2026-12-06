import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/health/health_connect.dart';
import 'package:ascent/core/health/health_providers.dart';
import 'package:ascent/core/insights/weekly_insights.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/health/health_connect_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHealth implements HealthConnect {
  FakeHealth({
    this.state = HealthStatus.available,
    Set<HealthAccess>? access,
    this.steps = const {},
    this.sessions = const [],
  }) : access = access ?? HealthAccess.values.toSet();
  HealthStatus state;
  Set<HealthAccess> access;
  Map<String, int> steps;
  List<(DateTime, DateTime)> sessions;
  final written = <int>[], deleted = <int>[];
  bool fail = false, requested = false;

  @override
  Future<HealthStatus> status() async => state;
  @override
  Future<Set<HealthAccess>> granted() async => access;
  @override
  Future<Set<HealthAccess>> request() async {
    requested = true;
    return access;
  }

  @override
  Future<Map<String, int>> stepsByDay(DateTime from, DateTime to) async =>
      steps;
  @override
  Future<List<(DateTime, DateTime)>> sleep(DateTime from, DateTime to) async =>
      sessions;
  @override
  Future<void> writeWater(List<WaterLog> logs) async {
    if (fail) throw Exception('busy');
    written.addAll(logs.map((l) => l.id));
  }

  @override
  Future<void> deleteWater(List<int> logIds) async => deleted.addAll(logIds);
  @override
  Future<void> open() async {}
  @override
  Future<void> revoke() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  final now = DateTime(2026, 12, 9, 20);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  test('sleep: overlaps count once; afternoon naps are not a night', () {
    final s = [
      (DateTime(2026, 12, 8, 23), DateTime(2026, 12, 9, 6)),
      (DateTime(2026, 12, 9, 5), DateTime(2026, 12, 9, 7)), // overlaps
      (
        DateTime(2026, 12, 9, 15),
        DateTime(2026, 12, 9, 16),
      ), // a nap: not a night
    ];
    final (from, to) = lastNight(now);
    expect(sleepMinutes(s, from, to), 8 * 60);
    expect(sleepByNight(s, DateTime(2026, 12, 8), 3), [0, 480, 0]);
    expect(sleepText(430), '7 h 10 min');
  });

  group('water sync', () {
    Future<int> water(int ml, DateTime at) => db
        .into(db.waterLogTable)
        .insert(
          WaterLogTableCompanion.insert(
            amountMl: ml,
            timestamp: Value(at),
            date: DateTime(at.year, at.month, at.day),
          ),
        );

    test('writes each log once and deletes removed ones', () async {
      SharedPreferences.setMockInitialValues({healthOnKey: true});
      final prefs = await SharedPreferences.getInstance();
      final health = FakeHealth();
      final sync = HealthWaterSync(db, health, prefs, clock: () => now);
      final a = await water(250, DateTime(2026, 12, 9, 9));
      final b = await water(500, DateTime(2026, 12, 9, 12));
      await water(300, DateTime(2026, 11, 20)); // too old to send
      await sync.sync();
      expect(health.written, [a, b]);
      await sync.sync();
      expect(health.written, [a, b], reason: 'nothing new');
      await (db.delete(db.waterLogTable)..where((l) => l.id.equals(b))).go();
      await sync.sync();
      expect(health.deleted, [b]);
    });

    test('off, no water access or a failure writes nothing', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final health = FakeHealth();
      final sync = HealthWaterSync(db, health, prefs, clock: () => now);
      await water(250, DateTime(2026, 12, 9, 9));
      await sync.sync();
      expect(health.written, isEmpty, reason: 'off');
      await prefs.setBool(healthOnKey, true);
      health.access = {HealthAccess.steps};
      await sync.sync();
      expect(health.written, isEmpty, reason: 'water not allowed');
      health
        ..access = HealthAccess.values.toSet()
        ..fail = true;
      await sync.sync();
      expect(prefs.getString(healthWaterKey), isNull);
      health.fail = false;
      await sync.sync();
      expect(health.written, hasLength(1), reason: 'retried');
    });
  });

  test('Your week adds steps and sleep from Health Connect', () async {
    final health = FakeHealth(
      steps: {'2026-12-07': 4000, '2026-12-08': 8000},
      sessions: [(DateTime(2026, 12, 7, 23), DateTime(2026, 12, 8, 6))],
    );
    final service = WeekService(db, clock: () => now, health: health);
    final (week, before) = await service.load(WeekWindow.of(now));
    expect(week.stepsByDay, [4000, 8000, 0]);
    expect(week.sleepByNight, [0, 420, 0]);
    final lines = weekLines(week, before, money: (m) => '$m');
    final steps = lines.firstWhere((l) => l.area == WeekArea.steps);
    expect(steps.value, '6,000 steps a day');
    expect(steps.detail, 'Best day: Tue, 8,000');
    final sleep = lines.firstWhere((l) => l.area == WeekArea.sleep);
    expect(sleep.value, '7 h a night');
  });

  Future<void> pumpScreen(
    WidgetTester t,
    FakeHealth health, {
    bool dark = false,
  }) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          healthConnectProvider.overrideWithValue(health),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const HealthConnectScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final dark in [false, true]) {
    testWidgets('turning on asks first, then shows today (dark=$dark)', (
      t,
    ) async {
      final today = DateTime.now();
      final key =
          '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}-'
          '${today.day.toString().padLeft(2, '0')}';
      final health = FakeHealth(steps: {key: 5400});
      await pumpScreen(t, health, dark: dark);
      expect(find.byKey(const ValueKey('health_steps')), findsNothing);
      await t.tap(find.byKey(const ValueKey('health_switch')));
      await t.pumpAndSettle();
      expect(health.requested, isTrue);
      expect(find.byKey(const ValueKey('health_steps')), findsOneWidget);
      expect(find.text('5,400'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('phones without Health Connect get a calm note', (t) async {
    await pumpScreen(t, FakeHealth(state: HealthStatus.unavailable));
    expect(find.byKey(const ValueKey('health_unavailable')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('allowing nothing leaves it off', (t) async {
    await pumpScreen(t, FakeHealth(access: {}));
    await t.tap(find.byKey(const ValueKey('health_switch')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('health_steps')), findsNothing);
    expect(find.textContaining('Nothing was allowed'), findsOneWidget);
  });
}
