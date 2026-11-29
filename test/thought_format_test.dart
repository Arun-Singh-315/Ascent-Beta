import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/app/theme/calm_blue_palette.dart';
import 'package:ascent/shared/utils/thought_format.dart';
import 'package:ascent/shared/widgets/thought_format_bar.dart';
import 'package:ascent/shared/widgets/thought_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _v(String text, int start, [int? end]) => TextEditingValue(
  text: text,
  selection: TextSelection(baseOffset: start, extentOffset: end ?? start),
);

void main() {
  group('line markers', () {
    test('bullet toggles on and off the caret line', () {
      final on = ThoughtFormat.toggleLine(_v('a\nbuy milk', 4), '• ');
      expect(on.text, 'a\n• buy milk');
      expect(on.selection.baseOffset, 6);
      final off = ThoughtFormat.toggleLine(on, '• ');
      expect(off.text, 'a\nbuy milk');
    });

    test('switching replaces the old marker', () {
      final v = ThoughtFormat.toggleLine(_v('• call mom', 3), '☐ ');
      expect(v.text, '☐ call mom');
      expect(ThoughtFormat.lineMarker(v), '☐ ');
    });

    test('a selection over lines marks each non-empty line', () {
      final v = ThoughtFormat.toggleLine(_v('one\n\ntwo', 0, 8), '• ');
      expect(v.text, '• one\n\n• two');
    });

    test('heading', () {
      final v = ThoughtFormat.toggleLine(_v('Weekend', 0), '# ');
      expect(v.text, '# Weekend');
      expect(ThoughtFormat.lineMarker(v), '# ');
    });
  });

  group('wrap', () {
    test('selection is highlighted and unhighlighted', () {
      final on = ThoughtFormat.toggleWrap(_v('a big idea', 2, 5), '==');
      expect(on.text, 'a ==big== idea');
      final off = ThoughtFormat.toggleWrap(_v(on.text, 4, 7), '==');
      expect(off.text, 'a big idea');
    });

    test('no selection marks the word at the caret', () {
      final v = ThoughtFormat.toggleWrap(_v('a big idea', 3), '**');
      expect(v.text, 'a **big** idea');
    });

    test('a blank spot inserts a pair with the caret inside', () {
      final v = ThoughtFormat.toggleWrap(_v('a ', 2), '==');
      expect(v.text, 'a ====');
      expect(v.selection.baseOffset, 4);
    });

    test('spaces stay outside the marks', () {
      final v = ThoughtFormat.toggleWrap(_v('a big idea', 1, 6), '==');
      expect(v.text, 'a ==big== idea');
    });
  });

  test('plain strips every mark', () {
    expect(
      ThoughtFormat.plain('# Trip\nA ==big== and **bold** day'),
      'Trip\nA big and bold day',
    );
  });

  testWidgets('rich text highlights, bolds and drops markers', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: const Scaffold(
          body: ThoughtRichText(
            '# Plan\nA ==big== **bold** day',
            style: TextStyle(fontSize: 15),
          ),
        ),
      ),
    );
    final rich = tester.widget<RichText>(find.byType(RichText).first);
    final plain = rich.text.toPlainText();
    expect(plain, 'Plan\nA big bold day');
    TextSpan? marked;
    rich.text.visitChildren((s) {
      if (s is TextSpan && s.text == 'big') marked = s;
      return true;
    });
    expect(marked?.style?.backgroundColor, CalmBluePalette.mark);
  });

  for (final dark in [false, true]) {
    testWidgets('format bar edits the field (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      final c = TextEditingController(text: 'call mom');
      c.selection = const TextSelection.collapsed(offset: 2);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2),
              ),
              child: Column(
                children: [
                  TextField(controller: c),
                  ThoughtFormatBar(controller: c),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('thought_format_checklist')));
      await tester.pump();
      expect(c.text, '☐ call mom');
      await tester.tap(find.byKey(const ValueKey('thought_format_bold')));
      await tester.pump();
      expect(c.text, '☐ **call** mom');
      expect(tester.takeException(), isNull);
    });
  }
}
