import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/home_layout_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/model/evening_wrap.dart';
import 'package:ascent/features/home/model/home_day_provider.dart';
import 'package:ascent/features/home/v7/home_header_v7.dart';
import 'package:ascent/features/home/v7/home_wrap_up_v7.dart';
import 'package:ascent/features/home/widgets/home_pull_actions.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 9, 22, 0);

TodayActivityItem _item(
  String title, {
  DateTime? at,
  int? minutes,
  int? taskId,
  bool done = false,
  bool standing = false,
}) => TodayActivityItem(
  id: title,
  title: title,
  sourceType: 'task',
  status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
  elapsedSecondsToday: 0,
  categoryTag: '',
  kind: minutes == null ? ActivityKind.todo : ActivityKind.duration,
  targetMinutes: minutes,
  scheduledTime: at,
  linkedTaskId: taskId,
  isDailyStanding: standing,
);

TodayList _list(List<TodayActivityItem> pending, {int done = 0}) => TodayList(
  pending: pending,
  done: done,
  total: pending.length + done,
  overdue: 0,
  anytime: 0,
);

String _clock(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  List overrides = const [],
  bool dark = false,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ...overrides.cast(),
      ],
      child: MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: c!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Now card time', () {
    final start = DateTime(2026, 12, 9, 18, 0);

    test('a block reports how far through it is and minutes left', () {
      final a = _item('Gym', at: start, minutes: 60);
      final mid = nowBlockProgress(a, start.add(const Duration(minutes: 15)))!;
      expect(mid.progress, closeTo(.25, .001));
      expect(mid.minutesLeft, 45);
    });

    test('no block before it starts, after it ends, or without a length', () {
      final a = _item('Gym', at: start, minutes: 30);
      expect(
        nowBlockProgress(a, start.subtract(const Duration(minutes: 1))),
        isNull,
      );
      expect(
        nowBlockProgress(a, start.add(const Duration(minutes: 30))),
        isNull,
      );
      expect(nowBlockProgress(_item('Call', at: start), start), isNull);
    });

    test('Then counts down when soon and gives a time when later', () {
      final next = _item('Gym', at: start);
      expect(
        thenLabel(next, start.subtract(const Duration(minutes: 12)), _clock),
        'Then Gym · in 12 min',
      );
      expect(
        thenLabel(next, start.subtract(const Duration(minutes: 90)), _clock),
        'Then Gym · in 1 h 30 min',
      );
      expect(
        thenLabel(next, start.subtract(const Duration(hours: 4)), _clock),
        'Then Gym, 18:00',
      );
      expect(thenLabel(_item('Read'), start, _clock), 'Then Read');
    });
  });

  group('Evening wrap-up', () {
    test('line leaves out zeros and only to-dos can move', () {
      final wrap = EveningWrap.from(
        _list([
          _item('Email', taskId: 1),
          _item('Stretch', taskId: 2, standing: true),
        ], done: 4),
        waterMl: 1600,
      );
      expect(wrap.line, '4 done · 2 still open · 1.6 L water');
      expect(wrap.movableTaskIds, [1]);
      expect(EveningWrap.from(_list([]), waterMl: 0).line, 'A quiet day');
    });

    test('shows from 9 pm', () {
      expect(isWrapUpTime(DateTime(2026, 12, 9, 20, 59)), isFalse);
      expect(isWrapUpTime(DateTime(2026, 12, 9, 21)), isTrue);
    });

    for (final dark in [false, true]) {
      testWidgets('card offers to carry over at text 2.0, dark=$dark', (
        t,
      ) async {
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await _pump(
          t,
          SingleChildScrollView(child: HomeWrapUpSection(now: _now)),
          dark: dark,
          scale: 2,
          overrides: [
            homeTodayListProvider.overrideWithValue(
              _list([_item('Email', taskId: 1), _item('Bills', taskId: 2)]),
            ),
            todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(0)),
          ],
        );
        expect(t.takeException(), isNull);
        expect(find.text('Move 2 to tomorrow'), findsOne);
        expect(find.text('Plan tomorrow'), findsOne);
      });
    }

    testWidgets('card stays away before 9 pm', (t) async {
      await _pump(
        t,
        HomeWrapUpSection(now: DateTime(2026, 12, 9, 15)),
        overrides: [homeTodayListProvider.overrideWithValue(_list([]))],
      );
      expect(find.byKey(const ValueKey('home_wrap_up')), findsNothing);
    });

    test('older saved layouts get the new card, in its place', () {
      final saved = HomeLayout.fromJson({
        'version': 3,
        'order': [
          'apps',
          'things',
          'thoughts',
          'life',
          'promises',
          'travel',
          'checkin',
          'vault',
        ],
        'visible': ['apps', 'things'],
      });
      expect(saved.order.take(4), ['apps', 'buddy', 'wrapup', 'things']);
      expect(saved.visible, {'apps', 'buddy', 'wrapup', 'things'});
      // Once known, hiding it sticks.
      final hidden = HomeLayout.fromJson(saved.show('wrapup', false).toJson());
      expect(hidden.visible, isNot(contains('wrapup')));
    });
  });

  group('Day ring', () {
    testWidgets('turns into a check when everything is done', (t) async {
      await _pump(t, const DayRing(done: 3, total: 3));
      expect(find.byIcon(AppIcons.check), findsOne);
      await _pump(t, const DayRing(done: 1, total: 3));
      expect(find.byIcon(AppIcons.check), findsNothing);
    });
  });

  group('Pull on Home', () {
    test('a short pull refreshes and a long one captures', () {
      expect(homePullFor(40), HomePull.none);
      expect(homePullFor(homePullRefreshAt), HomePull.refresh);
      expect(homePullFor(homePullCaptureAt + 1), HomePull.capture);
    });

    Future<(int, int)> pull(WidgetTester t, double by) async {
      var refreshed = 0, captured = 0;
      await _pump(
        t,
        HomePullActions(
          onRefresh: () async => refreshed++,
          onCapture: () => captured++,
          child: ListView(
            key: const ValueKey('list'),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            children: const [SizedBox(height: 2000)],
          ),
        ),
      );
      await t.drag(find.byKey(const ValueKey('list')), Offset(0, by));
      await t.pumpAndSettle();
      return (refreshed, captured);
    }

    testWidgets('a long pull opens capture', (t) async {
      expect(await pull(t, 600), (0, 1));
    });

    testWidgets('a tiny pull does nothing', (t) async {
      expect(await pull(t, 40), (0, 0));
    });

    testWidgets('a medium pull refreshes', (t) async {
      expect(await pull(t, 110), (1, 0));
    });
  });
}
