import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ascent/core/providers/home_layout_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';

Future<ProviderContainer> _container([
  Map<String, Object> prefs = const {},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(p)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults show the main cards; check-in and Vault start hidden', () {
    final d = HomeLayout.defaults();
    expect(d.order, homeSections.keys.toList());
    expect(d.shown, [
      'apps',
      'buddy',
      'wrapup',
      'things',
      'thoughts',
      'life',
      'promises',
      'travel',
    ]);
  });

  test('a broken saved layout falls back to the defaults', () async {
    final c = await _container({homeLayoutPreferenceKey: '{broken'});
    expect(c.read(homeLayoutProvider).shown, HomeLayout.defaults().shown);
  });

  test('order and hidden cards persist across launches', () async {
    final c = await _container();
    final layout = HomeLayout.defaults().move('life', -1).show('travel', false);
    await c.read(homeLayoutProvider.notifier).save(layout);
    final raw = c
        .read(sharedPreferencesProvider)
        .getString(homeLayoutPreferenceKey)!;
    final back = HomeLayout.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    expect(back.shown, [
      'apps',
      'buddy',
      'wrapup',
      'things',
      'life',
      'thoughts',
      'promises',
    ]);
  });

  test('move skips hidden cards and stops at the ends', () {
    final layout = HomeLayout.defaults().show('thoughts', false);
    expect(layout.move('life', -1).shown.take(5), [
      'apps',
      'buddy',
      'wrapup',
      'life',
      'things',
    ]);
    // Stepping over a card that is empty right now.
    expect(layout.move('things', -1, skip: {'wrapup'}).shown.take(4), [
      'apps',
      'things',
      'wrapup',
      'buddy',
    ]);
    expect(layout.move('apps', -1).order, layout.order);
    expect(layout.move('travel', 1).order, layout.order);
  });

  test('unknown and duplicate ids never corrupt a layout', () {
    final layout = HomeLayout.fromJson({
      'version': 3,
      'order': ['life', 'bad', 'life'],
      'visible': ['life', 'bad'],
      'known': homeSections.keys.toList(),
    });
    expect(layout.order.first, 'life');
    expect(layout.order.toSet(), homeSections.keys.toSet());
    expect(layout.order.length, homeSections.length);
    expect(layout.visible, {'life'});
  });

  test('an older layout keeps only the choices Home honoured then', () {
    final old = HomeLayout.fromJson({
      'version': 2,
      'order': ['mind', 'today', 'promises', 'checkin', 'vault'],
      'visible': ['checkin', 'vault'],
      'tools': <String>[],
      'shortcuts': ['focus'],
    });
    // Things/Thoughts/Life always showed on v7, so they stay shown.
    expect(old.visible, containsAll(['things', 'thoughts', 'life']));
    expect(old.visible, containsAll(['checkin', 'vault']));
    expect(old.visible, isNot(contains('promises')));
  });

  test('Vault stays off for old layouts that had it as a shortcut', () {
    final old = HomeLayout.fromJson({
      'version': 1,
      'order': ['vault'],
      'visible': ['vault'],
      'tools': <String>[],
    });
    expect(old.visible, isNot(contains('vault')));
  });

  test('older names still find their card', () {
    expect(homeSectionId('mind'), 'thoughts');
    expect(homeSectionId('today'), 'things');
    expect(homeSectionId('life'), 'life');
    expect(homeSectionId('nope'), isNull);
  });
}
