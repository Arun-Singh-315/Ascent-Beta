import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/money/money_chart.dart';
import 'package:ascent/features/money/money_data.dart';
import 'package:ascent/core/finance/fin_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('running totals and the pace', () {
    expect(runningTotal([100, 0, 50]), [100, 100, 150]);
    expect(runningTotal(const []), isEmpty);
    // Too early in the period to say, or nothing spent.
    expect(projectedSpend(1000, 3, 30), isNull);
    expect(projectedSpend(0, 15, 30), isNull);
    expect(projectedSpend(1000, 10, 30), 3000);
  });

  testWidgets('drag along the line to read a day', (t) async {
    final from = DateTime(2026, 12);
    final o = MoneyOverview(
      range: MoneyRange(from, DateTime(2027), DateTime(2026, 11), from),
      now: FinSummary.of(const [], from: from, to: from),
      prev: FinSummary.of(const [], from: from, to: from),
      bars: [for (var i = 0; i < 31; i++) i < 10 ? 50000 : 0],
      prevBars: [for (var i = 0; i < 30; i++) 40000],
      today: 9,
      barLabels: const [],
      current: const [],
    );
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: MoneyChart(
              o: o,
              lastWord: 'last month',
              labelOf: (i) => '${i + 1} Dec',
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Drag along the line to see any day'), findsOneWidget);
    final box = t.getRect(find.byKey(const ValueKey('money_chart')));
    final g = await t.startGesture(box.centerLeft + const Offset(2, 0));
    await g.moveBy(Offset(box.width * 4 / 30, 0));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('5 Dec · ₹2,500 so far'), findsOneWidget);
    expect(find.textContaining('last month ₹2,000'), findsOneWidget);
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Drag along the line to see any day'), findsOneWidget);
  });
}
