import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/uuid.dart';
import 'fin_cipher.dart';
import 'fin_matcher.dart';
import 'fin_merchants.dart';
import 'fin_parser.dart';
import '../radar/radar_parser.dart';
import 'fin_receipt.dart';
import 'fin_summary.dart';
import 'fin_types.dart';

/// What happened to one incoming message.
enum FinOutcome {
  /// Seen before (same source and id): nothing changed.
  alreadySeen,

  /// A re-delivered copy of a message already processed.
  duplicateMessage,

  /// Not a completed transaction (OTP, offer, request, failed payment...).
  ignored,

  /// A new transaction was recorded.
  created,

  /// Joined an existing transaction (the same payment from another source).
  linked,

  /// Waiting in the review inbox.
  review,

  /// Could not be processed; kept and retried later.
  failed,
}

class FinIngestResult {
  const FinIngestResult(this.outcome, {this.transactionId, this.rawEventId});
  final FinOutcome outcome;
  final int? transactionId;
  final int? rawEventId;

  @override
  String toString() => 'FinIngestResult(${outcome.name}, txn=$transactionId)';
}

/// The money engine: takes messages from any source and turns them into
/// transactions, exactly once each.
///
/// Every step is inside a database transaction, and the same message can
/// be fed any number of times (history import, then live sync, then a
/// retry) without creating anything twice.
class FinEngine {
  FinEngine(
    this.db, {
    this.parser = const FinParser(),
    this.cipher = const PlainFinCipher(),
    this.receiptParser = const FinReceiptParser(),
    this.matcher = const FinMatcher(),
    this.onRadar,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Life Radar: a message that is not money moved, but something coming
  /// up (a mandate, a bill, a renewal, a failed payment), goes here.
  final Future<void> Function(RadarSignal signal, DateTime receivedAt)? onRadar;

  final AppDatabase db;
  final FinParser parser;

  /// Seals message text at rest (AES-GCM on the phone).
  final FinCipher cipher;

  /// Reads text taken from photos (receipts, payment screenshots).
  final FinReceiptParser receiptParser;
  final FinMatcher matcher;
  final DateTime Function() _clock;

  /// Messages below this confidence wait for review instead of counting.
  static const minConfidence = .6;

  /// Tries before a failed message is set aside for good.
  static const maxAttempts = 5;

  // ── Ingest ───────────────────────────────────────────────────────────────

  static String contentHash(FinRawInput input) {
    final norm = input.body
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    final sender = input.sender.toLowerCase().replaceAll(
      RegExp(r'^[a-z]{2}-'),
      '',
    );
    return sha256
        .convert(utf8.encode('${input.source.name}|$sender|$norm'))
        .toString();
  }

  /// Takes one message. Safe to call again with the same message.
  Future<FinIngestResult> ingest(FinRawInput input) async {
    final stored = await _store(input);
    if (stored.$2 != null) {
      return FinIngestResult(stored.$2!, rawEventId: stored.$1);
    }
    return _processSafely(stored.$1);
  }

  /// Takes many messages in order (a history import).
  Future<List<FinIngestResult>> ingestAll(Iterable<FinRawInput> inputs) async {
    final out = <FinIngestResult>[];
    final sorted = inputs.toList()
      ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    for (final i in sorted) {
      out.add(await ingest(i));
    }
    return out;
  }

  /// Runs failed messages again (after a parser fix or a crash).
  Future<int> retryFailed() async {
    final failed =
        await (db.select(db.finRawEventTable)..where(
              (r) =>
                  r.status.equals('failed') &
                  r.attempts.isSmallerThanValue(maxAttempts),
            ))
            .get();
    var fixed = 0;
    for (final r in failed) {
      final res = await _processSafely(r.id);
      if (res.outcome != FinOutcome.failed) fixed++;
    }
    return fixed;
  }

  /// Saves the raw message once. Returns its id, and an outcome when there
  /// is nothing more to do.
  Future<(int, FinOutcome?)> _store(FinRawInput input) =>
      db.transaction(() async {
        final raw = db.finRawEventTable;
        final seen =
            await (db.select(raw)..where(
                  (r) =>
                      r.source.equals(input.source.name) &
                      r.sourceRecordId.equals(input.sourceRecordId),
                ))
                .getSingleOrNull();
        if (seen != null) return (seen.id, FinOutcome.alreadySeen);

        final hash = contentHash(input);
        final copies =
            await (db.select(raw)..where(
                  (r) =>
                      r.contentHash.equals(hash) &
                      r.status.isNotIn(['duplicate']),
                ))
                .get();
        final isCopy = copies.any(
          (c) =>
              c.receivedAt.difference(input.receivedAt).abs() <=
              const Duration(hours: 1),
        );
        final now = _clock();
        final id = await db
            .into(raw)
            .insert(
              FinRawEventTableCompanion.insert(
                uuid: newUuid(),
                source: input.source.name,
                sourceRecordId: input.sourceRecordId,
                sender: Value(input.sender),
                body: cipher.seal(input.body),
                contentHash: hash,
                receivedAt: input.receivedAt,
                status: Value(isCopy ? 'duplicate' : 'pending'),
                createdAt: now,
                updatedAt: now,
              ),
            );
        return (id, isCopy ? FinOutcome.duplicateMessage : null);
      });

  Future<FinIngestResult> _processSafely(int rawId) async {
    try {
      return await db.transaction(() => _process(rawId));
    } catch (e) {
      await db.customStatement(
        "UPDATE fin_raw_events SET status = 'failed', attempts = attempts + 1, "
        'last_error = ?, updated_at = ? WHERE id = ?',
        ['$e', _clock().millisecondsSinceEpoch ~/ 1000, rawId],
      );
      return FinIngestResult(FinOutcome.failed, rawEventId: rawId);
    }
  }

  Future<void> _setRaw(int id, String status) =>
      (db.update(db.finRawEventTable)..where((r) => r.id.equals(id))).write(
        FinRawEventTableCompanion(
          status: Value(status),
          parserVersion: const Value(FinParser.version),
          attempts: const Value.absent(),
          lastError: const Value(null),
          updatedAt: Value(_clock()),
        ),
      );

  Future<FinIngestResult> _process(int rawId) async {
    final raw = await (db.select(
      db.finRawEventTable,
    )..where((r) => r.id.equals(rawId))).getSingle();
    final already = await (db.select(
      db.finExtractionTable,
    )..where((x) => x.rawEventId.equals(rawId))).getSingleOrNull();
    if (already != null) {
      await _setRaw(rawId, 'parsed');
      return FinIngestResult(
        already.transactionId != null ? FinOutcome.linked : FinOutcome.review,
        transactionId: already.transactionId,
        rawEventId: rawId,
      );
    }
    if (raw.body.isEmpty) {
      // The text was cleared (older than the keep period): nothing to read.
      await _setRaw(rawId, 'ignored');
      return FinIngestResult(FinOutcome.ignored, rawEventId: rawId);
    }
    final fromPhoto = raw.source == FinSource.receipt.name;
    final parsed = (fromPhoto ? receiptParser.parse : parser.parse)(
      body: cipher.open(raw.body),
      sender: raw.sender,
      receivedAt: raw.receivedAt,
    );
    if (parsed == null) {
      await _setRaw(rawId, 'ignored');
      if (onRadar != null && !fromPhoto) {
        try {
          final signal = parseRadar(
            body: cipher.open(raw.body),
            sender: raw.sender,
            receivedAt: raw.receivedAt,
          );
          if (signal != null) await onRadar!(signal, raw.receivedAt);
        } catch (_) {
          // Radar is extra: a problem here never blocks the money engine.
        }
      }
      return FinIngestResult(FinOutcome.ignored, rawEventId: rawId);
    }
    final source = FinSource.values.byName(raw.source);
    final key = parsed.merchantRaw == null
        ? null
        : merchantKey(parsed.merchantRaw!);
    final now = _clock();
    final extId = await db
        .into(db.finExtractionTable)
        .insert(
          FinExtractionTableCompanion.insert(
            uuid: newUuid(),
            rawEventId: rawId,
            source: source.name,
            amountMinor: parsed.amountMinor,
            currency: parsed.currency,
            direction: parsed.direction.name,
            kind: parsed.kind.name,
            merchantRaw: Value(parsed.merchantRaw),
            merchantKey: Value(key),
            accountLast4: Value(parsed.accountLast4),
            bank: Value(parsed.bank),
            refId: Value(parsed.refId),
            occurredAt: parsed.occurredAt,
            balanceMinor: Value(parsed.balanceMinor),
            confidence: parsed.confidence,
            createdAt: now,
            updatedAt: now,
          ),
        );
    if (parsed.accountLast4 != null) await _rememberAccount(parsed);
    await _setRaw(rawId, 'parsed');

    final e = FinEvidence(
      id: -extId,
      source: source,
      direction: parsed.direction,
      kind: parsed.kind,
      amountMinor: parsed.amountMinor,
      currency: parsed.currency,
      at: parsed.occurredAt,
      account: parsed.accountLast4,
      merchantKey: key,
      refId: parsed.refId,
    );
    final nearby = await _evidenceAround(parsed.occurredAt, parsed.refId);
    final sources = await _sourcesOf(nearby);
    final decision = matcher.decide(e, nearby, sources);

    switch (decision) {
      case FinSkip(:final reason):
        await _linkExtraction(extId, null, 'skipped', null);
        await _audit('extraction', extId, 'skipped', reason);
        return FinIngestResult(FinOutcome.ignored, rawEventId: rawId);
      case FinLink(:final transactionId, :final score, :final how):
        await _linkExtraction(extId, transactionId, how, score);
        await _fillGaps(transactionId, parsed, key);
        await _audit(
          'transaction',
          transactionId,
          'linked',
          '$how ${score.toStringAsFixed(2)} from ${source.name}',
        );
        return FinIngestResult(
          FinOutcome.linked,
          transactionId: transactionId,
          rawEventId: rawId,
        );
      case FinUnsure(:final transactionId, :final score, :final reason):
        await _openReview(
          extId,
          'possibleDuplicate',
          reason,
          candidate: transactionId,
        );
        await _audit(
          'extraction',
          extId,
          'review',
          '$reason ${score.toStringAsFixed(2)}',
        );
        return FinIngestResult(FinOutcome.review, rawEventId: rawId);
      case FinNew():
        // A photo is read less surely than a bank message: what it finds
        // waits for the user, every time.
        if (source == FinSource.receipt) {
          await _openReview(
            extId,
            'fromPhoto',
            'Read from a photo. Check the amount before adding it.',
          );
          return FinIngestResult(FinOutcome.review, rawEventId: rawId);
        }
        if (parsed.confidence < minConfidence) {
          await _openReview(
            extId,
            'lowConfidence',
            source == FinSource.notification
                ? 'Seen only in a payment app alert so far'
                : 'Not sure this was read right',
          );
          return FinIngestResult(FinOutcome.review, rawEventId: rawId);
        }
        final txn = await _create(extId, parsed, key, e, nearby);
        return FinIngestResult(
          FinOutcome.created,
          transactionId: txn,
          rawEventId: rawId,
        );
    }
  }

  // ── Evidence ─────────────────────────────────────────────────────────────

  /// Everything within a week of [at] (the widest match window), anything
  /// with the same reference, and hand-typed transactions near [at].
  Future<List<FinEvidence>> _evidenceAround(DateTime at, String? refId) async {
    final x = db.finExtractionTable;
    final from = at.subtract(const Duration(days: 90));
    final to = at.add(const Duration(days: 7));
    final rows =
        await (db.select(x)..where(
              (r) =>
                  r.deletedAt.isNull() &
                  r.transactionId.isNotNull() &
                  ((r.occurredAt.isBiggerOrEqualValue(from) &
                          r.occurredAt.isSmallerOrEqualValue(to)) |
                      (refId == null
                          ? const Constant(false)
                          : r.refId.equals(refId))),
            ))
            .get();
    final t = db.financeTransactionTable;
    final manual =
        await (db.select(t)..where(
              (r) =>
                  r.origin.equals('manual') &
                  r.date.isBiggerOrEqualValue(
                    at.subtract(const Duration(days: 1)),
                  ) &
                  r.date.isSmallerOrEqualValue(at.add(const Duration(days: 1))),
            ))
            .get();
    return [
      for (final r in rows)
        FinEvidence(
          id: -r.id,
          source: FinSource.values.byName(r.source),
          direction: FinDirection.values.byName(r.direction),
          kind: FinKind.values.byName(r.kind),
          amountMinor: r.amountMinor,
          currency: r.currency,
          at: r.occurredAt,
          account: r.accountLast4,
          merchantKey: r.merchantKey,
          refId: r.refId,
          transactionId: r.transactionId,
        ),
      for (final m in manual)
        if (m.kind != 'refund')
          FinEvidence(
            id: m.id,
            source: FinSource.manual,
            direction: m.type == 'income'
                ? FinDirection.credit
                : FinDirection.debit,
            kind: FinKind.values.asNameMap()[m.kind] ?? FinKind.purchase,
            amountMinor: m.amountMinor ?? (m.amount * 100).round(),
            currency: m.currency,
            at: m.date,
            merchantKey: m.merchantKey,
            transactionId: m.id,
          ),
    ];
  }

  Future<Map<int, Set<FinSource>>> _sourcesOf(List<FinEvidence> nearby) async {
    final ids = {for (final e in nearby) ?e.transactionId};
    final out = <int, Set<FinSource>>{
      for (final e in nearby)
        if (e.source == FinSource.manual) e.transactionId!: {FinSource.manual},
    };
    if (ids.isEmpty) return out;
    final rows = await (db.select(
      db.finExtractionTable,
    )..where((r) => r.transactionId.isIn(ids))).get();
    for (final r in rows) {
      (out[r.transactionId!] ??= {}).add(FinSource.values.byName(r.source));
    }
    return out;
  }

  // ── Writing ──────────────────────────────────────────────────────────────

  Future<int> _create(
    int extId,
    FinParsed p,
    String? key,
    FinEvidence e,
    List<FinEvidence> nearby,
  ) async {
    var kind = p.kind;
    int? related;
    // A move between the user's own accounts is not spending or income.
    if (kind == FinKind.purchase || kind == FinKind.income) {
      final pair = matcher.transferPair(e, nearby);
      if (pair != null) {
        kind = FinKind.transfer;
        await _markTransfer(pair.transactionId!);
      }
    }
    if (kind.reducesSpending) related = matcher.originalFor(e, nearby);

    // A refund gives back to the category it came from.
    final rule = await _merchantRule(key);
    final category = related != null
        ? (await (db.select(
                    db.financeTransactionTable,
                  )..where((r) => r.id.equals(related!))).getSingleOrNull())
                  ?.category ??
              FinCategory.refunds
        : await _categoryFor(kind, p.merchantRaw, key, rule: rule);
    final title = (rule != null && rule.userSet && rule.name.trim().isNotEmpty)
        ? rule.name.trim()
        : p.merchantRaw != null
        ? merchantName(p.merchantRaw!)
        : _titleFor(kind, p.bank);
    final now = _clock();
    final id = await db
        .into(db.financeTransactionTable)
        .insert(
          FinanceTransactionTableCompanion.insert(
            title: title,
            amount: p.amountMinor / 100,
            type: Value(kind.legacyType),
            category: Value(category),
            date: p.occurredAt,
            account: Value(switch (p.accountType) {
              FinAccountType.card => 'Credit Card',
              FinAccountType.wallet => 'Wallet',
              _ => 'Bank Account',
            }),
            uuid: Value(newUuid()),
            amountMinor: Value(p.amountMinor),
            currency: Value(p.currency),
            kind: Value(kind.name),
            merchantKey: Value(key),
            accountLast4: Value(p.accountLast4),
            refId: Value(p.refId),
            origin: const Value('auto'),
            relatedTransactionId: Value(related),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await _linkExtraction(extId, id, 'new', 1);
    await _absorbUnsure(id, e);
    await _audit(
      'transaction',
      id,
      'created',
      '${kind.name} ${p.amountMinor} ${p.currency}',
    );
    return id;
  }

  /// Items waiting as "not sure" that are clearly this payment seen by
  /// another source (a bare app alert, then the bank SMS) join it, so the
  /// user is not asked about a payment that is already recorded.
  Future<void> _absorbUnsure(int txnId, FinEvidence e) async {
    final r = db.finReviewTable, x = db.finExtractionTable;
    final rows =
        await (db.select(r).join([innerJoin(x, x.id.equalsExp(r.extractionId))])
              ..where(
                r.state.equals('open') &
                    r.reason.isIn(const ['lowConfidence', 'fromPhoto']),
              ))
            .get();
    for (final row in rows) {
      final f = row.readTable(x);
      if (f.source == e.source.name ||
          f.direction != e.direction.name ||
          f.amountMinor != e.amountMinor ||
          f.currency != e.currency) {
        continue;
      }
      final window = FinMatcher.window(
        FinSource.values.byName(f.source),
        e.source,
      );
      if (f.occurredAt.difference(e.at).abs() > window) continue;
      if (f.refId != null && e.refId != null && f.refId != e.refId) continue;
      if (f.accountLast4 != null &&
          e.account != null &&
          f.accountLast4 != e.account) {
        continue;
      }
      if (f.merchantKey != null &&
          e.merchantKey != null &&
          !FinMatcher.sameMerchant(f.merchantKey!, e.merchantKey!)) {
        continue;
      }
      final review = row.readTable(r);
      await _linkExtraction(f.id, txnId, 'fingerprint', .8);
      await _closeReview(review.id, 'merged');
      await _audit('transaction', txnId, 'absorbed', 'review ${review.id}');
    }
  }

  Future<void> _markTransfer(int txnId) async {
    final t = db.financeTransactionTable;
    await (db.update(
      t,
    )..where((r) => r.id.equals(txnId) & r.userEdited.equals(false))).write(
      FinanceTransactionTableCompanion(
        kind: Value(FinKind.transfer.name),
        type: Value(FinKind.transfer.legacyType),
        category: const Value(FinCategory.transfers),
        updatedAt: Value(_clock()),
      ),
    );
    await _audit('transaction', txnId, 'markedTransfer', 'own accounts');
  }

  /// Fills what the transaction is missing (a reference, account,
  /// merchant) from another source; never touches the user's edits.
  Future<void> _fillGaps(int txnId, FinParsed p, String? key) async {
    final t = db.financeTransactionTable;
    final row = await (db.select(
      t,
    )..where((r) => r.id.equals(txnId))).getSingleOrNull();
    if (row == null || row.userEdited) return;
    await (db.update(t)..where((r) => r.id.equals(txnId))).write(
      FinanceTransactionTableCompanion(
        refId: row.refId == null && p.refId != null
            ? Value(p.refId)
            : const Value.absent(),
        accountLast4: row.accountLast4 == null && p.accountLast4 != null
            ? Value(p.accountLast4)
            : const Value.absent(),
        merchantKey: row.merchantKey == null && key != null
            ? Value(key)
            : const Value.absent(),
      ),
    );
  }

  Future<void> _linkExtraction(
    int extId,
    int? txnId,
    String how,
    double? score,
  ) => (db.update(db.finExtractionTable)..where((x) => x.id.equals(extId)))
      .write(
        FinExtractionTableCompanion(
          transactionId: Value(txnId),
          matchHow: Value(how),
          matchScore: Value(score),
          updatedAt: Value(_clock()),
        ),
      );

  Future<void> _openReview(
    int extId,
    String reason,
    String note, {
    int? candidate,
  }) async {
    final now = _clock();
    await db
        .into(db.finReviewTable)
        .insert(
          FinReviewTableCompanion.insert(
            uuid: newUuid(),
            extractionId: extId,
            candidateTransactionId: Value(candidate),
            reason: reason,
            note: Value(note),
            createdAt: now,
            updatedAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> _rememberAccount(FinParsed p) async {
    final now = _clock();
    await db
        .into(db.finAccountTable)
        .insert(
          FinAccountTableCompanion.insert(
            uuid: newUuid(),
            key: '${p.bank ?? '?'}|${p.accountLast4}',
            bank: Value(p.bank),
            last4: p.accountLast4!,
            type: (p.accountType ?? FinAccountType.bank).name,
            createdAt: now,
            updatedAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> _audit(String entity, int id, String action, String detail) => db
      .into(db.finAuditTable)
      .insert(
        FinAuditTableCompanion.insert(
          at: _clock(),
          entity: entity,
          entityId: '$id',
          action: action,
          detail: Value(detail),
        ),
      );

  Future<FinMerchant?> _merchantRule(String? key) async {
    if (key == null || key.isEmpty) return null;
    return (db.select(
      db.finMerchantTable,
    )..where((m) => m.key.equals(key))).getSingleOrNull();
  }

  Future<String> _categoryFor(
    FinKind kind,
    String? raw,
    String? key, {
    FinMerchant? rule,
  }) async {
    final mine = rule ?? await _merchantRule(key);
    // User-saved rules win even for income (e.g. Salary, Rent, Family).
    if (mine != null && mine.userSet && mine.category.trim().isNotEmpty) {
      if (kind == FinKind.purchase ||
          kind == FinKind.failed ||
          kind == FinKind.income) {
        return mine.category;
      }
    }
    switch (kind) {
      case FinKind.income:
        return FinCategory.income;
      case FinKind.refund || FinKind.reversal:
        return FinCategory.refunds;
      case FinKind.cashWithdrawal:
        return FinCategory.cash;
      case FinKind.investment:
        return FinCategory.investments;
      case FinKind.transfer || FinKind.cardBillPayment:
        return FinCategory.transfers;
      case FinKind.purchase || FinKind.failed:
        break;
    }
    if (mine != null) return mine.category;
    if (raw == null) return FinCategory.other;
    return merchantCategory(raw) ??
        (looksLikePerson(raw) ? FinCategory.people : FinCategory.other);
  }

  static String _titleFor(FinKind kind, String? bank) => switch (kind) {
    FinKind.income => 'Money received',
    FinKind.refund => 'Refund',
    FinKind.reversal => 'Reversal',
    FinKind.cashWithdrawal => 'Cash withdrawal',
    FinKind.cardBillPayment => 'Card bill payment',
    FinKind.investment => 'Investment',
    FinKind.transfer => 'Transfer between your accounts',
    _ => bank == null ? 'Payment' : '$bank payment',
  };

  // ── The user's decisions ─────────────────────────────────────────────────

  Future<FinReview> _review(int reviewId) => (db.select(
    db.finReviewTable,
  )..where((r) => r.id.equals(reviewId))).getSingle();

  Future<void> _closeReview(int reviewId, String resolution) =>
      (db.update(db.finReviewTable)..where((r) => r.id.equals(reviewId))).write(
        FinReviewTableCompanion(
          state: const Value('resolved'),
          resolution: Value(resolution),
          updatedAt: Value(_clock()),
        ),
      );

  Future<FinParsed> _parsedOf(FinExtraction x) async => FinParsed(
    amountMinor: x.amountMinor,
    currency: x.currency,
    direction: FinDirection.values.byName(x.direction),
    kind: FinKind.values.byName(x.kind),
    occurredAt: x.occurredAt,
    confidence: x.confidence,
    merchantRaw: x.merchantRaw,
    accountLast4: x.accountLast4,
    bank: x.bank,
    refId: x.refId,
    balanceMinor: x.balanceMinor,
  );

  /// "It's real, and new": records it as its own transaction.
  Future<int> confirmReview(int reviewId) => db.transaction(() async {
    final r = await _review(reviewId);
    final x = await (db.select(
      db.finExtractionTable,
    )..where((e) => e.id.equals(r.extractionId))).getSingle();
    final p = await _parsedOf(x);
    final e = FinEvidence(
      id: -x.id,
      source: FinSource.values.byName(x.source),
      direction: p.direction,
      kind: p.kind,
      amountMinor: p.amountMinor,
      currency: p.currency,
      at: p.occurredAt,
      account: p.accountLast4,
      merchantKey: x.merchantKey,
      refId: p.refId,
    );
    final id = await _create(
      x.id,
      p,
      x.merchantKey,
      e,
      await _evidenceAround(p.occurredAt, p.refId),
    );
    await _closeReview(reviewId, 'confirmed:$id');
    return id;
  });

  /// "Same as that one": joins the suggested (or chosen) transaction.
  Future<void> mergeReview(int reviewId, {int? intoTransactionId}) =>
      db.transaction(() async {
        final r = await _review(reviewId);
        final target = intoTransactionId ?? r.candidateTransactionId;
        if (target == null) throw StateError('Nothing to merge into');
        await _linkExtraction(r.extractionId, target, 'manual', 1);
        await _closeReview(reviewId, 'merged');
        await _audit('transaction', target, 'merged', 'review $reviewId');
      });

  /// "Not a transaction": nothing is recorded.
  /// Undoes a review decision: removes what "Add" created, unlinks what
  /// "Same payment" joined, and puts the item back in the list.
  Future<void> reopenReview(int reviewId) => db.transaction(() async {
    final r = await _review(reviewId);
    final res = r.resolution ?? '';
    if (res.startsWith('confirmed:')) {
      final id = int.tryParse(res.substring('confirmed:'.length));
      if (id != null) {
        await (db.delete(
          db.financeTransactionTable,
        )..where((t) => t.id.equals(id))).go();
        await (db.update(
          db.finExtractionTable,
        )..where((x) => x.transactionId.equals(id))).write(
          const FinExtractionTableCompanion(
            transactionId: Value(null),
            matchHow: Value(null),
          ),
        );
      }
    } else {
      await _linkExtraction(r.extractionId, null, 'review', null);
    }
    await (db.update(
      db.finReviewTable,
    )..where((x) => x.id.equals(reviewId))).write(
      FinReviewTableCompanion(
        state: const Value('open'),
        resolution: const Value(null),
        updatedAt: Value(_clock()),
      ),
    );
    await _audit('review', reviewId, 'reopened', res);
  });

  Future<void> ignoreReview(int reviewId) => db.transaction(() async {
    final r = await _review(reviewId);
    await _linkExtraction(r.extractionId, null, 'ignored', null);
    await _closeReview(reviewId, 'ignored');
  });

  /// The user moves a transaction to another category; with [remember],
  /// future payments to the same merchant follow.
  Future<void> setCategory(
    int txnId,
    String category, {
    bool remember = true,
  }) => db.transaction(() async {
    final t = db.financeTransactionTable;
    final row = await (db.select(
      t,
    )..where((r) => r.id.equals(txnId))).getSingle();
    await (db.update(t)..where((r) => r.id.equals(txnId))).write(
      FinanceTransactionTableCompanion(
        category: Value(category),
        userEdited: const Value(true),
        updatedAt: Value(_clock()),
      ),
    );
    if (remember && row.merchantKey != null) {
      await db
          .into(db.finMerchantTable)
          .insertOnConflictUpdate(
            FinMerchantTableCompanion.insert(
              key: row.merchantKey!,
              name: row.title,
              category: category,
              userSet: const Value(true),
              updatedAt: _clock(),
            ),
          );
    }
    await _audit('transaction', txnId, 'category', category);
  });

  /// Remembers a custom display **name** and/or **category** for a person or
  /// shop (debits AND credits). When [applyPast] is true, updates all existing
  /// payments sharing the same `merchantKey` immediately.
  Future<void> rememberMerchant(
    int txnId, {
    String? name,
    String? category,
    bool applyPast = true,
  }) => db.transaction(() async {
    final t = db.financeTransactionTable;
    final row = await (db.select(
      t,
    )..where((r) => r.id.equals(txnId))).getSingle();
    final cleanName = (name?.trim().isNotEmpty == true)
        ? name!.trim()
        : row.title;
    final cleanCat = (category?.trim().isNotEmpty == true)
        ? category!.trim()
        : row.category;
    final key = row.merchantKey ?? merchantKey(row.title);
    final now = _clock();

    await (db.update(t)..where((r) => r.id.equals(txnId))).write(
      FinanceTransactionTableCompanion(
        title: Value(cleanName),
        category: Value(cleanCat),
        merchantKey: Value(key),
        userEdited: const Value(true),
        updatedAt: Value(now),
      ),
    );
    if (applyPast && key.isNotEmpty) {
      await (db.update(t)..where((r) => r.merchantKey.equals(key))).write(
        FinanceTransactionTableCompanion(
          title: Value(cleanName),
          category: Value(cleanCat),
          userEdited: const Value(true),
          updatedAt: Value(now),
        ),
      );
    }
    if (key.isNotEmpty) {
      await db
          .into(db.finMerchantTable)
          .insertOnConflictUpdate(
            FinMerchantTableCompanion.insert(
              key: key,
              name: cleanName,
              category: cleanCat,
              userSet: const Value(true),
              updatedAt: now,
            ),
          );
    }
    await _audit('merchant', txnId, 'remember', '$cleanName -> $cleanCat');
  });

  /// Watches all user-saved merchant/person memory rules.
  Stream<List<FinMerchant>> watchUserMerchants() =>
      (db.select(db.finMerchantTable)
            ..where((m) => m.userSet.equals(true))
            ..orderBy([(m) => OrderingTerm.asc(m.name)]))
          .watch();

  /// Updates a saved rule directly (and optionally past matching payments).
  Future<void> saveMerchantRule({
    required String key,
    required String name,
    required String category,
    bool applyPast = true,
  }) => db.transaction(() async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;
    final now = _clock();
    await db
        .into(db.finMerchantTable)
        .insertOnConflictUpdate(
          FinMerchantTableCompanion.insert(
            key: key,
            name: cleanName,
            category: category,
            userSet: const Value(true),
            updatedAt: now,
          ),
        );
    if (applyPast) {
      await (db.update(
        db.financeTransactionTable,
      )..where((r) => r.merchantKey.equals(key))).write(
        FinanceTransactionTableCompanion(
          title: Value(cleanName),
          category: Value(category),
          updatedAt: Value(now),
        ),
      );
    }
  });

  /// Deletes a saved rule (returns an Undo closure restoring it).
  Future<Future<void> Function()> deleteMerchantRuleWithUndo(String key) async {
    final prev = await _merchantRule(key);
    await (db.delete(
      db.finMerchantTable,
    )..where((m) => m.key.equals(key))).go();
    return () async {
      if (prev == null) return;
      await db
          .into(db.finMerchantTable)
          .insertOnConflictUpdate(
            FinMerchantTableCompanion.insert(
              key: prev.key,
              name: prev.name,
              category: prev.category,
              userSet: Value(prev.userSet),
              updatedAt: _clock(),
            ),
          );
    };
  }

  /// Takes a category given by [setCategory] back: these have none again, and
  /// their shop is forgotten.
  Future<void> unsort(List<int> ids) => db.transaction(() async {
    final t = db.financeTransactionTable;
    final rows = await (db.select(t)..where((r) => r.id.isIn(ids))).get();
    await (db.update(t)..where((r) => r.id.isIn(ids))).write(
      FinanceTransactionTableCompanion(
        category: const Value(FinCategory.other),
        userEdited: const Value(false),
        updatedAt: Value(_clock()),
      ),
    );
    await (db.delete(
      db.finMerchantTable,
    )..where((m) => m.key.isIn([for (final r in rows) ?r.merchantKey]))).go();
    for (final id in ids) {
      await _audit('transaction', id, 'category', FinCategory.other);
    }
  });

  // ── Reading ──────────────────────────────────────────────────────────────

  /// Totals for a period, from the canonical transactions only.
  Future<FinSummary> summary({
    required DateTime from,
    required DateTime to,
    String currency = 'INR',
  }) async {
    final t = db.financeTransactionTable;
    final rows =
        await (db.select(t)..where(
              (r) =>
                  r.date.isBiggerOrEqualValue(from) &
                  r.date.isSmallerThanValue(to),
            ))
            .get();
    return FinSummary.of(
      [for (final r in rows) lineOf(r)],
      from: from,
      to: to,
      currency: currency,
    );
  }

  /// A transaction as the summary sees it (older rows fall back to their
  /// legacy fields).
  static FinLine lineOf(FinanceTransaction r) => FinLine(
    amountMinor: r.amountMinor ?? (r.amount * 100).round(),
    kind:
        FinKind.values.asNameMap()[r.kind] ??
        switch (r.type) {
          'income' => FinKind.income,
          'transfer' => FinKind.transfer,
          'refund' => FinKind.refund,
          _ => FinKind.purchase,
        },
    at: r.date,
    currency: r.currency,
    category: FinCategory.fromLegacy(r.category),
  );

  // ── Privacy ──────────────────────────────────────────────────────────────

  /// Clears the stored text of messages received before [before]; what
  /// was read from them (amount, merchant...) and the hash stay, so
  /// nothing is counted twice later.
  Future<int> clearTextBefore(DateTime before) =>
      (db.update(db.finRawEventTable)..where(
            (r) =>
                r.receivedAt.isSmallerThanValue(before) &
                r.body.equals('').not(),
          ))
          .write(const FinRawEventTableCompanion(body: Value('')));

  /// Forgets everything read from [source]: the stored message text, what
  /// was read from unrecorded messages and their open review items. Transactions already
  /// recorded stay (they are the user's money history).
  Future<void> forgetSource(FinSource source) => db.transaction(() async {
    final ext = await (db.select(
      db.finExtractionTable,
    )..where((x) => x.source.equals(source.name))).get();
    final ids = [for (final x in ext) x.id];
    if (ids.isNotEmpty) {
      await (db.delete(
        db.finReviewTable,
      )..where((r) => r.extractionId.isIn(ids))).go();
    }
    await (db.delete(db.finExtractionTable)..where(
          (x) => x.source.equals(source.name) & x.transactionId.isNull(),
        ))
        .go();
    await (db.update(db.finExtractionTable)
          ..where((x) => x.source.equals(source.name)))
        .write(const FinExtractionTableCompanion(merchantRaw: Value(null)));
    // The text goes; each message's id and hash stay, so turning the
    // source on again never imports the same message twice.
    await (db.update(db.finRawEventTable)
          ..where((r) => r.source.equals(source.name)))
        .write(const FinRawEventTableCompanion(body: Value('')));
    await _audit('source', 0, 'forgotten', source.name);
  });

  /// The original message an extraction was read from, opened from its
  /// sealed form; null once its text was cleared (after 90 days, or when
  /// the user deleted what was read).
  Future<String?> originalText(int extractionId) async {
    final x = await (db.select(
      db.finExtractionTable,
    )..where((e) => e.id.equals(extractionId))).getSingleOrNull();
    if (x == null) return null;
    final raw = await (db.select(
      db.finRawEventTable,
    )..where((r) => r.id.equals(x.rawEventId))).getSingleOrNull();
    if (raw == null || raw.body.isEmpty) return null;
    try {
      return cipher.open(raw.body);
    } catch (_) {
      return null;
    }
  }

  /// The original message text for an auto-imported transaction, if still kept.
  Future<String?> originalTextForTransaction(int transactionId) async {
    final ext =
        await (db.select(db.finExtractionTable)
              ..where((e) => e.transactionId.equals(transactionId))
              ..orderBy([(e) => OrderingTerm.desc(e.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    if (ext == null) return null;
    return originalText(ext.id);
  }

  /// Open review items, newest first.
  Future<List<FinReview>> openReviews() =>
      (db.select(db.finReviewTable)
            ..where((r) => r.state.equals('open'))
            ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
          .get();
}
