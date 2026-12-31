import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/empty_state.dart';
import 'money_activity.dart';
import 'money_chart.dart';
import 'money_data.dart';
import 'money_more_screens.dart';

/// Dedicated Charts & Insights screen with period switcher, full-width trend
/// chart, centered category donut chart, and clean breakdown card.
class MoneyChartsScreen extends ConsumerWidget {
  const MoneyChartsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final period = ref.watch(moneyPeriodProvider);
    final range = MoneyRange.of(period, DateTime.now());
    final txns = ref.watch(moneyTxnsProvider(range)).value ?? const [];
    final budget = ref.watch(overallBudgetStreamProvider).value;
    final o = MoneyOverview.build(
      period,
      range,
      txns,
      monthlyBudget: budget?.monthlyLimit,
    );
    final sorted = o.now.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final totalOut = sorted.fold<int>(0, (s, e) => s + e.value);

    return MoneyScaffold(
      title: 'Charts & insights',
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          AppSpace.s8,
          AppSpace.s16,
          AppSpace.s24,
        ),
        children: [
          // Period switcher right at the top
          AscentSegmentedControl<MoneyPeriod>(
            selected: period,
            onChanged: (next) {
              AscentHaptics.selectionClick();
              ref.read(moneyPeriodProvider.notifier).set(next);
            },
            segments: const [
              AscentSegment(value: MoneyPeriod.week, label: 'Week'),
              AscentSegment(value: MoneyPeriod.month, label: 'Month'),
              AscentSegment(value: MoneyPeriod.year, label: 'Year'),
            ],
          ),
          const SizedBox(height: AppSpace.s16),
          if (o.now.spentMinor == 0)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: AppIcons.barChart,
                title: 'No spending yet',
                subtitle:
                    'Once you log a few expenses, trend lines and category shares appear here.',
              ),
            )
          else ...[
            // 1. Centered Donut / Ring Chart Card
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.pieChartOutline, size: 16, color: t.action),
                      const SizedBox(width: 7),
                      Text(
                        'CATEGORY MIX',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox(
                      width: 196,
                      height: 196,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(196, 196),
                            painter: _SpendingDonutPainter(
                              slices: [
                                for (final e in sorted.take(6))
                                  (
                                    value: e.value.toDouble(),
                                    color: categoryTint(context, e.key),
                                  ),
                              ],
                              trackColor: t.recessed,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'TOTAL SPENT',
                                style: AscentTextStyles.eyebrow.copyWith(
                                  color: t.labelTertiary,
                                  fontSize: 9.8,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                money(totalOut),
                                style: AscentTextStyles.tabular(
                                  AscentTextStyles.cardTitle,
                                ).copyWith(
                                  color: t.label,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final e in sorted.take(6))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: categoryTint(context, e.key),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${e.key} · ${totalOut > 0 ? ((e.value * 100) / totalOut).round() : 0}%',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                                fontSize: 11.8,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s16),
            // 2. Full-width Spending Trend Card
            AscentCard(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.barChart, size: 16, color: t.action),
                      const SizedBox(width: 7),
                      Text(
                        'SPENDING TREND',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s12),
                  MoneyChart(
                    o: o,
                    lastWord: lastPeriod(period, o.range),
                    labelOf: (i) => switch (period) {
                      MoneyPeriod.week => DateFormat(
                        'EEE',
                      ).format(o.range.from.add(Duration(days: i))),
                      MoneyPeriod.month => DateFormat('d MMM').format(
                        DateTime(
                          o.range.from.year,
                          o.range.from.month,
                          i + 1,
                        ),
                      ),
                      MoneyPeriod.year => DateFormat(
                        'MMM',
                      ).format(DateTime(o.range.from.year, i + 1)),
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s16),
            // 3. Share of Spending Card (single card — zero double-nesting!)
            AscentCard(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s16,
                AppSpace.s16,
                AppSpace.s8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.barChart, size: 16, color: t.action),
                      const SizedBox(width: 7),
                      Text(
                        'SHARE OF SPENDING',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s8),
                  CategoryBars(
                    summary: o.now,
                    embedded: true,
                    onTap: (c) => pushMoney(
                      context,
                      MoneyTransactionsScreen(category: c),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SpendingDonutPainter extends CustomPainter {
  _SpendingDonutPainter({required this.slices, required this.trackColor});
  final List<({double value, Color color})> slices;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 20.0;
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    final total = slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;

    var start = -math.pi / 2;
    final gap = slices.length > 1 ? 0.045 : 0.0;
    for (final s in slices) {
      final sweep = (s.value / total) * math.pi * 2 - gap;
      if (sweep <= 0.01) continue;
      canvas.drawArc(
        rect,
        start + gap / 2,
        sweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
      start += sweep + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SpendingDonutPainter old) =>
      old.slices != slices || old.trackColor != trackColor;
}
