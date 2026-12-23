import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/database_provider.dart';
import '../../shared/widgets/ascent_card.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/icons/app_icons.dart';
import 'money_activity.dart';
import 'money_chart.dart';
import 'money_data.dart';
import 'money_more_screens.dart';

/// Dedicated Charts & Insights screen — keeps Money's primary bank-style ledger
/// completely free of stock graphs until the user asks to see them.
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

    return MoneyScaffold(
      title: 'Charts & insights',
      body: o.now.spentMinor == 0
          ? const EmptyState(
              icon: AppIcons.barChart,
              title: 'No spending yet',
              subtitle:
                  'Once you log a few expenses, trend bars and category shares appear here.',
            )
          : ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s16,
                AppSpace.s8,
                AppSpace.s16,
                AppSpace.s24,
              ),
              children: [
                AscentCard(
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'SPENDING TREND',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelSecondary,
                        ),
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
                AscentCard(
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'SHARE OF SPENDING',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.s12),
                      CategoryBars(
                        summary: o.now,
                        onTap: (c) => pushMoney(
                          context,
                          MoneyTransactionsScreen(category: c),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
