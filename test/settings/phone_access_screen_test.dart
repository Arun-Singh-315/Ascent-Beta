import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/settings/phone_access_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeGate extends PhoneAccessGateway {
  final on = <PhoneAccess>{PhoneAccess.notifications};
  final asked = <PhoneAccess>[];
  @override
  Future<bool> granted(PhoneAccess a) async => on.contains(a);
  @override
  Future<void> ask(PhoneAccess a) async {
    asked.add(a);
    on.add(a);
  }

  @override
  Future<void> openAppInfo() async {}
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<_FakeGate> pump(
    WidgetTester t, {
    bool dark = false,
    double scale = 1,
  }) async {
    final gate = _FakeGate();
    await t.pumpWidget(
      ProviderScope(
        overrides: [phoneAccessGatewayProvider.overrideWithValue(gate)],
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: const PhoneAccessScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return gate;
  }

  testWidgets('lists every permission with its state; Turn on asks', (t) async {
    final gate = await pump(t);
    expect(find.text('1 of 7 allowed'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('phone_access_on_notifications')),
      findsOneWidget,
    );
    for (final a in [
      PhoneAccess.alarms,
      PhoneAccess.battery,
      PhoneAccess.contacts,
      PhoneAccess.location,
      PhoneAccess.sms,
      PhoneAccess.paymentAlerts,
    ]) {
      expect(
        find.byKey(ValueKey('phone_access_turn_on_${a.name}')),
        findsOneWidget,
      );
    }
    await t.tap(find.byKey(const ValueKey('phone_access_turn_on_location')));
    await t.pumpAndSettle();
    expect(gate.asked, [PhoneAccess.location]);
    expect(find.text('2 of 7 allowed'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('phone_access_on_location')),
      findsOneWidget,
    );
    await t.pump(const Duration(seconds: 5));
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at text scale 2 (${dark ? 'dark' : 'light'})', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pump(t, dark: dark, scale: 2);
      expect(t.takeException(), isNull);
    });
  }
}
