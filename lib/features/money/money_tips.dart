import 'package:flutter/foundation.dart';

import '../../core/database/app_database.dart';
import '../../core/finance/fin_engine.dart';
import '../../core/finance/fin_merchants.dart';
import '../../core/finance/fin_types.dart';
import 'money_activity.dart' show money;
import 'money_data.dart';

/// Where a tip leads.
enum TipKind { food, subscriptions, category }

/// One way to keep more money, worked out from your own payments.
@immutable
class MoneyTip {
  const MoneyTip(
    this.kind,
    this.title,
    this.detail, {
    this.category,
    this.keepMinor = 0,
  });
  final TipKind kind;
  final String title, detail;

  /// The category it is about, when there is one.
  final String? category;

  /// About how much following it keeps (paise), for ordering.
  final int keepMinor;

  @override
  bool operator ==(Object other) =>
      other is MoneyTip &&
      other.kind == kind &&
      other.title == title &&
      other.detail == detail &&
      other.category == category;

  @override
  int get hashCode => Object.hash(kind, title, detail, category);

  @override
  String toString() => 'MoneyTip($title / $detail)';
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Up to three ways to keep more money, the biggest first:
/// - food out this week, and what cooking two of those at home keeps;
/// - repeating payments a month, and dropping the smallest;
/// - the category that rose most on the same stretch of last period.
List<MoneyTip> moneyTips(
  List<FinanceTransaction> txns,
  DateTime now, {
  MoneyOverview? overview,
}) {
  final lines = [
    for (final t in txns) FinEngine.lineOf(t),
  ].where((l) => l.currency == 'INR' && l.kind.isSpending).toList();
  final tips = <MoneyTip>[];

  // Food out this week (the last 7 days).
  final weekAgo = _day(now).subtract(const Duration(days: 6));
  final food = [
    for (final l in lines)
      if (l.category == FinCategory.food && !l.at.isBefore(weekAgo)) l,
  ];
  if (food.length >= 3) {
    final spent = food.fold<int>(0, (n, l) => n + l.amountMinor);
    final avg = spent ~/ food.length;
    // Cooking at home costs about a third of ordering in.
    final keep = (2 * avg * 2) ~/ 3;
    tips.add(
      MoneyTip(
        TipKind.food,
        'Food out ${money(spent)} this week',
        '${food.length} times. Cook 2 at home, keep about ${money(keep)}',
        category: FinCategory.food,
        keepMinor: keep,
      ),
    );
  }

  // Repeating payments.
  final repeats = detectRecurring(txns, now);
  if (repeats.length >= 2) {
    final monthly = repeats.fold<int>(0, (n, r) => n + r.monthlyMinor);
    final smallest = repeats.reduce(
      (a, b) => a.monthlyMinor <= b.monthlyMinor ? a : b,
    );
    tips.add(
      MoneyTip(
        TipKind.subscriptions,
        'Repeats ${money(monthly)} a month',
        '${repeats.length} payments. Drop one you don’t use, like '
            '${smallest.title}, keep ${money(smallest.monthlyMinor)}',
        keepMinor: smallest.monthlyMinor,
      ),
    );
  }

  // The biggest rise against the same stretch of last period.
  if (overview != null) {
    String? worst;
    var rise = 0;
    for (final e in overview.now.byCategory.entries) {
      if (e.key == FinCategory.food && food.length >= 3) continue;
      final before = overview.prev.byCategory[e.key] ?? 0;
      final up = e.value - before;
      if (before > 0 && up >= 50000 && up * 4 >= before && up > rise) {
        worst = e.key;
        rise = up;
      }
    }
    if (worst != null) {
      tips.add(
        MoneyTip(
          TipKind.category,
          '$worst up ${money(rise)}',
          'On the same days last time. Ease off to stay level',
          category: worst,
          keepMinor: rise,
        ),
      );
    }
  }

  tips.sort((a, b) => b.keepMinor.compareTo(a.keepMinor));
  return tips.take(3).toList();
}
