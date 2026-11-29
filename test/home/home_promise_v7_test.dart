import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/promises/promise_providers.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/v7/home_promise_v7.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllUnlocked extends UnlockedFeaturesNotifier {
  @override
  Set<AscentFeature> build() => AscentFeature.values.toSet();
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late PromiseService service;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        promiseNudgerProvider.overrideWithValue(null),
        unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
      ],
    );
    service = PromiseService(db);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester t, {bool dark = false, double scale = 1}) =>
      t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: const Size(320, 900),
                textScaler: TextScaler.linear(scale),
              ),
              child: c!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(child: HomePromiseSection()),
            ),
          ),
        ),
      );

  testWidgets('no promise yet invites one', (t) async {
    await pump(t);
    await flush(t);
    expect(find.byKey(const ValueKey('promise_make')), findsOneWidget);
  });

  testWidgets('each promise is a journey card; Kept turns calm with Undo', (
    t,
  ) async {
    final id = (await t.runAsync(
      () => service.create(title: 'Walk 20 minutes'),
    ))!;
    await pump(t);
    await flush(t);
    expect(find.byKey(ValueKey('promise_card_$id')), findsOneWidget);
    expect(find.byKey(const ValueKey('promise_new_card')), findsOneWidget);
    expect(
      find.textContaining('0 of 1 answered', findRichText: true),
      findsOneWidget,
    );
    await t.tap(find.byKey(ValueKey('promise_kept_$id')));
    await flush(t);
    expect(find.byKey(ValueKey('promise_answered_$id')), findsOneWidget);
    await t.tap(find.byKey(ValueKey('promise_undo_$id')));
    await flush(t);
    expect(find.byKey(ValueKey('promise_kept_$id')), findsOneWidget);
  });

  testWidgets('a miss asks why (optional) and keeps the reason', (t) async {
    final id = (await t.runAsync(
      () => service.create(title: 'No sugar', kind: PromiseKind.avoid),
    ))!;
    await pump(t);
    await flush(t);
    expect(find.text('Stayed clean'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('promise_missed_$id')));
    await flush(t);
    await t.tap(find.byKey(const ValueKey('miss_reason_Busy')));
    await flush(t);
    final v = (await t.runAsync(() => service.get(id)))!;
    expect(v.checkIns.single.reason, 'Busy');
  });

  testWidgets('ten promises: a scrolling row and Check in all', (t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => service.create(title: 'Promise $i'));
    }
    await pump(t);
    await flush(t);
    expect(find.byKey(const ValueKey('home_promise_cards')), findsOneWidget);
    expect(find.byKey(const ValueKey('promise_check_all')), findsOneWidget);
    expect(find.text('Check in all 10'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('many promises fit at 320 px, text 2x (dark: $dark)', (
      t,
    ) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => service.create(title: 'Promise number $i'));
      }
      await t.runAsync(
        () => service.create(title: 'Gym', kind: PromiseKind.weekly, target: 3),
      );
      await pump(t, dark: dark, scale: 2);
      await flush(t);
      expect(t.takeException(), isNull);
    });
  }
}
