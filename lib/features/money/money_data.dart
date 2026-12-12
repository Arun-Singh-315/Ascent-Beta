import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_summary.dart';
import '../../core/finance/fin_types.dart';
import '../../core/providers/database_provider.dart';

/// The period Money shows.
enum MoneyPeriod { week, month, year }

class MoneyPeriodNotifier extends Notifier<MoneyPeriod> {
  @override
  MoneyPeriod build() => MoneyPeriod.month;
  void set(MoneyPeriod p) => state = p;
}

final moneyPeriodProvider = NotifierProvider<MoneyPeriodNotifier, MoneyPeriod>(
  MoneyPeriodNotifier.new,
);

/// The current period and the one before it, for comparison. The previous
/// period is cut at the same point (Dec 1–5 against Nov 1–5), so five days
/// of a month are never compared with a whole month.
@immutable
class MoneyRange {
  const MoneyRange(this.from, this.to, this.prevFrom, this.prevTo);
  final DateTime from, to, prevFrom, prevTo;

  static MoneyRange of(MoneyPeriod p, DateTime now) {
    final (from, to, prevFrom) = switch (p) {
      MoneyPeriod.week => () {
        final s = DateTime(now.year, now.month, now.day - (now.weekday - 1));
        return (
          s,
          DateTime(s.year, s.month, s.day + 7),
          DateTime(s.year, s.month, s.day - 7),
        );
      }(),
      MoneyPeriod.month => (
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1),
        DateTime(now.year, now.month - 1),
      ),
      MoneyPeriod.year => (
        DateTime(now.year),
        DateTime(now.year + 1),
        DateTime(now.year - 1),
      ),
    };
    // The same stretch of the previous period, up to the end of today.
    final soFar = switch (p) {
      MoneyPeriod.week => DateTime(
        prevFrom.year,
        prevFrom.month,
        prevFrom.day + now.weekday,
      ),
      MoneyPeriod.month => DateTime(
        prevFrom.year,
        prevFrom.month,
        // A short previous month (Mar 31 against Feb) stops at its end.
        now.day + 1 > DateTime(prevFrom.year, prevFrom.month + 1, 0).day
            ? DateTime(prevFrom.year, prevFrom.month + 1, 0).day + 1
            : now.day + 1,
      ),
      MoneyPeriod.year => DateTime(prevFrom.year, now.month, now.day + 1),
    };
    return MoneyRange(from, to, prevFrom, soFar.isAfter(from) ? from : soFar);
  }

  @override
  bool operator ==(Object other) =>
      other is MoneyRange && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

/// Every transaction from the start of the previous period on, newest
/// first.
final moneyTxnsProvider = StreamProvider.autoDispose
    .family<List<FinanceTransaction>, MoneyRange>((ref, r) {
      final db = ref.watch(databaseProvider);
      return (db.select(db.financeTransactionTable)
            ..where(
              (t) =>
                  t.date.isBiggerOrEqualValue(r.prevFrom) &
                  t.date.isSmallerThanValue(r.to),
            )
            ..orderBy([
              (t) => OrderingTerm.desc(t.date),
              (t) => OrderingTerm.desc(t.id),
            ]))
          .watch();
    });

/// Everything Money's home shows, worked out in one place (amounts in
/// paise, calculated here, never guessed).
@immutable
class MoneyOverview {
  const MoneyOverview({
    required this.range,
    required this.now,
    required this.prev,
    required this.bars,
    required this.barLabels,
    required this.current,
    this.prevBars = const [],
    this.today = 0,
    this.budgetMinor,
  });

  /// Spending per bucket in the whole previous period (as many buckets as
  /// it had), for the dashed line.
  final List<int> prevBars;

  /// The bucket today falls in.
  final int today;
  final MoneyRange range;
  final FinSummary now, prev;

  /// Spending per bucket (day of the week / month, month of the year).
  final List<int> bars;
  final List<String> barLabels;

  /// This period's transactions, newest first.
  final List<FinanceTransaction> current;

  /// The budget for this period, when one is set (monthly budgets scale
  /// to weeks and years).
  final int? budgetMinor;

  int? get budgetLeftMinor =>
      budgetMinor == null ? null : budgetMinor! - now.spentMinor;

  /// Change in spending against the previous period, as a share (0.12 =
  /// 12% more). Null when a percentage would mislead: nothing to compare
  /// with, a tiny previous period (under ₹500) or a change beyond 3×.
  double? get trend {
    if (prev.spentMinor < 50000) return null;
    final t = (now.spentMinor - prev.spentMinor) / prev.spentMinor;
    return t.abs() > 2 ? null : t;
  }

  /// The change in rupees (paise), for when a percentage would mislead.
  int get changeMinor => now.spentMinor - prev.spentMinor;

  static MoneyOverview build(
    MoneyPeriod p,
    MoneyRange r,
    List<FinanceTransaction> all, {
    double? monthlyBudget,
  }) {
    final lines = [for (final t in all) FinEngine.lineOf(t)];
    final now = FinSummary.of(lines, from: r.from, to: r.to);
    final prev = FinSummary.of(lines, from: r.prevFrom, to: r.prevTo);
    final n = switch (p) {
      MoneyPeriod.week => 7,
      MoneyPeriod.month => DateTime(r.from.year, r.from.month + 1, 0).day,
      MoneyPeriod.year => 12,
    };
    final bars = List<int>.filled(n, 0);
    for (final l in lines) {
      if (l.currency != 'INR' ||
          l.at.isBefore(r.from) ||
          !l.at.isBefore(r.to)) {
        continue;
      }
      final i = switch (p) {
        MoneyPeriod.week => l.at.weekday - 1,
        MoneyPeriod.month => l.at.day - 1,
        MoneyPeriod.year => l.at.month - 1,
      };
      if (l.kind.isSpending) bars[i] += l.amountMinor;
      if (l.kind.reducesSpending) bars[i] -= l.amountMinor;
    }
    final pn = switch (p) {
      MoneyPeriod.week => 7,
      MoneyPeriod.month => DateTime(r.from.year, r.from.month, 0).day,
      MoneyPeriod.year => 12,
    };
    final prevBars = List<int>.filled(pn, 0);
    for (final l in lines) {
      if (l.currency != 'INR' ||
          l.at.isBefore(r.prevFrom) ||
          !l.at.isBefore(r.from)) {
        continue;
      }
      final i = switch (p) {
        MoneyPeriod.week => l.at.weekday - 1,
        MoneyPeriod.month => l.at.day - 1,
        MoneyPeriod.year => l.at.month - 1,
      };
      if (l.kind.isSpending) prevBars[i] += l.amountMinor;
      if (l.kind.reducesSpending) prevBars[i] -= l.amountMinor;
    }
    for (var i = 0; i < n; i++) {
      if (bars[i] < 0) bars[i] = 0;
    }
    for (var i = 0; i < pn; i++) {
      if (prevBars[i] < 0) prevBars[i] = 0;
    }
    final clock = DateTime.now();
    final today = clock.isBefore(r.from)
        ? 0
        : !clock.isBefore(r.to)
        ? n - 1
        : switch (p) {
            MoneyPeriod.week => clock.weekday - 1,
            MoneyPeriod.month => clock.day - 1,
            MoneyPeriod.year => clock.month - 1,
          };
    final labels = switch (p) {
      MoneyPeriod.week => const ['M', 'T', 'W', 'T', 'F', 'S', 'S'],
      MoneyPeriod.month => [for (var d = 1; d <= n; d++) '$d'],
      MoneyPeriod.year => [
        for (var m = 1; m <= 12; m++)
          DateFormat('MMM').format(DateTime(2026, m))[0],
      ],
    };
    final monthly = monthlyBudget == null
        ? null
        : (monthlyBudget * 100).round();
    return MoneyOverview(
      range: r,
      now: now,
      prev: prev,
      bars: bars,
      prevBars: prevBars,
      today: today,
      barLabels: labels,
      current: [
        for (final t in all)
          if (!t.date.isBefore(r.from) && t.date.isBefore(r.to)) t,
      ],
      budgetMinor: monthly == null
          ? null
          : switch (p) {
              MoneyPeriod.month => monthly,
              MoneyPeriod.week => (monthly * 7 / 30).round(),
              MoneyPeriod.year => monthly * 12,
            },
    );
  }
}

/// A payment that repeats: a subscription, rent, a bill.
@immutable
class Recurring {
  const Recurring({
    required this.title,
    required this.amountMinor,
    required this.everyDays,
    required this.last,
    required this.count,
    required this.category,
    required this.latest,
  });
  final String title, category;
  final int amountMinor, everyDays, count;
  final DateTime last;
  final FinanceTransaction latest;

  DateTime get next => last.add(Duration(days: everyDays));
  String get cadence => switch (everyDays) {
    7 => 'Every week',
    365 => 'Every year',
    _ => 'Every month',
  };
  int get monthlyMinor => (amountMinor * 30 / everyDays).round();
}

/// Finds repeating payments: the same payee, a steady gap (a week, a
/// month or a year, give or take) and a steady amount (within 15%), still
/// going. Payments marked as recurring by hand count after one.
List<Recurring> detectRecurring(List<FinanceTransaction> txns, DateTime now) {
  final groups = <String, List<FinanceTransaction>>{};
  for (final t in txns) {
    final kind = FinEngine.lineOf(t).kind;
    if (!kind.isSpending) continue;
    // The payee: the engine's merchant key, else the title as typed (not
    // merchantKey(), which drops digits and would merge "Plan 1" and
    // "Plan 2").
    final key = t.merchantKey ?? t.title.trim().toLowerCase();
    if (key.isEmpty) continue;
    (groups[key] ??= []).add(t);
  }
  final out = <Recurring>[];
  for (final g in groups.values) {
    g.sort((a, b) => a.date.compareTo(b.date));
    final amounts = [
      for (final t in g) t.amountMinor ?? (t.amount * 100).round(),
    ]..sort();
    final median = amounts[amounts.length ~/ 2];
    final steady = amounts.every((a) => (a - median).abs() <= median * .15);
    int? every;
    if (g.length >= 2 && steady) {
      final gaps = [
        for (var i = 1; i < g.length; i++)
          g[i].date.difference(g[i - 1].date).inDays,
      ]..sort();
      final gap = gaps[gaps.length ~/ 2];
      if (gap >= 6 && gap <= 8 && g.length >= 3) every = 7;
      if (gap >= 25 && gap <= 35) every = 30;
      if (gap >= 350 && gap <= 380) every = 365;
    }
    if (every == null && g.last.isRecurring) every = 30;
    if (every == null) continue;
    final last = g.last.date;
    if (now.difference(last).inDays > every * 1.6) continue; // stopped
    out.add(
      Recurring(
        title: g.last.title,
        amountMinor: g.last.amountMinor ?? (g.last.amount * 100).round(),
        everyDays: every,
        last: last,
        count: g.length,
        category: FinCategory.fromLegacy(g.last.category),
        latest: g.last,
      ),
    );
  }
  out.sort((a, b) => a.next.compareTo(b.next));
  return out;
}

/// Running totals of [bars]: what had gone out by the end of each bucket.
List<int> runningTotal(List<int> bars) {
  var sum = 0;
  return [for (final b in bars) sum += b];
}

/// Where spending is heading by the end of the period, at the pace so far
/// ([spent] over [done] of [total] buckets). Null too early to say (under a
/// fifth of the period, or nothing spent).
int? projectedSpend(int spent, int done, int total) {
  if (spent <= 0 || total <= 0 || done * 5 < total) return null;
  return (spent * total / done).round();
}
