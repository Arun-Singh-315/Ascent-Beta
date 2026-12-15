import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/app/theme/calm_blue_palette.dart';
import 'package:ascent/app/theme/look_recipe.dart';
import 'package:ascent/core/providers/look_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/settings/design_lab_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  late SharedPreferences prefs;

  Future<ProviderContainer> pump(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, child) => Consumer(
            builder: (context, ref, _) => LookScope(
              look: ref.watch(lookProvider),
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
            ),
          ),
          home: const DesignLabScreen(),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    return c;
  }

  test('text on every top card colour stays readable', () {
    for (final h in HeroTone.values) {
      for (final stop in h.colors) {
        for (final ink in [
          CalmBluePalette.onAction,
          CalmBluePalette.onTopLabelSecondary,
          CalmBluePalette.onTopLabelTertiary,
        ]) {
          expect(
            _contrast(ink, stop),
            greaterThanOrEqualTo(4.5),
            reason: h.label,
          );
        }
      }
    }
  });

  test('a look is saved and read back; nonsense falls back to standard', () {
    const look = LookRecipe(
      radius: 18,
      edge: .5,
      shadow: .7,
      hero: HeroTone.sea,
    );
    expect(LookRecipe.fromJson(look.toJson()), look);
    expect(
      LookRecipe.fromJson({'radius': 400, 'edge': 'x', 'hero': 'neon'}),
      LookRecipe.standard,
    );
    expect(
      look.toDart(),
      'LookRecipe(radius: 18, edge: 0.5, shadow: 0.7, hero: HeroTone.sea)',
    );
  });

  test('no border and no shadow when both are at zero, none at night', () {
    const flat = LookRecipe(edge: 0, shadow: 0);
    expect(flat.card(dark: false).border, isNull);
    expect(flat.card(dark: false).boxShadow, isNull);
    expect(const LookRecipe(shadow: 1).card(dark: true).boxShadow, isNull);
  });

  testWidgets('a knob restyles the cards at once and is saved', (t) async {
    final c = await pump(t);
    BorderRadius hero() =>
        (t.widget<Container>(find.byKey(const ValueKey('lab_hero'))).decoration!
                    as BoxDecoration)
                .borderRadius!
            as BorderRadius;
    expect(hero().topLeft.x, 24);
    await t.tap(find.byKey(const ValueKey('lab_preset_Crisp')));
    await t.pump();
    expect(hero().topLeft.x, 16);
    expect(c.read(lookProvider).hero, HeroTone.graphite);
    expect(prefs.getString(lookPreferenceKey), contains('graphite'));
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at text 2.0, dark=$dark', (t) async {
      await pump(t, size: const Size(320, 640), scale: 2, dark: dark);
      expect(t.takeException(), isNull);
      for (final list in ['lab_samples', 'lab_knobs']) {
        for (var i = 0; i < 6; i++) {
          await t.drag(find.byKey(ValueKey(list)), const Offset(0, -220));
          await t.pump(const Duration(milliseconds: 200));
          expect(t.takeException(), isNull);
        }
      }
    });
  }
}
