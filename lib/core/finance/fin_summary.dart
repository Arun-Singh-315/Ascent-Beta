import 'package:flutter/foundation.dart';

import 'fin_merchants.dart';
import 'fin_types.dart';

/// The fields a summary needs from a transaction.
@immutable
class FinLine {
  const FinLine({
    required this.amountMinor,
    required this.kind,
    required this.at,
    this.currency = 'INR',
    this.category = FinCategory.other,
  });
  final int amountMinor;
  final FinKind kind;
  final DateTime at;
  final String currency;
  final String category;
}

/// Totals for a period, in minor units of one currency. Calculated here,
/// never by an AI.
@immutable
class FinSummary {
  const FinSummary({
    required this.spentMinor,
    required this.refundedMinor,
    required this.incomeMinor,
    required this.investedMinor,
    required this.movedMinor,
    required this.byCategory,
    required this.count,
  });

  /// Purchases and cash, less refunds and reversals (never below zero).
  final int spentMinor;
  final int refundedMinor;
  final int incomeMinor;
  final int investedMinor;

  /// Own-account transfers and card bill payments: shown, never spent.
  final int movedMinor;

  /// Net spending per category, largest first.
  final Map<String, int> byCategory;
  final int count;

  int get netMinor => incomeMinor - spentMinor;

  /// Totals for [currency] between [from] (inclusive) and [to] (exclusive).
  static FinSummary of(
    Iterable<FinLine> lines, {
    required DateTime from,
    required DateTime to,
    String currency = 'INR',
  }) {
    var spent = 0, refunded = 0, income = 0, invested = 0, moved = 0, n = 0;
    final cats = <String, int>{};
    for (final l in lines) {
      if (l.currency != currency || l.at.isBefore(from) || !l.at.isBefore(to)) {
        continue;
      }
      n++;
      switch (l.kind) {
        case FinKind.purchase || FinKind.cashWithdrawal:
          spent += l.amountMinor;
          cats[l.category] = (cats[l.category] ?? 0) + l.amountMinor;
        case FinKind.refund || FinKind.reversal:
          refunded += l.amountMinor;
          cats[l.category] = (cats[l.category] ?? 0) - l.amountMinor;
        case FinKind.income:
          income += l.amountMinor;
        case FinKind.investment:
          invested += l.amountMinor;
        case FinKind.transfer || FinKind.cardBillPayment:
          moved += l.amountMinor;
        case FinKind.failed:
          n--;
      }
    }
    final net = spent - refunded;
    final sorted = cats.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return FinSummary(
      spentMinor: net < 0 ? 0 : net,
      refundedMinor: refunded,
      incomeMinor: income,
      investedMinor: invested,
      movedMinor: moved,
      byCategory: {for (final e in sorted) e.key: e.value},
      count: n,
    );
  }
}
