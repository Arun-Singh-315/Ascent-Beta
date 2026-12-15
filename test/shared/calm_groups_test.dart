import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/shared/widgets/calm_groups.dart';
import 'package:ascent/shared/widgets/grouped_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final built = <int>{};

  Future<void> pump(
    WidgetTester t,
    int n, {
    double scale = 1,
    double width = 390,
    bool dark = false,
  }) async {
    built.clear();
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? AscentTheme.dark() : AscentTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                child: CalmSummary(
                  numbers: [
                    ('12', 'Taking'),
                    ('1,23,456', 'Doses left today'),
                    ('0', 'Running low'),
                  ],
                  actionLabel: 'Take 9:00 am doses',
                ),
              ),
              CalmGroups(
                groups: [
                  CalmGroup(
                    id: 'a',
                    title: 'A group with a long enough name',
                    count: n,
                    trailing: '₹1,234 spent',
                    row: (_, i) {
                      built.add(i);
                      return GroupedRow(title: 'Row $i', subtitle: 'More');
                    },
                  ),
                  CalmGroup(
                    id: 'old',
                    title: 'Old',
                    count: 2,
                    folded: true,
                    row: (_, i) => GroupedRow(title: 'Old $i'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final n in [0, 1, 6, 10, 500]) {
    testWidgets('$n items: five, then the rest on request', (t) async {
      await pump(t, n);
      expect(find.text('A group with a long enough name · $n'), findsOneWidget);
      final more = find.byKey(const ValueKey('group_more_a'));
      // One over the limit is simply shown.
      expect(built.length, n <= 6 ? n : 5);
      expect(more, n <= 6 ? findsNothing : findsOneWidget);
      if (n > 6) {
        expect(find.text('+${n - 5} more'), findsOneWidget);
        await t.tap(more);
        await t.pumpAndSettle();
        expect(more, findsNothing);
        // Lazy: 500 items never build 500 rows.
        expect(built.length, n == 10 ? 10 : lessThan(40));
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a header folds and opens its group', (t) async {
    await pump(t, 3);
    expect(find.text('Old 0'), findsNothing);
    await t.tap(find.byKey(const ValueKey('group_old')));
    await t.tap(find.byKey(const ValueKey('group_a')));
    await t.pumpAndSettle();
    expect(find.text('Old 0'), findsOneWidget);
    expect(find.text('Row 0'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 px at 2.0x text dark=$dark', (t) async {
      await pump(t, 10, scale: 2, width: 320, dark: dark);
      expect(t.takeException(), isNull);
    });
  }
}
