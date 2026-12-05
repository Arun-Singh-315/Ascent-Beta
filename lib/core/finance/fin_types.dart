import 'package:flutter/foundation.dart';

/// Where a piece of financial evidence came from.
enum FinSource { sms, notification, email, receipt, manual }

/// Money leaving (debit) or arriving (credit) at one of the user's accounts.
enum FinDirection { debit, credit }

/// What a transaction is, which decides how it counts.
///
/// Only [purchase] and [cashWithdrawal] are spending; [refund] and
/// [reversal] reduce it; [income] is income. [transfer] (between the
/// user's own accounts), [cardBillPayment] (paying a card whose purchases
/// were already counted) and [investment] are kept but never counted as
/// spending. [failed] payments never become transactions.
enum FinKind {
  purchase,
  cashWithdrawal,
  refund,
  reversal,
  income,
  transfer,
  cardBillPayment,
  investment,
  failed,
}

extension FinKindX on FinKind {
  bool get isSpending =>
      this == FinKind.purchase || this == FinKind.cashWithdrawal;
  bool get reducesSpending =>
      this == FinKind.refund || this == FinKind.reversal;

  /// The legacy `type` column that older readers (Home, Riya) still use.
  String get legacyType => switch (this) {
    FinKind.purchase || FinKind.cashWithdrawal => 'expense',
    FinKind.income => 'income',
    FinKind.refund || FinKind.reversal => 'refund',
    _ => 'transfer',
  };
}

/// Kind of account a message names.
enum FinAccountType { bank, card, wallet }

/// What the parser read from one message. Amounts are in minor units
/// (paise for INR) so sums never drift.
@immutable
class FinParsed {
  const FinParsed({
    required this.amountMinor,
    required this.currency,
    required this.direction,
    required this.kind,
    required this.occurredAt,
    required this.confidence,
    this.merchantRaw,
    this.accountLast4,
    this.accountType,
    this.bank,
    this.refId,
    this.balanceMinor,
  });

  final int amountMinor;
  final String currency;
  final FinDirection direction;
  final FinKind kind;
  final DateTime occurredAt;

  /// 0–1: how sure the parser is that it read the message right.
  final double confidence;
  final String? merchantRaw;
  final String? accountLast4;
  final FinAccountType? accountType;
  final String? bank;

  /// UTR / RRN / UPI reference: the strongest identity a payment has.
  final String? refId;
  final int? balanceMinor;

  FinParsed copyWith({FinKind? kind}) => FinParsed(
    amountMinor: amountMinor,
    currency: currency,
    direction: direction,
    kind: kind ?? this.kind,
    occurredAt: occurredAt,
    confidence: confidence,
    merchantRaw: merchantRaw,
    accountLast4: accountLast4,
    accountType: accountType,
    bank: bank,
    refId: refId,
    balanceMinor: balanceMinor,
  );

  @override
  String toString() =>
      'FinParsed(${direction.name} ${kind.name} $amountMinor $currency '
      'merchant=$merchantRaw acct=$accountLast4 bank=$bank ref=$refId '
      'at=$occurredAt conf=${confidence.toStringAsFixed(2)})';
}

/// One incoming message, before parsing.
@immutable
class FinRawInput {
  const FinRawInput({
    required this.source,
    required this.sourceRecordId,
    required this.body,
    required this.receivedAt,
    this.sender = '',
  });

  final FinSource source;

  /// The source's own id (SMS row id, Gmail message id, notification key).
  final String sourceRecordId;
  final String sender;
  final String body;
  final DateTime receivedAt;
}
