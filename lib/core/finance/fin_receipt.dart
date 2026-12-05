import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'fin_parser.dart';
import 'fin_types.dart';

/// Reads the text in a photo, on the phone.
abstract class ReceiptReader {
  Future<String> read(String imagePath);

  /// Frees the model after a batch.
  Future<void> close() async {}
}

/// Google ML Kit text recognition (Latin script), fully on device. The
/// model loads only when the user picks photos, once per batch, runs on
/// ML Kit's own threads (never the screen's), and is freed right after.
class MlKitReceiptReader implements ReceiptReader {
  TextRecognizer? _r;

  @override
  Future<String> read(String imagePath) async {
    final r = _r ??= TextRecognizer(script: TextRecognitionScript.latin);
    return (await r.processImage(InputImage.fromFilePath(imagePath))).text;
  }

  @override
  Future<void> close() async {
    await _r?.close();
    _r = null;
  }
}

/// Turns the text of a receipt, bill or payment screenshot (Google Pay,
/// PhonePe, Paytm, a shop bill) into a payment. Photos are read less
/// reliably than bank messages, so what this finds always waits for the
/// user to check before it counts.
class FinReceiptParser {
  const FinReceiptParser();

  static final _money = RegExp(
    r'(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );
  static final _number = RegExp(r'([0-9][0-9,]*\.[0-9]{2}|[0-9][0-9,]{0,9})');
  static final _total = RegExp(
    r'\b(grand total|total amount|amount paid|net amount|total payable|amount payable|net payable|bill amount|total)\b',
    caseSensitive: false,
  );
  static final _generic = RegExp(
    r'^(tax invoice|invoice|receipt|bill|cash memo|gst|gstin|date|time|order|payment|transaction|upi|completed|successful|paid|thank you|welcome|details|summary|banking name)\b',
    caseSensitive: false,
  );

  FinParsed? parse({
    required String body,
    required DateTime receivedAt,
    String sender = '',
  }) {
    final lines = [
      for (final l in body.split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ];
    if (lines.isEmpty) return null;
    final text = lines.join('\n');
    final lower = text.toLowerCase();

    // The amount: a "Total" line wins; else the largest amount with a
    // currency sign (a payment screenshot has one; a bill's total is its
    // largest).
    int? amount;
    for (final l in lines.reversed) {
      if (!_total.hasMatch(l) ||
          RegExp(r'sub ?total', caseSensitive: false).hasMatch(l)) {
        continue;
      }
      final m = _money.firstMatch(l) ?? _number.allMatches(l).lastOrNull;
      final v = m == null ? null : FinParser.toMinor(m.group(1)!);
      if (v != null && v > 0) {
        amount = v;
        break;
      }
    }
    if (amount == null) {
      for (final m in _money.allMatches(text)) {
        final v = FinParser.toMinor(m.group(1)!);
        if (v != null && (amount == null || v > amount)) amount = v;
      }
    }
    if (amount == null || amount == 0) return null;

    final credit = RegExp(
      r'received from|credited|money received|you received',
    ).hasMatch(lower);
    final failed = RegExp(
      r'\b(failed|declined|unsuccessful)\b',
    ).hasMatch(lower);

    // The payee: after "Paid to" / "To" / "Received from", else the
    // shop's name at the top of a bill.
    String? merchant;
    for (var i = 0; i < lines.length && merchant == null; i++) {
      final m = RegExp(
        r'^(?:paid (?:successfully )?to|to|sent to|received from|from)\b\s*:?\s*(.*)$',
        caseSensitive: false,
      ).firstMatch(lines[i]);
      if (m == null) continue;
      final rest = m.group(1)!.trim();
      merchant = rest.isNotEmpty
          ? rest
          : (i + 1 < lines.length ? lines[i + 1] : null);
    }
    merchant ??= lines.firstWhere(
      (l) =>
          RegExp(r'[A-Za-z]{3}').hasMatch(l) &&
          !_generic.hasMatch(l) &&
          !_money.hasMatch(l) &&
          !RegExp(r'\d{5,}').hasMatch(l),
      orElse: () => '',
    );
    if (merchant.isEmpty || merchant.length > 50) merchant = null;
    if (merchant != null) {
      merchant = merchant
          .replaceAll(RegExp(r'[^A-Za-z0-9@&.\x27 \-]'), '')
          .trim();
      if (merchant.isEmpty) merchant = null;
    }

    // A UTR is 12 digits; it matches the bank's SMS for the same payment.
    final utr = RegExp(
      r'(?:utr|upi (?:transaction )?(?:id|ref)|upi ref(?:erence)?|ref(?:erence)? no)\.?\s*:?\s*([0-9]{12})',
      caseSensitive: false,
    ).firstMatch(text);
    final anyId = RegExp(
      r'(?:transaction id|txn id|order id)\s*:?\s*([A-Z0-9]{8,})',
      caseSensitive: false,
    ).firstMatch(text);
    final ref =
        utr?.group(1) ??
        RegExp(r'\b([0-9]{12})\b').firstMatch(text)?.group(1) ??
        anyId?.group(1);

    final when = FinParser.dateIn(text, receivedAt);
    final ok = RegExp(
      r'successful|completed|paid|thank you|total',
    ).hasMatch(lower);
    var confidence = .4;
    if (ok) confidence += .15;
    if (merchant != null) confidence += .1;
    if (utr != null) confidence += .15;
    if (when != receivedAt) confidence += .1;

    final direction = credit ? FinDirection.credit : FinDirection.debit;
    return FinParsed(
      amountMinor: amount,
      currency: 'INR',
      direction: direction,
      kind: failed
          ? FinKind.failed
          : (credit ? FinKind.income : FinKind.purchase),
      occurredAt: when,
      confidence: confidence.clamp(0, 1).toDouble(),
      merchantRaw: merchant,
      refId: ref,
    );
  }
}
