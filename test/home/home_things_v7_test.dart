import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/model/home_things.dart';
import 'package:ascent/features/home/v7/home_things_v7.dart';
import 'package:ascent/features/today/models/things_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllUnlocked extends UnlockedFeaturesNotifier {
  @override
  Set<AscentFeature> build() => AscentFeature.values.toSet();
}

DateTime _at(int h) => DateTime(2026, 11, 28, h);

TodayActivityItem _item(
  String id, {
  int? hour,
  bool done = false,
  bool overdue = false,
  String source = 'task',
  int? taskId,
}) => TodayActivityItem(
  id: id,
  title: id,
  sourceType: source,
  status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
  elapsedSecondsToday: 0,
  categoryTag: 'general',
  isOverdue: overdue,
  linkedTaskId: taskId,
  plannedDate: overdue ? _at(0).subtract(const Duration(days: 1)) : _at(0),
  scheduledTime: hour == null ? null : _at(hour),
);

final _items = [
  _item('Vitamin', hour: 8, source: 'medicine'),
  _item('Standup', hour: 10, done: true),
  _item('Gym', hour: 7),
  _item('Pitch deck', hour: 15),
  _item('Call mom', hour: 18, done: true),
  _item('Invoice', overdue: true, taskId: 9),
];

void main() {
  group('buildHomeThingsToday', () {
    test('splits by part of day, keeps done, leaves out medicine', () {
      final t = buildHomeThingsToday(_items);
      // Parts hold only what is left, in time order.
      expect(t.parts.map((p) => p.$1), [DayPart.morning, DayPart.afternoon]);
      expect(t.left.map((a) => a.title), ['Gym', 'Pitch deck']);
      expect(t.done, 2);
      expect(t.total, 4);
      expect(t.overdue.single.title, 'Invoice');
      expect(t.movableOverdue, [9]);
    });

    test('handles 100+ things', () {
      final many = [
        for (var i = 0; i < 120; i++) _item('T$i', hour: 6 + i % 17),
      ];
      final t = buildHomeThingsToday(many);
      expect(t.total, 120);
      expect(t.parts.fold<int>(0, (n, p) => n + p.$2.length), 120);
    });
  });

  Future<void> pump(
    WidgetTester tester,
    List<TodayActivityItem> items, {
    bool dark = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(items)),
        ],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(child: HomeThingsSection()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('today first; earlier days fold into one line', (tester) async {
    await pump(tester, [
      ..._items,
      _item('Read', hour: 20),
      _item('Plan week', hour: 21),
      _item('Lunch', hour: 13),
    ]);
    // Headers carry no counts (the user's call, Dec 2026).
    expect(find.textContaining('2 of 6'), findsNothing);
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('home_thing_') &&
          !(w.key! as ValueKey<String>).value.startsWith('home_thing_play'),
    );
    expect(rows, findsNWidgets(4));
    // Today's things lead; the old one waits in the fold.
    expect(find.byKey(const ValueKey('home_thing_Gym')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_thing_Invoice')), findsNothing);
    expect(find.byKey(const ValueKey('home_thing_Standup')), findsNothing);
    expect(find.byKey(const ValueKey('home_thing_Vitamin')), findsNothing);
    expect(find.text('1 more'), findsOneWidget);
    expect(find.text('1 from earlier days'), findsOneWidget);
    expect(find.text('Move to today'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_things_see_all')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home_things_overdue')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('home_thing_Invoice')), findsOneWidget);

    // No tabs or day groups on Home any more.
    expect(find.text('Upcoming'), findsNothing);
    expect(find.text('Morning'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every time sits at the right edge', (tester) async {
    await pump(tester, [
      _item('Gym', hour: 7),
      _item('A much longer thing to do today', hour: 15),
      // Timed: has a play button, which comes before the time.
      TodayActivityItem(
        id: 'Focus',
        title: 'Focus',
        sourceType: 'task',
        status: TodayActivityStatus.notStarted,
        elapsedSecondsToday: 0,
        categoryTag: 'general',
        linkedTaskId: 3,
        targetMinutes: 30,
        plannedDate: _at(0),
        scheduledTime: _at(16),
      ),
    ]);
    final right = {
      for (final time in ['7:00 AM', '3:00 PM', '4:00 PM · 30 min'])
        tester.getTopRight(find.text(time)).dx,
    };
    expect(right, hasLength(1));
    expect(
      right.single,
      tester.getTopRight(find.byKey(const ValueKey('home_thing_Gym'))).dx,
    );
  });

  testWidgets('long-press selects; Cancel ends it', (tester) async {
    await pump(tester, _items, dark: true);
    await tester.longPress(find.byKey(const ValueKey('home_thing_Gym')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('home_things_select_bar')),
      findsOneWidget,
    );
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home_thing_Pitch deck')));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_things_combine')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home_things_select_cancel')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('home_things_select_bar')), findsNothing);
  });

  testWidgets('a tap opens the thing in Things, not a menu', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: HomeThingsSection()),
          ),
        ),
        GoRoute(
          path: '/things',
          builder: (_, s) => Scaffold(body: Text('${s.uri}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
          todayActivitiesProvider.overrideWith((ref) => Stream.value(_items)),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AscentTheme.light(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('home_thing_Gym')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('/things?focus='), findsOneWidget);
  });

  testWidgets('all done says so', (tester) async {
    await pump(tester, [_item('Standup', hour: 10, done: true)]);
    expect(find.byKey(const ValueKey('home_things_all_done')), findsOneWidget);
  });

  testWidgets('empty day explains itself', (tester) async {
    await pump(tester, const []);
    expect(find.byKey(const ValueKey('home_things_empty')), findsOneWidget);
  });

  testWidgets('no overflow at 320 px and text scale 2', (tester) async {
    tester.view.physicalSize = const Size(320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, [
      ..._items,
      for (var i = 0; i < 100; i++) _item('Thing number $i', hour: 9),
    ]);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 2400),
          textScaler: TextScaler.linear(2),
        ),
        child: tester.widget(find.byType(ProviderScope)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}
