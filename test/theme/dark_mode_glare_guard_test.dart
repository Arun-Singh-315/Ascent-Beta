import 'dart:io';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/app/theme/calm_blue_palette.dart';
import 'package:ascent/shared/widgets/ascent_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('Dark mode anti-glare & bordered-transparent buttons', () {
    test('Dark bordered button tokens meet contrast & anti-glare rules', () {
      expect(
        CalmBluePalette.darkActionFill.computeLuminance(),
        lessThanOrEqualTo(0.10),
      );
      expect(
        _contrast(CalmBluePalette.darkActionFill, CalmBluePalette.darkOnAction),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          CalmBluePalette.darkBtnPrimaryEdge,
          CalmBluePalette.darkElevated,
        ),
        greaterThanOrEqualTo(3.5),
      );
      expect(
        _contrast(
          CalmBluePalette.darkBtnPrimaryInk,
          CalmBluePalette.darkElevated,
        ),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        _contrast(
          CalmBluePalette.darkBtnDangerInk,
          CalmBluePalette.darkElevated,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets(
      'AscentButton.primary in dark mode is transparent-inner bordered with no glow',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AscentTheme.dark(),
            home: Scaffold(
              body: Center(
                child: AscentButton.primary(
                  label: 'Mark done',
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final boxes = tester.widgetList<Container>(find.byType(Container));
        final pill = boxes.firstWhere((c) {
          final d = c.decoration;
          return d is BoxDecoration &&
              d.border != null &&
              d.color == Colors.transparent;
        });
        final dec = pill.decoration! as BoxDecoration;
        expect(dec.color, Colors.transparent);
        expect(dec.border!.top.color, CalmBluePalette.darkBtnPrimaryEdge);
        final text = tester.widget<Text>(find.text('Mark done'));
        expect(text.style?.color, CalmBluePalette.darkBtnPrimaryInk);
      },
    );

    test(
      'No raw FilledButton, ElevatedButton, or g.clay fills remain in lib/features/',
      () {
        final rawFilled = RegExp(r'\b(FilledButton|ElevatedButton)\b');
        final clayFill = RegExp(
          r'(backgroundColor|selectedColor):\s*[^,\n]*clay',
        );
        final violations = <String>[];
        for (final entity in Directory(
          'lib/features',
        ).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final lines = entity.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            final line = lines[i];
            if (rawFilled.hasMatch(line)) {
              violations.add('${entity.path}:${i + 1}: $line');
            }
            if (clayFill.hasMatch(line)) {
              violations.add('${entity.path}:${i + 1}: $line');
            }
          }
        }
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );
  });
}
