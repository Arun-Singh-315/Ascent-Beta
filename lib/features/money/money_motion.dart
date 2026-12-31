import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import 'money_activity.dart' show money;

/// Smoothly rolling tabular currency readout for Money heroes and Home cards.
/// Formats integer paise/minor units through [money] so ₹ Indian grouping is
/// always preserved. Finite animation — safe for `pumpAndSettle`.
class AnimatedRupeeCounter extends StatelessWidget {
  const AnimatedRupeeCounter({
    super.key,
    required this.amountMinor,
    this.style,
    this.prefix = '',
    this.zeroText = '–',
    this.duration = const Duration(milliseconds: 460),
    this.maxLines = 1,
  });

  final int amountMinor;
  final TextStyle? style;
  final String prefix;
  final String zeroText;
  final Duration duration;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = AscentTextStyles.tabular(
      style ?? AscentTextStyles.bigNumber,
    );
    if (amountMinor == 0) {
      return Text(zeroText, maxLines: maxLines, style: effectiveStyle);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        '$prefix${money(amountMinor)}',
        maxLines: maxLines,
        style: effectiveStyle,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: amountMinor.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(
        '$prefix${money(v.round())}',
        maxLines: maxLines,
        style: effectiveStyle,
      ),
    );
  }
}

/// Private-banking daily spend-pace bar showing spend progress against budget
/// with a crisp vertical marker for how far through the current month we are.
class MoneyBudgetPaceBar extends StatelessWidget {
  const MoneyBudgetPaceBar({
    super.key,
    required this.spentRatio,
    required this.monthElapsedRatio,
    required this.overBudget,
    this.height = 7,
  });

  final double spentRatio;
  final double monthElapsedRatio;
  final bool overBudget;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clamped = spentRatio.clamp(0.0, 1.0);
    final elapsed = monthElapsedRatio.clamp(0.04, 0.96);
    final fillColor = overBudget
        ? t.danger
        : clamped > elapsed + 0.08
        ? t.warning
        : t.money;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final markerX = (w * elapsed).clamp(3.0, math.max(3.0, w - 3.0));
        return SizedBox(
          height: height + 6,
          child: Stack(
            alignment: Alignment.centerLeft,
            clipBehavior: Clip.none,
            children: [
              Container(
                height: height,
                width: w,
                decoration: BoxDecoration(
                  color: t.recessed,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              AnimatedContainer(
                duration: Duration(milliseconds: reduce ? 0 : 480),
                curve: Curves.easeOutCubic,
                height: height,
                width: w * clamped,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(fillColor, Colors.white, 0.14)!,
                      fillColor,
                    ],
                  ),
                ),
              ),
              if (!overBudget)
                Positioned(
                  left: markerX - 1.25,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2.5,
                    decoration: BoxDecoration(
                      color: t.label.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Sleek In vs Out vs Bills-due horizontal balance bar for the obsidian
/// private-banking hero card.
class MoneyCashflowBar extends StatelessWidget {
  const MoneyCashflowBar({
    super.key,
    required this.incomeMinor,
    required this.spentMinor,
    required this.billsDueMinor,
    required this.inColor,
    required this.spentColor,
    required this.billsColor,
    required this.trackColor,
  });

  final int incomeMinor;
  final int spentMinor;
  final int billsDueMinor;
  final Color inColor;
  final Color spentColor;
  final Color billsColor;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final total = math.max(
      1,
      math.max(incomeMinor, spentMinor + billsDueMinor),
    );
    final spentFrac = (spentMinor / total).clamp(0.0, 1.0);
    final billsFrac = (billsDueMinor / total).clamp(0.0, 1.0 - spentFrac);
    final freeFrac = incomeMinor > 0
        ? (1.0 - spentFrac - billsFrac).clamp(0.0, 1.0)
        : 0.0;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 6,
        color: trackColor,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: reduce ? 1 : 0, end: 1),
          duration: Duration(milliseconds: reduce ? 0 : 520),
          curve: Curves.easeOutCubic,
          builder: (_, t, _) => Row(
            children: [
              if (spentFrac * t > 0.005)
                Flexible(
                  flex: (spentFrac * t * 1000).round().clamp(1, 1000),
                  child: Container(color: spentColor),
                ),
              if (billsFrac * t > 0.005) ...[
                const SizedBox(width: 2),
                Flexible(
                  flex: (billsFrac * t * 1000).round().clamp(1, 1000),
                  child: Container(color: billsColor),
                ),
              ],
              if (freeFrac * t > 0.005) ...[
                const SizedBox(width: 2),
                Flexible(
                  flex: (freeFrac * t * 1000).round().clamp(1, 1000),
                  child: Container(color: inColor.withValues(alpha: 0.72)),
                ),
              ],
              if ((spentFrac + billsFrac + freeFrac) * t < 0.995)
                Spacer(
                  flex: ((1.0 - (spentFrac + billsFrac + freeFrac) * t) * 1000)
                      .round()
                      .clamp(1, 1000),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Safe-to-spend-per-day calculation for the current month.
/// Returns `null` when no monthly budget is set or month is already over budget.
({int perDayMinor, int daysLeft})? computeSafeToSpendPerDay({
  required DateTime now,
  required int budgetLeftMinor,
}) {
  if (budgetLeftMinor <= 0) return null;
  final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
  final daysLeft = (daysInMonth - now.day + 1).clamp(1, 31);
  return (perDayMinor: budgetLeftMinor ~/ daysLeft, daysLeft: daysLeft);
}

/// Fraction of the current calendar month elapsed (0..1).
double monthElapsedFraction(DateTime now) {
  final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
  return (now.day / daysInMonth).clamp(0.0, 1.0);
}
