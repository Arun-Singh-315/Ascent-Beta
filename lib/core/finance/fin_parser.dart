import 'fin_types.dart';

/// Reads bank, card, UPI and wallet messages into [FinParsed], on the
/// device, with fixed rules. Returns null for anything that is not a
/// completed money movement: OTPs, offers, payment requests, bill and
/// mandate reminders, balance-only alerts and messages from phone numbers.
///
/// Bump [version] whenever a rule changes so stored events can be
/// re-parsed.
class FinParser {
  const FinParser();

  static const version = 2;

  FinParsed? parse({
    required String body,
    required DateTime receivedAt,
    String sender = '',
  }) {
    final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = text.toLowerCase();
    if (text.isEmpty || _fromPerson(sender) || _notATransaction(lower)) {
      return null;
    }

    final amount = _amount(text);
    if (amount == null) return null;
    final direction = _direction(lower);
    if (direction == null) return null;

    final account = _account(text);
    final ref = _ref(text);
    final merchant = _merchant(text, direction);
    final bank = _bank(sender, lower);
    final kind = _kind(lower, direction, merchant);
    final when = dateIn(text, receivedAt);

    var confidence = .45; // amount and direction
    if (account != null) confidence += .2;
    if (ref != null) confidence += .15;
    if (merchant != null) confidence += .1;
    if (bank != null) confidence += .1;

    return FinParsed(
      amountMinor: amount.$1,
      currency: amount.$2,
      direction: direction,
      kind: kind,
      occurredAt: when,
      confidence: confidence.clamp(0, 1).toDouble(),
      merchantRaw: merchant,
      accountLast4: account?.$1,
      accountType: account?.$2,
      bank: bank,
      refId: ref,
      balanceMinor: _balance(text),
    );
  }

  // ── Filters ──────────────────────────────────────────────────────────────

  /// Banks send from short alphanumeric headers ("VM-HDFCBK"); a phone
  /// number is a person, and possibly a spoof.
  static bool _fromPerson(String sender) {
    final digits = sender.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length >= 10 && !RegExp(r'[A-Za-z]').hasMatch(sender);
  }

  static final _noise = RegExp(
    r'\botp\b|one[- ]time password|verification code|do not share'
    r'|\bhas requested\b|\brequested (?:rs|inr|₹)|collect request|approve the request'
    r'|\bis due\b|\bdue (?:on|by|date)\b|minimum amount due|\btotal amount due'
    r'|\bpending\b|\bprocessing\b|\breminder\b|\bget (?:₹|rs|inr)|\bexpires?\b'
    r'|will be debited|will be deducted|to be debited|mandate|autopay (?:set|registered|request)|e-?mandate'
    r'|pre-?approved|\boffer\b|\bloan of up to\b|\bcashback of up to\b|\bwin\b|\bapply now\b|\bkyc\b'
    r'|discount of|voucher|coupon|reward points?|\bearn (?:₹|rs|inr)|\bsave (?:₹|rs|inr)'
    r'|bill generated|statement generated|e-?statement|referral|bonus points?'
    r'|cyber ?fraud|report cyber|cyber ?crime|helpline 1930|scam alert|fraud awareness|beware of|phishing'
    r'|available balance is|avl bal(?:ance)? (?:in|for|of) (?:your )?a/?c',
  );

  static bool _notATransaction(String lower) {
    if (!_noise.hasMatch(lower)) return false;
    // A real debit/credit that merely mentions "Avl bal" still counts.
    final moved = RegExp(
      r'\b(debited|credited|spent|sent|paid|withdrawn|refunded|reversed|received)\b',
    ).hasMatch(lower);
    final hardNoise = RegExp(
      r'\botp\b|one[- ]time password|verification code|has requested|requested (?:rs|inr|₹)'
      r'|collect request|approve the request|will be debited|will be deducted|to be debited'
      r'|is due\b|due (?:on|by|date)|minimum amount due|total amount due|mandate|pre-?approved'
      r'|\boffer\b|apply now|\bwin\b|\bpending\b|\bprocessing\b|\breminder\b|\bget (?:₹|rs|inr)'
      r'|voucher|coupon|reward points?|bill generated|statement generated|e-?statement'
      r'|\bsave (?:₹|rs|inr)|\bearn (?:₹|rs|inr)|cashback of up to|discount of',
    ).hasMatch(lower);
    return hardNoise || !moved;
  }

  // ── Amounts ──────────────────────────────────────────────────────────────

  static const _currencies = {
    'rs': 'INR',
    'rs.': 'INR',
    'inr': 'INR',
    '₹': 'INR',
    'usd': 'USD',
    r'$': 'USD',
    'eur': 'EUR',
    '€': 'EUR',
    'gbp': 'GBP',
    '£': 'GBP',
    'aed': 'AED',
    'sgd': 'SGD',
  };

  static final _money = RegExp(
    r'(rs\.?|inr|₹|usd|\$|eur|€|gbp|£|aed|sgd)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  /// Parses "1,47,550.5" into minor units.
  static int? toMinor(String number) {
    final clean = number.replaceAll(',', '');
    final parts = clean.split('.');
    final whole = int.tryParse(parts[0]);
    if (whole == null) return null;
    var cents = 0;
    if (parts.length > 1 && parts[1].isNotEmpty) {
      cents = int.parse(parts[1].padRight(2, '0').substring(0, 2));
    }
    return whole * 100 + cents;
  }

  /// The moved amount: the first currency amount that is not a balance or
  /// limit; else a bare number right after "debited by" (SBI style).
  static (int, String)? _amount(String text) {
    for (final m in _money.allMatches(text)) {
      final before = text
          .substring((m.start - 22).clamp(0, m.start), m.start)
          .toLowerCase();
      if (RegExp(
        r'bal|limit|balance|avl|available|cashback|discount|saving|\bsave\b|reward|bonus|upto|up to|worth|flat|\boff\b|\bwin\b|\bget\b|min\.?\s*(?:txn|spend|order)',
      ).hasMatch(before)) {
        continue;
      }
      final minor = toMinor(m.group(2)!);
      if (minor == null || minor == 0) continue;
      final cur = _currencies[m.group(1)!.toLowerCase()] ?? 'INR';
      return (minor, cur);
    }
    final bare = RegExp(
      r'(?:debited|credited|withdrawn|spent|paid)\s+(?:by|for|with|of)\s+([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (bare != null) {
      final minor = toMinor(bare.group(1)!);
      if (minor != null && minor > 0) return (minor, 'INR');
    }
    return null;
  }

  static int? _balance(String text) {
    final m = RegExp(
      r'(?:avl\.? ?bal(?:ance)?|available balance|bal(?:ance)?|updated balance)[^0-9₹]{0,25}(?:rs\.?|inr|₹)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    return m == null ? null : toMinor(m.group(1)!);
  }

  // ── Direction and kind ───────────────────────────────────────────────────

  static final _debitWords = RegExp(
    r'\b(debited|debit|spent|sent|paid|withdrawn|purchase|txn of|transaction of|payment of|charged)\b',
  );
  static final _creditWords = RegExp(
    r'\b(credited|credit alert|received|refunded|refund|reversed|reversal|deposited)\b',
  );

  /// The earliest money verb decides ("A/c debited ...; ZOMATO credited"
  /// is a debit).
  static FinDirection? _direction(String lower) {
    // A failed payment was an attempt to pay out, whatever it promises
    // ("if debited, will be refunded").
    if (_failed.hasMatch(lower)) return FinDirection.debit;
    if (RegExp(
      r'\b(refunded|reversed|refund of|reversal of)\b',
    ).hasMatch(lower)) {
      return FinDirection.credit;
    }
    if (RegExp(
      r'payment (?:of .{0,30})?received (?:towards|on|for) your (?:\w+ )*credit card',
    ).hasMatch(lower)) {
      return FinDirection.credit;
    }
    // Payment apps: "Rahul paid you ₹500", "You received ₹500".
    if (RegExp(
      r"\b(paid you|sent you|you received|you've received|you have received)\b",
    ).hasMatch(lower)) {
      return FinDirection.credit;
    }
    final d = _debitWords.firstMatch(lower);
    final c = _creditWords.firstMatch(lower);
    if (d == null && c == null) return null;
    if (d == null) return FinDirection.credit;
    if (c == null) return FinDirection.debit;
    return d.start <= c.start ? FinDirection.debit : FinDirection.credit;
  }

  static final _failed = RegExp(
    r'\b(failed|declined|unsuccessful|could not be processed)\b',
  );

  static FinKind _kind(String lower, FinDirection dir, String? merchant) {
    final m = (merchant ?? '').toLowerCase();
    if (_failed.hasMatch(lower)) return FinKind.failed;
    if (RegExp(r'\b(reversed|reversal)\b').hasMatch(lower)) {
      return FinKind.reversal;
    }
    if (RegExp(r'\b(refunded|refund)\b').hasMatch(lower)) return FinKind.refund;
    final cardBill =
        RegExp(
          r'credit ?card (?:bill|payment)|towards (?:your )?(?:\w+ )*credit card|payment received (?:towards|on|for) your',
        ).hasMatch(lower) ||
        RegExp(r'credit ?card|cred club|\bcred\b|bill ?desk.*card').hasMatch(m);
    if (cardBill) return FinKind.cardBillPayment;
    if (RegExp(
      r'\b(self|own account|to self|self transfer)\b',
    ).hasMatch(lower)) {
      return FinKind.transfer;
    }
    if (RegExp(
      r'\b(sip|mutual fund|zerodha|groww|upstox|indian clearing|nse clearing|bse ltd|demat|\bnps\b|ppf)\b',
    ).hasMatch('$lower $m')) {
      return FinKind.investment;
    }
    if (dir == FinDirection.debit &&
        RegExp(r'\batm\b|cash withdrawal|withdrawn at').hasMatch(lower)) {
      return FinKind.cashWithdrawal;
    }
    return dir == FinDirection.credit ? FinKind.income : FinKind.purchase;
  }

  // ── Account, reference, merchant ─────────────────────────────────────────

  static (String, FinAccountType)? _account(String text) {
    final card = RegExp(
      r'card\s*(?:no\.?|number)?\s*(?:ending\s*(?:with|in)?)?\s*[:\-]?\s*[x*X.]*\s*(\d{4})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (card != null) return (card.group(1)!, FinAccountType.card);
    final acct = RegExp(
      r'(?:a/?c|acct|account|\bac)\s*(?:no\.?|number)?\s*[:\-]?\s*[x*X.]*\s*(\d{3,6})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (acct != null) {
      final d = acct.group(1)!;
      return (
        d.length > 4 ? d.substring(d.length - 4) : d,
        FinAccountType.bank,
      );
    }
    if (RegExp(
      r'paytm (?:wallet|balance)|wallet',
      caseSensitive: false,
    ).hasMatch(text)) {
      return ('WLT', FinAccountType.wallet);
    }
    return null;
  }

  static String? _ref(String text) {
    final axis = RegExp(
      r'upi/p2[am]/(\d{6,})',
      caseSensitive: false,
    ).firstMatch(text);
    if (axis != null) return axis.group(1);
    final m = RegExp(
      r'(?:upi\s*ref(?:erence)?\s*(?:no\.?|number)?|ref(?:erence)?\s*(?:no\.?|number|id)?|refno|utr\s*(?:no\.?)?|rrn|txn\s*(?:id|no\.?)?|transaction id|upi)\s*(?:is\s+)?[:\-#.]?\s*([0-9]{6,})',
      caseSensitive: false,
    ).firstMatch(text);
    if (m != null) return m.group(1);
    final paren = RegExp(
      r'\((?:upi|ref)\s*([0-9]{6,})\)',
      caseSensitive: false,
    ).firstMatch(text);
    return paren?.group(1);
  }

  static final _stop = RegExp(
    r'\s+(?:on|ref|upi|via|from|using|thru|through|dated|date|avl|not you|if not|call|sms|\(|towards)\b.*$',
    caseSensitive: false,
  );

  static String? _clean(String? s) {
    if (s == null) return null;
    var v = s.replaceFirst(_stop, '').trim();
    v = v.replaceAll(RegExp(r'^[\s:\-.]+|[\s:\-.,;]+$'), '');
    if (v.isEmpty || v.length > 60 || RegExp(r'^\d+$').hasMatch(v)) return null;
    return v;
  }

  static String? _merchant(String text, FinDirection dir) {
    final patterns = <RegExp>[
      RegExp(
        r'upi/p2[am]/\d+/([^/\n]+?)(?:/|\s+not you|$)',
        caseSensitive: false,
      ),
      RegExp(r'\bto\s+vpa\s+(\S+)', caseSensitive: false),
      RegExp(r'\btrf to\s+(.+?)\s+ref', caseSensitive: false),
      RegExp(r';\s*([A-Za-z0-9 &.@\-]+?)\s+credited', caseSensitive: false),
      RegExp(
        r'\bat\s+([A-Za-z0-9 &.@\x27\-]+?)(?:\s+on\b|\.\s|\s+avl|\s+not you|$)',
        caseSensitive: false,
      ),
      RegExp(r'\bon\s+([A-Z][A-Z0-9 &.\-]{2,}?)\.\s', caseSensitive: true),
      RegExp(
        r'\bfor\s+([A-Z][A-Za-z0-9 &.\-]{2,}?)\s+(?:on|order|subscription)\b',
      ),
      if (dir == FinDirection.debit) ...[
        RegExp(
          r'\bto\s+([A-Za-z0-9@._\- &]+?)(?:\s+on\b|\s+ref|\s+upi|\s+via|\.\s|$)',
          caseSensitive: false,
        ),
        RegExp(
          r'\bpaid\s+(?:rs\.?|inr|₹)?\s*[0-9,.]+\s+to\s+(.+?)(?:\s+from|\.|$)',
          caseSensitive: false,
        ),
      ] else ...[
        RegExp(
          r'(?:^|\.\s)([A-Za-z][A-Za-z .]+?)\s+(?:has\s+)?(?:paid|sent)\s+you',
        ),
        RegExp(r'\bfrom\s+vpa\s+(\S+)', caseSensitive: false),
        RegExp(
          r'\bby\s+(?:neft|imps|rtgs|upi)[-\s/]*(.+?)(?:\.\s|\s+avl|\s+on\b|\s+ref|$)',
          caseSensitive: false,
        ),
        RegExp(
          r'\bby\s+([A-Za-z][A-Za-z0-9 &.\-]+?)\s+on\b',
          caseSensitive: false,
        ),
        RegExp(
          r'\bfrom\s+([A-Za-z][A-Za-z0-9@._\- &]+?)(?:\s+on\b|\s+ref|\s+upi|\.\s|\s+\(|$)',
          caseSensitive: false,
        ),
      ],
    ];
    for (final p in patterns) {
      final v = _clean(p.firstMatch(text)?.group(1));
      if (v == null) continue;
      final l = v.toLowerCase();
      // Not a merchant: the user's own account or card.
      if (RegExp(r'^(your|a/?c|acct|account|hdfc bank a|card)\b').hasMatch(l)) {
        continue;
      }
      return v;
    }
    return null;
  }

  // ── Bank ─────────────────────────────────────────────────────────────────

  static const _banks = {
    'hdfc': 'HDFC Bank',
    'sbi': 'SBI',
    'icici': 'ICICI Bank',
    'axis': 'Axis Bank',
    'kotak': 'Kotak Bank',
    'kmbl': 'Kotak Bank',
    'pnb': 'PNB',
    'bob': 'Bank of Baroda',
    'barb': 'Bank of Baroda',
    'idfc': 'IDFC First Bank',
    'yesb': 'Yes Bank',
    'yes bank': 'Yes Bank',
    'indus': 'IndusInd Bank',
    'canara': 'Canara Bank',
    'cnrb': 'Canara Bank',
    'union': 'Union Bank',
    'ubin': 'Union Bank',
    'federal': 'Federal Bank',
    'paytm': 'Paytm',
    'amazon pay': 'Amazon Pay',
    'google pay': 'Google Pay',
    'gpay': 'Google Pay',
    'phonepe': 'PhonePe',
    'bhim': 'BHIM',
    'mobikwik': 'MobiKwik',
    'freecharge': 'Freecharge',
    'payzapp': 'HDFC PayZapp',
    'jupiter': 'Jupiter',
    'onecard': 'OneCard',
    'au bank': 'AU Bank',
    'aubank': 'AU Bank',
  };

  static String? _bank(String sender, String lower) {
    final s = sender.toLowerCase().replaceAll(' ', '');
    for (final e in _banks.entries) {
      if (s.contains(e.key.replaceAll(' ', ''))) return e.value;
    }
    for (final e in _banks.entries) {
      if (RegExp('\\b${RegExp.escape(e.key)}\\b').hasMatch(lower)) {
        return e.value;
      }
    }
    return null;
  }

  // ── Dates ────────────────────────────────────────────────────────────────

  static const _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static int _year(String y) {
    final n = int.parse(y);
    return n < 100 ? 2000 + n : n;
  }

  /// The date the message states. When it is the day the message arrived,
  /// the arrival time is used (messages rarely carry a time); a stated time
  /// wins; an older date (a delayed message) keeps midday. Falls back to
  /// the arrival time.
  static DateTime dateIn(String text, DateTime received) {
    DateTime? day;
    Match? m;
    if ((m = RegExp(r'\b(\d{4})-(\d{2})-(\d{2})').firstMatch(text)) != null) {
      day = DateTime(
        int.parse(m!.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    } else if ((m = RegExp(
              r'\b(\d{1,2})[-/ ]?([A-Za-z]{3})[a-z]*[-/ ]?(\d{2,4})\b',
            ).firstMatch(text)) !=
            null &&
        _months.containsKey(m!.group(2)!.toLowerCase())) {
      day = DateTime(
        _year(m.group(3)!),
        _months[m.group(2)!.toLowerCase()]!,
        int.parse(m.group(1)!),
      );
    } else if ((m = RegExp(
          r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b',
        ).firstMatch(text)) !=
        null) {
      day = DateTime(
        _year(m!.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
    if (day == null || day.isAfter(received.add(const Duration(days: 1)))) {
      return received;
    }
    final t = RegExp(
      r'\b([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?(?:\s*([ap])\.?m\b)?',
      caseSensitive: false,
    ).firstMatch(text);
    if (t != null) {
      var h = int.parse(t.group(1)!);
      final ap = t.group(4)?.toLowerCase();
      if (ap == 'p' && h < 12) h += 12;
      if (ap == 'a' && h == 12) h = 0;
      return DateTime(
        day.year,
        day.month,
        day.day,
        h,
        int.parse(t.group(2)!),
        int.parse(t.group(3) ?? '0'),
      );
    }
    final sameDay =
        day.year == received.year &&
        day.month == received.month &&
        day.day == received.day;
    return sameDay ? received : DateTime(day.year, day.month, day.day, 12);
  }
}
