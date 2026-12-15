import 'package:ascent/app/theme/page_shades.dart';
import 'package:ascent/core/providers/appearance_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const body = Color(0xFF1A2332);
  const hint = Color(0xFF5B677C);

  test('every shade keeps body text at 7:1 and hints at 4.5:1', () {
    for (final shade in PageShade.values) {
      for (final stop in shade.colors) {
        expect(_contrast(body, stop), greaterThanOrEqualTo(7), reason: shade.label);
        expect(_contrast(hint, stop), greaterThanOrEqualTo(4.5), reason: shade.label);
      }
    }
  });

  test('the shade is saved and read back, and unknown names fall back', () {
    final prefs = const AppearancePrefs().copyWith(shade: PageShade.linen);
    expect(AppearancePrefs.fromJson(prefs.toJson()).shade, PageShade.linen);
    expect(
      AppearancePrefs.fromJson({'shade': 'neon'}).shade,
      PageShade.pearl,
    );
  });

  testWidgets('PageShadeScope hands the shade down, Pearl without one', (
    tester,
  ) async {
    late PageShade inside, outside;
    await tester.pumpWidget(
      Column(
        children: [
          Builder(
            builder: (c) {
              outside = PageShadeScope.of(c);
              return const SizedBox();
            },
          ),
          PageShadeScope(
            shade: PageShade.mist,
            child: Builder(
              builder: (c) {
                inside = PageShadeScope.of(c);
                return const SizedBox();
              },
            ),
          ),
        ],
      ),
    );
    expect(outside, PageShade.pearl);
    expect(inside, PageShade.mist);
  });
}
