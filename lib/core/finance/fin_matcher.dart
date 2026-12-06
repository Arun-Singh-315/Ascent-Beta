import 'package:flutter/foundation.dart';

import 'fin_types.dart';

/// One piece of evidence the matcher compares: a parsed message, and the
/// transaction it already belongs to (if any).
@immutable
class FinEvidence {
  const FinEvidence({
    required this.id,
    required this.source,
    required this.direction,
    required this.kind,
    required this.amountMinor,
    required this.currency,
    required this.at,
    this.account,
    this.merchantKey,
    this.refId,
    this.transactionId,
  });

  final int id;
  final FinSource source;
  final FinDirection direction;
  final FinKind kind;
  final int amountMinor;
  final String currency;
  final DateTime at;
  final String? account;
  final String? merchantKey;
  final String? refId;
  final int? transactionId;
}

/// What to do with new evidence.
sealed class FinMatch {
  const FinMatch();
}

/// The same payment as an existing transaction.
class FinLink extends FinMatch {
  const FinLink(this.transactionId, this.score, this.how);
  final int transactionId;
  final double score;

  /// 'ref' (same UTR/RRN) or 'fingerprint'.
  final String how;
}

/// A payment not seen before.
class FinNew extends FinMatch {
  const FinNew();
}

/// Possibly the same as [transactionId]; the user decides.
class FinUnsure extends FinMatch {
  const FinUnsure(this.transactionId, this.score, this.reason);
  final int transactionId;
  final double score;
  final String reason;
}

/// Not a transaction at all (a failed payment).
class FinSkip extends FinMatch {
  const FinSkip(this.reason);
  final String reason;
}

/// Decides whether a new piece of evidence is a payment already recorded.
///
/// The rules, strongest first:
/// 1. Failed payments never become transactions.
/// 2. Same reference (UTR/RRN), direction and amount → same payment.
///    Same reference with a different amount → ask.
/// 3. A transaction holds at most one record per source, so two messages
///    from the same source are never merged: two genuine ₹250 coffees
///    stay two coffees. (Re-delivered copies of one message are caught
///    earlier, by the raw event's content hash.)
/// 4. Across sources: same direction, amount and currency within a time
///    window, never with conflicting references or accounts. Account,
///    merchant and closeness in time raise the score; a different
///    merchant lowers it. High scores link, middling ones ask, low ones
///    are new.
class FinMatcher {
  const FinMatcher({this.autoLink = .8, this.askAbove = .55});

  final double autoLink, askAbove;

  /// Whether two merchant keys name the same payee. Sources spell people
  /// and brands differently ("rahuls" from rahul.s@okaxis, "rahulsharma"
  /// from a notification; "amazon" and "amazonpay"), so a shared start of
  /// five letters counts as the same.
  static bool sameMerchant(String a, String b) {
    if (a == b) return true;
    final n = a.length < b.length ? a.length : b.length;
    if (n < 4) return false;
    final p = n < 5 ? n : 5;
    return a.substring(0, p) == b.substring(0, p);
  }

  /// How far apart two records of one payment may arrive.
  static Duration window(FinSource a, FinSource b) {
    // Things typed by hand carry a rough time.
    if (a == FinSource.manual || b == FinSource.manual) {
      return const Duration(hours: 24);
    }
    if (a == FinSource.receipt || b == FinSource.receipt) {
      return const Duration(days: 7);
    }
    if (a == FinSource.email || b == FinSource.email) {
      return const Duration(hours: 72);
    }
    return const Duration(minutes: 30);
  }

  /// [nearby] is the evidence already stored around [e]'s time;
  /// [sourcesOf] gives the sources each existing transaction already has.
  FinMatch decide(
    FinEvidence e,
    List<FinEvidence> nearby,
    Map<int, Set<FinSource>> sourcesOf,
  ) {
    if (e.kind == FinKind.failed) return const FinSkip('failed payment');

    final linked = nearby.where((c) => c.transactionId != null && c.id != e.id);

    // 2. Reference ids.
    if (e.refId != null) {
      for (final c in linked) {
        if (c.refId != e.refId || c.direction != e.direction) continue;
        if (c.amountMinor == e.amountMinor && c.currency == e.currency) {
          return FinLink(c.transactionId!, 1, 'ref');
        }
        return FinUnsure(
          c.transactionId!,
          .6,
          'Same reference, different amount',
        );
      }
    }

    // 3 and 4. Fingerprints across sources.
    final best = <int, double>{};
    for (final c in linked) {
      final txn = c.transactionId!;
      if (c.source == e.source) continue;
      if (sourcesOf[txn]?.contains(e.source) ?? false) continue;
      if (c.direction != e.direction ||
          c.amountMinor != e.amountMinor ||
          c.currency != e.currency) {
        continue;
      }
      final gap = c.at.difference(e.at).abs();
      if (gap > window(c.source, e.source)) continue;
      if (c.refId != null && e.refId != null && c.refId != e.refId) continue;
      if (c.account != null && e.account != null && c.account != e.account) {
        continue;
      }
      var score = .55;
      if (c.account != null && c.account == e.account) score += .2;
      if (c.merchantKey != null && e.merchantKey != null) {
        score += sameMerchant(c.merchantKey!, e.merchantKey!) ? .15 : -.15;
      }
      if (gap <= const Duration(minutes: 10)) score += .1;
      // Something the user typed is never merged without asking.
      if (c.source == FinSource.manual && score > .75) score = .75;
      if (score > (best[txn] ?? 0)) best[txn] = score;
    }
    if (best.isEmpty) return const FinNew();
    final ranked = best.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = ranked.first;
    final clear = ranked.length == 1 || ranked[1].value < top.value - .1;
    if (top.value >= autoLink && clear) {
      return FinLink(top.key, top.value, 'fingerprint');
    }
    if (top.value >= askAbove) {
      return FinUnsure(
        top.key,
        top.value,
        clear
            ? 'Looks like a payment already recorded'
            : 'Matches more than one payment',
      );
    }
    return const FinNew();
  }

  /// The purchase a refund or reversal gives back: the same reference, or
  /// else the latest purchase from the same merchant, of at least this
  /// amount, in the 90 days before. Null when none is clear.
  int? originalFor(FinEvidence refund, List<FinEvidence> earlier) {
    final debits = earlier.where(
      (c) =>
          c.transactionId != null &&
          c.direction == FinDirection.debit &&
          c.kind.isSpending &&
          c.currency == refund.currency &&
          !c.at.isAfter(refund.at),
    );
    if (refund.refId != null) {
      for (final c in debits) {
        if (c.refId == refund.refId) return c.transactionId;
      }
    }
    if (refund.merchantKey == null) return null;
    final from = refund.at.subtract(const Duration(days: 90));
    final same =
        debits
            .where(
              (c) =>
                  c.merchantKey == refund.merchantKey &&
                  c.amountMinor >= refund.amountMinor &&
                  c.at.isAfter(from),
            )
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    return same.isEmpty ? null : same.first.transactionId;
  }

  /// The other half of a move between the user's own accounts: opposite
  /// direction, same amount and currency, a different known account, and
  /// within 15 minutes. Null when there is none (or more than one).
  FinEvidence? transferPair(FinEvidence e, List<FinEvidence> nearby) {
    if (e.account == null) return null;
    final pairs = nearby
        .where(
          (c) =>
              c.id != e.id &&
              c.transactionId != null &&
              c.direction != e.direction &&
              c.amountMinor == e.amountMinor &&
              c.currency == e.currency &&
              c.account != null &&
              c.account != e.account &&
              (c.kind == FinKind.purchase ||
                  c.kind == FinKind.income ||
                  c.kind == FinKind.transfer) &&
              c.at.difference(e.at).abs() <= const Duration(minutes: 15),
        )
        .toList();
    return pairs.length == 1 ? pairs.single : null;
  }
}
