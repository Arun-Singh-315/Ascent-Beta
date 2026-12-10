import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/home_widgets/home_widget_pins.dart';
import 'package:ascent/features/home_widgets/home_widgets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePins implements HomeWidgetPins {
  _FakePins({required this.can, this.placedNow = const {}});
  final bool can;
  final Set<HomeWidgetKind> placedNow;
  final pinned = <HomeWidgetKind>[];

  @override
  Future<bool> canPin() async => can;
  @override
  Future<Set<HomeWidgetKind>> placed() async => placedNow;
  @override
  Future<bool> pin(HomeWidgetKind kind) async {
    pinned.add(kind);
    return true;
  }
}

void main() {
  Future<void> pump(WidgetTester t, _FakePins pins, {bool dark = false}) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [homeWidgetPinsProvider.overrideWithValue(pins)],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: const HomeWidgetsScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('Add asks the launcher; placed ones show a tick', (t) async {
    final pins = _FakePins(can: true, placedNow: {HomeWidgetKind.water});
    await pump(t, pins);
    expect(find.byKey(const ValueKey('widget_add_water')), findsNothing);
    expect(find.byKey(const ValueKey('widget_on_water')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('widget_add_now')));
    await t.pump();
    expect(pins.pinned, [HomeWidgetKind.now]);
    expect(find.text('Tap Add on the prompt to place Now'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('no pinning: steps to add by hand, no Add buttons', (t) async {
    await pump(t, _FakePins(can: false));
    expect(find.text('Add one by hand'), findsOneWidget);
    expect(find.byKey(const ValueKey('widget_add_now')), findsNothing);
  });

  testWidgets('320 px at 2x text, dark: no overflow', (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(t, _FakePins(can: true), dark: true);
    expect(t.takeException(), isNull);
  });
}
