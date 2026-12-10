import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/home/v7/home_empty.dart';
import 'package:ascent/shared/widgets/ascent_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  for (final dark in [false, true]) {
    testWidgets('empty card is centred, tappable and fits 320 px at 2x '
        '(${dark ? 'dark' : 'light'})', (t) async {
      var tapped = '';
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: HomeEmpty(
                  glyph: AscentGlyph.things,
                  color: Colors.blue,
                  title: 'Your day is wide open',
                  message: 'Add what you want to get done. Tap one to try:',
                  starters: [
                    for (final s in ['Drink water at 11', 'Read 20 min'])
                      (label: s, onTap: () => tapped = s),
                  ],
                  actionLabel: 'Add a thing',
                  onAction: () => tapped = 'action',
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      final title = t.widget<Text>(find.text('Your day is wide open'));
      expect(title.textAlign, TextAlign.center);
      await t.tap(find.byKey(const ValueKey('home_starter_Read 20 min')));
      expect(tapped, 'Read 20 min');
      await t.tap(find.text('Add a thing'));
      expect(tapped, 'action');
    });
  }
}
