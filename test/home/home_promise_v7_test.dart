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

  testWidgets('a promise is one light row: Kept it turns into a line', (
    t,
  ) async {
    await t.runAsync(() => service.create(title: 'Walk 20 minutes'));
    await pump(t);
    await flush(t);
    expect(find.text('Walk 20 minutes'), findsOneWidget);
    expect(find.text('Day 1 of 21'), findsOneWidget);
    expect(
      find.textContaining('1 to answer', findRichText: true),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('promise_kept')));
    await flush(t);
    expect(find.text('Kept today'), findsOneWidget);
    expect(find.byKey(const ValueKey('promise_kept')), findsNothing);
    expect(find.byIcon(AppIcons.checkCircle), findsNothing);
    await t.tap(find.byKey(const ValueKey('promise_undo')));
    await flush(t);
    expect(find.byKey(const ValueKey('promise_kept')), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('many promises fit at 320 px, text 2x (dark: $dark)', (
      t,
    ) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => service.create(title: 'Promise number $i'));
      }
      await pump(t, dark: dark, scale: 2);
      await flush(t);
      expect(find.text('2 more'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
