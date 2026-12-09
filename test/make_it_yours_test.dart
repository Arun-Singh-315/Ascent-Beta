import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/providers/appearance_provider.dart';
import 'package:ascent/core/providers/home_layout_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/home_layout_screen.dart';
import 'package:ascent/features/home/widgets/home_section_menu.dart';
import 'package:ascent/features/settings/make_it_yours_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

late ProviderContainer _c;

Future<void> _pump(
  WidgetTester t,
  Widget page, {
  bool dark = false,
  double scale = 1,
  Size size = const Size(390, 844),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  _c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(_c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: _c,
      child: MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  for (final dark in [false, true]) {
    testWidgets('Make it yours fits 320 px at text 2.0, dark=$dark', (t) async {
      await _pump(
        t,
        const MakeItYoursScreen(),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('make_it_yours_preview')), findsOne);
    });
  }

  testWidgets('a choice applies at once and reset offers undo', (t) async {
    await _pump(t, const MakeItYoursScreen());
    expect(find.byKey(const ValueKey('make_it_yours_reset')), findsNothing);

    await t.tap(find.text('Compact'));
    await t.pumpAndSettle();
    expect(_c.read(appearanceProvider).density, HomeDensity.compact);
    expect(find.text('More of your day on one screen.'), findsOne);

    await t.scrollUntilVisible(
      find.byKey(const ValueKey('make_it_yours_reset')),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('make_it_yours_list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.drag(
      find.byKey(const ValueKey('make_it_yours_list')),
      const Offset(0, -300),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('make_it_yours_reset')));
    await t.pumpAndSettle();
    expect(_c.read(appearanceProvider).isDefault, isTrue);
    await t.tap(find.text('Undo'));
    await t.pump();
    expect(_c.read(appearanceProvider).density, HomeDensity.compact);
  });

  for (final dark in [false, true]) {
    testWidgets('Your Home lists every card at text 2.0, dark=$dark', (
      t,
    ) async {
      await _pump(
        t,
        const HomeLayoutScreen(),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('home_layout_apps')), findsOne);
    });
  }

  testWidgets('a switch hides a card and reset brings it back', (t) async {
    await _pump(t, const HomeLayoutScreen());
    await t.tap(find.byKey(const ValueKey('home_layout_switch_thoughts')));
    await t.pumpAndSettle();
    expect(_c.read(homeLayoutProvider).visible, isNot(contains('thoughts')));

    await t.ensureVisible(find.byKey(const ValueKey('home_layout_reset')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('home_layout_reset')));
    await t.pump();
    expect(_c.read(homeLayoutProvider).visible, contains('thoughts'));
  });

  testWidgets('long-press a Home card to move or hide it, with undo', (
    t,
  ) async {
    await _pump(
      t,
      const Scaffold(
        body: HomeSectionMenu(
          id: 'thoughts',
          child: SizedBox(height: 200, child: Text('Thoughts card')),
        ),
      ),
    );
    await t.longPress(find.text('Thoughts card'));
    await t.pumpAndSettle();
    expect(find.text('Move up'), findsOne);
    expect(find.text('Move down'), findsOne);

    await t.tap(find.text('Move up'));
    await t.pumpAndSettle();
    final shown = _c.read(homeLayoutProvider).shown;
    expect(shown.indexOf('thoughts'), lessThan(shown.indexOf('things')));

    await t.longPress(find.text('Thoughts card'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hide from Home'));
    await t.pumpAndSettle();
    expect(_c.read(homeLayoutProvider).visible, isNot(contains('thoughts')));
    await t.tap(find.text('Undo'));
    await t.pump();
    expect(_c.read(homeLayoutProvider).visible, contains('thoughts'));
  });
}
