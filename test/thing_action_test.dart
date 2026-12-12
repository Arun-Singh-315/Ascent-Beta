import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/actions/thing_action.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/home/v7/home_things_v7.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  widgetTests();
  ThingActionKind? kind(String t, {String? notes}) =>
      thingActionFor(t, notes: notes)?.kind;

  test('people: call, message, email', () {
    expect(thingActionFor('Call mom at 6')?.target, 'mom');
    final text = thingActionFor('Text Rahul tomorrow');
    expect((text?.kind, text?.target), (ThingActionKind.message, 'Rahul'));
    expect(thingActionFor('Wish didi happy birthday')?.target, 'didi');
    expect(thingActionFor('WhatsApp dad')?.kind, ThingActionKind.message);
    expect(thingActionFor('Email Priya about the offer')?.target, 'Priya');
    expect(kind('Message the whole team about everything tonight'), isNull);
  });

  test('watch and listen open a search', () {
    final w = thingActionFor('Watch Dune trailer tonight');
    expect(w?.kind, ThingActionKind.watch);
    expect(w?.uri?.queryParameters['search_query'], 'Dune trailer');
    final l = thingActionFor('Listen to Arijit Singh at 9');
    expect(l?.uri?.host, 'music.youtube.com');
    expect(l?.uri?.queryParameters['q'], 'Arijit Singh');
    expect(
      thingActionFor('Play lofi playlist on Spotify')?.uri.toString(),
      'spotify:search:lofi%20playlist',
    );
    // Games and sports are not songs.
    expect(kind('Play cricket with Aman'), isNull);
    expect(kind('Play guitar 30 min'), isNull);
  });

  test('places get directions, but bed is not a place', () {
    final g = thingActionFor('Go to Phoenix mall at 5');
    expect(g?.kind, ThingActionKind.directions);
    expect(g?.uri.toString(), 'geo:0,0?q=Phoenix%20mall');
    expect(kind('Go to bed by 11'), isNull);
    expect(kind('Go to sleep'), isNull);
  });

  test('links and named apps open', () {
    final yt = thingActionFor('Finish course', notes: 'https://youtu.be/abc.');
    expect((yt?.kind, yt?.label), (ThingActionKind.link, 'Watch'));
    expect(yt?.uri.toString(), 'https://youtu.be/abc');
    final app = thingActionFor('Order dinner on Swiggy');
    expect((app?.kind, app?.label), (ThingActionKind.app, 'Open Swiggy'));
    expect(thingActionFor('Book an Uber to the airport')?.label, 'Open Uber');
    expect(
      thingActionFor('Watch Panchayat on Prime Video')?.label,
      'Open Prime Video',
    );
    expect(kind('Watch Panchayat on youtube'), ThingActionKind.watch);
  });

  test('a Telegram channel opens in Telegram', () {
    final a = thingActionFor('Movie night t.me/cinemahub');
    expect(a?.kind, ThingActionKind.link);
    expect(a?.uri.toString(), 'https://t.me/cinemahub');
    expect(thingActionFor('Open Telegram')?.label, 'Open Telegram');
  });

  test('plain to-dos have no action', () {
    for (final t in [
      'Buy milk',
      'Gym 45m',
      'Recall the plan',
      'Pay rent',
      '',
    ]) {
      expect(kind(t), isNull, reason: t);
    }
  });
}

class _Apps extends OpenApps {
  final opened = <(String, String?)>[];
  bool installed = true;
  @override
  Future<bool> view(Uri uri, {String? package}) async {
    if (package != null && !installed) return false;
    opened.add(('$uri', package));
    return true;
  }

  @override
  Future<bool> launch(String package) async {
    if (!installed) return false;
    opened.add(('launch', package));
    return true;
  }
}

class _AllUnlocked extends UnlockedFeaturesNotifier {
  @override
  Set<AscentFeature> build() => AscentFeature.values.toSet();
}

void widgetTests() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  TodayActivityItem item(String title, int id) => TodayActivityItem(
    id: title,
    title: title,
    sourceType: 'task',
    status: TodayActivityStatus.notStarted,
    elapsedSecondsToday: 0,
    categoryTag: 'general',
    linkedTaskId: id,
    plannedDate: today,
  );

  Future<_Apps> pump(WidgetTester t, {bool installed = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final apps = _Apps()..installed = installed;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          openAppsProvider.overrideWithValue(apps),
          unlockedFeaturesProvider.overrideWith(_AllUnlocked.new),
          todayActivitiesProvider.overrideWith(
            (ref) => Stream.value([
              item('Watch Dune trailer', 1),
              item('Order dinner on Swiggy', 2),
              item('Buy milk', 3),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(child: HomeThingsSection()),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    return apps;
  }

  testWidgets('a row opens its app in one tap; plain ones have no button', (
    t,
  ) async {
    final apps = await pump(t);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home_open_Buy milk')),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );
    await t.tap(find.byKey(const ValueKey('home_open_Watch Dune trailer')));
    await t.pump();
    expect(apps.opened.single.$2, 'com.google.android.youtube');
    expect(apps.opened.single.$1, contains('search_query=Dune+trailer'));
    await t.tap(find.byKey(const ValueKey('home_open_Order dinner on Swiggy')));
    await t.pump();
    expect(apps.opened.last, ('launch', 'in.swiggy.android'));
  });

  testWidgets('an app that isn’t installed opens on the web', (t) async {
    final apps = await pump(t, installed: false);
    await t.tap(find.byKey(const ValueKey('home_open_Order dinner on Swiggy')));
    await t.pump();
    expect(apps.opened.single, ('https://www.swiggy.com', null));
  });
}
