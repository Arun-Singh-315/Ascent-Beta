import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/contacts/phone_contacts.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/day_state.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/v7/home_things_v7.dart';
import 'package:ascent/features/home/widgets/home_now_card.dart';
import 'package:ascent/features/today/widgets/things_row.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_throwable.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Phone extends PhoneContacts {
  final calls = <String>[];
  @override
  Future<String> call(String phone) async {
    calls.add(phone);
    return 'called';
  }
}

class _AllUnlocked extends UnlockedFeaturesNotifier {
  @override
  Set<AscentFeature> build() => AscentFeature.values.toSet();
}

class _Idle extends TimeTrackingNotifier {
  @override
  TimeTrackingState build() => const TimeTrackingState();
}

void main() {
  const hold = Duration(milliseconds: 600);

  group('throwHit', () {
    const targets = [Offset(60, 100), Offset(200, 80), Offset(340, 100)];
    int? hit(Offset velocity, {Offset from = const Offset(200, 300)}) =>
        throwHit(from: from, velocity: velocity, targets: targets);

    test('a flick lands on the one it heads for', () {
      expect(hit(const Offset(0, -1500)), 1);
      expect(hit(const Offset(-1000, -1400)), 0);
      expect(hit(const Offset(1000, -1400)), 2);
    });
    test('slow, or the wrong way, lands nowhere', () {
      expect(hit(const Offset(0, -200)), isNull);
      expect(hit(const Offset(0, 2000)), isNull);
    });
    test('let go on one and it lands there', () {
      expect(hit(Offset.zero, from: const Offset(330, 110)), 2);
    });
  });

  test('targets stay on a 320 px screen, above or below the finger', () {
    for (final y in [60.0, 560.0]) {
      final spots = throwSpots(
        size: const Size(320, 568),
        padding: const EdgeInsets.only(top: 24),
        from: Offset(160, y),
        count: 5,
      );
      for (final s in spots) {
        expect(s.dx, inInclusiveRange(26, 294));
        expect(s.dy, inInclusiveRange(48, 520));
      }
      expect(spots.first.dy < y, y > 300);
    }
  });

  for (final (dark, scale, still) in [(false, 1.0, false), (true, 2.0, true)]) {
    testWidgets('hold, throw, drop, miss (dark $dark, text $scale)', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final did = <String>[];
      ThrowTarget to(String id, IconData icon) => ThrowTarget(
        id: id,
        label: id,
        icon: icon,
        color: const Color(0xFF2F68C8),
        onThrow: () => did.add(id),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: still,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: const Alignment(0, .6),
              child: AscentThrowable(
                title: 'A long thing to do that will not fit on one line',
                targets: [
                  to('Done', AppIcons.checkCircleOutline),
                  to('Call', AppIcons.phoneCall),
                  to('Tomorrow', AppIcons.nextPlan),
                  to('Mind', AppIcons.lightbulbOutline),
                  to('Delete', AppIcons.deleteOutline),
                ],
                onHold: () => did.add('held'),
                child: const SizedBox(height: 60, child: Text('Row')),
              ),
            ),
          ),
        ),
      );
      final at = t.getCenter(find.text('Row'));
      Future<TestGesture> lift() async {
        final g = await t.startGesture(at);
        await t.pump(hold);
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('throw_card')), findsOneWidget);
        return g;
      }

      Future<void> over(String what) async {
        await t.pumpAndSettle();
        expect(did, [what]);
        expect(find.byKey(const ValueKey('throw_layer')), findsNothing);
        did.clear();
      }

      // Let go without moving.
      await (await lift()).up();
      await over('held');

      // Flicked straight up: the middle one, well before reaching it.
      var g = await lift();
      for (var i = 1; i <= 5; i++) {
        await g.moveBy(
          const Offset(0, -12),
          timeStamp: Duration(milliseconds: 1000 + i * 8),
        );
      }
      await g.up(timeStamp: const Duration(milliseconds: 1042));
      await over('Tomorrow');

      // Carried onto one (the card floats above the finger).
      g = await lift();
      final spot = t.getTopLeft(find.byKey(const ValueKey('throw_Done')));
      await g.moveTo(spot + const Offset(26, 26 + 36));
      await t.pump(const Duration(seconds: 1));
      await g.up();
      await over('Done');

      // Let go elsewhere: nothing happens.
      g = await lift();
      await g.moveBy(const Offset(0, 60));
      await t.pump(const Duration(seconds: 1));
      await g.up();
      await t.pumpAndSettle();
      expect(did, isEmpty);
      expect(find.byKey(const ValueKey('throw_layer')), findsNothing);

      // The system takes the touch away: nothing happens.
      g = await lift();
      await g.cancel();
      await t.pumpAndSettle();
      expect(did, isEmpty);
      expect(find.byKey(const ValueKey('throw_layer')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  group('a call to make', () {
    late AppDatabase db;
    late _Phone phone;
    late int id;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> pump(
      WidgetTester t,
      Widget Function(TodayActivityItem) child, {
      double width = 390,
      double scale = 1,
    }) async {
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      phone = _Phone();
      await t.runAsync(() async {
        id = await db.taskDao.insertTask(
          TaskTableCompanion.insert(
            title: 'Call mom',
            plannedDate: Value(today),
          ),
        );
        await db.taskDao.setContact(id, 'Mummy', '123');
      });
      TodayActivityItem item(String title, int task, {DateTime? at}) =>
          TodayActivityItem(
            id: title,
            title: title,
            sourceType: 'task',
            status: TodayActivityStatus.notStarted,
            elapsedSecondsToday: 0,
            categoryTag: 'general',
            linkedTaskId: task,
            plannedDate: today,
            scheduledTime: at,
          );
      final call = item('Call mom', id);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            phoneContactsProvider.overrideWithValue(phone),
            unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
            timeTrackingProvider.overrideWith(_Idle.new),
            homeVisibleRemindersProvider.overrideWith((ref) => const []),
            userProfileStreamProvider.overrideWith((ref) => Stream.value(null)),
            buddyNowPlanProvider.overrideWith((ref) => null),
            dayPictureProvider.overrideWith(
              (ref) => Stream.value(DayPicture(day: today, tasks: const [])),
            ),
            todayActivitiesProvider.overrideWith(
              (ref) => Stream.value([call, item('Buy milk', id + 1)]),
            ),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.only(top: 300),
                child: SingleChildScrollView(child: child(call)),
              ),
            ),
          ),
        ),
      );
      await settle(t);
    }

    Future<void> unmount(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    testWidgets('Home’s list calls in one tap, only for calls', (t) async {
      await pump(t, (_) => const HomeThingsSection());
      expect(find.byIcon(AppIcons.phoneCall), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('home_call_Call mom')));
      await settle(t);
      expect(phone.calls, ['123']);
      await unmount(t);
    });

    testWidgets('the Now card leads with Call and keeps Done and More', (
      t,
    ) async {
      await pump(t, (_) => const HomeNowCard(), width: 320, scale: 2);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
      await t.tap(find.text('Call'));
      await settle(t);
      expect(phone.calls, ['123']);
      expect(t.takeException(), isNull);
      await unmount(t);
    });

    testWidgets('a Things row thrown to Tomorrow moves, with Undo', (t) async {
      await pump(t, (a) => ThingsRow(item: a));
      final g = await t.startGesture(t.getCenter(find.text('Call mom')));
      await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('throw_call')), findsOneWidget);
      final spot = t.getCenter(find.byKey(const ValueKey('throw_tomorrow')));
      await g.moveTo(Offset(spot.dx, spot.dy + 20));
      await t.pump(const Duration(milliseconds: 300));
      await g.up();
      await settle(t);
      Future<DateTime?> day() async =>
          (await t.runAsync(() => db.taskDao.getTaskById(id)))!.plannedDate;
      expect(await day(), today.add(const Duration(days: 1)));
      await t.tap(find.text('Undo'));
      await settle(t);
      expect(await day(), today);
      await unmount(t);
    });
  });
}
