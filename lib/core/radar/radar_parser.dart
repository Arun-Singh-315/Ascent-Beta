/// Life Radar: reads the bank, card and biller messages that are *not*
/// money already moved (the ones `FinParser` sets aside) and finds what is
/// coming up: an auto-pay set up, a debit announced, a card statement, a
/// bill, an EMI, a renewal, or a payment that failed. Pure and on the
/// phone; nothing is sent anywhere.
library;

enum RadarKind {
  mandate,
  preDebit,
  cardStatement,
  bill,
  emi,
  renewal,
  failedPayment,
}

enum RadarCycle { weekly, monthly, quarterly, yearly }

/// One thing found in a message.
class RadarSignal {
  const RadarSignal({
    required this.kind,
    required this.merchant,
    this.amountMinor,
    this.dueDate,
    this.cycle,
    this.cardLast4,
    this.reason,
  });

  final RadarKind kind;

  /// Who is paid ("Anthropic", "Electricity", "HDFC Credit Card").
  final String merchant;

  /// In paise; null when the message names no amount.
  final int? amountMinor;

  /// The next date it is due (the day only). For a failed payment, the day
  /// it failed.
  final DateTime? dueDate;

  /// How often it repeats, when the message says.
  final RadarCycle? cycle;
  final String? cardLast4;

  /// Why a payment failed, in a few words.
  final String? reason;

  /// "Anthropic · ₹2,399"
  String get label =>
      amountMinor == null ? merchant : '$merchant · ${rupees(amountMinor!)}';

  @override
  String toString() =>
      'RadarSignal($kind, $merchant, $amountMinor, $dueDate, $cycle, '
      '$cardLast4, $reason)';
}

/// "₹2,399" or "₹1,240.50", grouped the Indian way.
String rupees(int minor) {
  final whole = minor ~/ 100, paise = minor % 100;
  final s = whole.toString();
  String grouped;
  if (s.length <= 3) {
    grouped = s;
  } else {
    final head = s.substring(0, s.length - 3);
    final tail = s.substring(s.length - 3);
    final parts = <String>[];
    for (var i = head.length; i > 0; i -= 2) {
      parts.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
    }
    grouped = '${parts.join(',')},$tail';
  }
  return paise == 0
      ? '₹$grouped'
      : '₹$grouped.${paise.toString().padLeft(2, '0')}';
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

int _year(String y) {
  final n = int.parse(y);
  return n < 100 ? 2000 + n : n;
}

/// The first date written in [text] ("20/11/2026", "20-11-26",
/// "18-Dec-26", "18 Dec 2026", "2026-12-18", "18 Dec"), or null.
DateTime? firstDate(String text, DateTime received) {
  Match? m;
  if ((m = RegExp(r'\b(\d{4})-(\d{2})-(\d{2})\b').firstMatch(text)) != null) {
    return DateTime(
      int.parse(m!.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }
  for (final match in RegExp(
    r'\b(\d{1,2})(?:st|nd|rd|th)?[-/ ]?([A-Za-z]{3})[a-z]*\.?(?:[-/, ]+(\d{2,4}))?\b',
  ).allMatches(text)) {
    final month = _months[match.group(2)!.toLowerCase()];
    if (month == null) continue;
    final day = int.parse(match.group(1)!);
    if (day < 1 || day > 31) continue;
    final year = match.group(3) == null
        ? received.year
        : _year(match.group(3)!);
    var date = DateTime(year, month, day);
    // "18 Dec" with no year written means the next 18 Dec.
    if (match.group(3) == null &&
        date.isBefore(DateTime(received.year, received.month, received.day))) {
      date = DateTime(year + 1, month, day);
    }
    return date;
  }
  if ((m = RegExp(
        r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b',
      ).firstMatch(text)) !=
      null) {
    final day = int.parse(m!.group(1)!), month = int.parse(m.group(2)!);
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      return DateTime(_year(m.group(3)!), month, day);
    }
  }
  return null;
}

/// The first date after a [label] such as "Start date" or "due date".
DateTime? _dateAfter(String text, String label, DateTime received) {
  final i = text.toLowerCase().indexOf(label);
  if (i < 0) return null;
  return firstDate(text.substring(i + label.length), received);
}

/// The next date on or after [from] that falls on [start]'s day of the
/// cycle (the same day of the month for monthly; a short month uses its
/// last day).
DateTime nextDue(DateTime start, RadarCycle cycle, DateTime from) {
  final today = DateTime(from.year, from.month, from.day);
  var d = DateTime(start.year, start.month, start.day);
  DateTime monthsOn(DateTime base, int n) {
    final y = base.year + (base.month - 1 + n) ~/ 12;
    final mo = (base.month - 1 + n) % 12 + 1;
    final last = DateTime(y, mo + 1, 0).day;
    return DateTime(y, mo, start.day > last ? last : start.day);
  }

  var i = 0;
  while (d.isBefore(today) && i < 600) {
    i++;
    d = switch (cycle) {
      RadarCycle.weekly => d.add(const Duration(days: 7)),
      RadarCycle.monthly => monthsOn(start, i),
      RadarCycle.quarterly => monthsOn(start, 3 * i),
      RadarCycle.yearly => monthsOn(start, 12 * i),
    };
  }
  return d;
}

final _amountRe = RegExp(
  r'(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
  caseSensitive: false,
);

int? _toMinor(String raw) {
  final v = double.tryParse(raw.replaceAll(',', ''));
  return v == null ? null : (v * 100).round();
}

/// The amount right after [label] ("Total amount due", "Current
/// transaction amount"), else the first amount in the text.
int? _amount(String text, {String? label}) {
  if (label != null) {
    final i = text.toLowerCase().indexOf(label);
    if (i >= 0) {
      final m = _amountRe.firstMatch(text.substring(i));
      if (m != null) return _toMinor(m.group(1)!);
    }
  }
  final m = _amountRe.firstMatch(text);
  return m == null ? null : _toMinor(m.group(1)!);
}

String? _card(String text) => RegExp(
  r'(?:card|a/?c|account)[^0-9]{0,30}?(?:ending(?: with| in)?|xx+|\*+)\s*(\d{4})\b',
  caseSensitive: false,
).firstMatch(text)?.group(1);

RadarCycle? _cycle(String lower) {
  final m = RegExp(
    r'frequency\W*(weekly|monthly|quarterly|yearly|annually|annual)|\b(monthly|weekly|quarterly|yearly|annually)\b',
  ).firstMatch(lower);
  final w = m?.group(1) ?? m?.group(2);
  return switch (w) {
    'weekly' => RadarCycle.weekly,
    'monthly' => RadarCycle.monthly,
    'quarterly' => RadarCycle.quarterly,
    'yearly' || 'annually' || 'annual' => RadarCycle.yearly,
    _ => null,
  };
}

String _tidy(String name) {
  var n = name
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'''^[\s"'(:-]+|[\s"'.),:-]+$'''), '')
      .trim();
  if (n.length > 32) n = n.substring(0, 32).trim();
  if (n.isEmpty) return n;
  // "ANTHROPIC" → "Anthropic"; "Netflix" stays.
  if (n == n.toUpperCase() && n.length > 3) {
    n = n
        .toLowerCase()
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
  return n;
}

String? _firstGroup(String text, List<String> patterns) {
  for (final p in patterns) {
    final m = RegExp(p, caseSensitive: false).firstMatch(text);
    if (m != null && m.group(1)!.trim().isNotEmpty) return _tidy(m.group(1)!);
  }
  return null;
}

/// Reads one message. Returns null when it is not about something coming
/// up (or a payment that failed). OTPs and offers never count.
RadarSignal? parseRadar({
  required String body,
  required DateTime receivedAt,
  String sender = '',
}) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  final lower = text.toLowerCase();
  if (text.isEmpty) return null;
  // Block OTPs, promos, cashback, discounts, rewards, vouchers, telecom
  // recharge ads, fraud alerts and generic marketing noise.
  if (RegExp(
    r'\botp\b|one[- ]time password|verification code|\boffer\b|apply now|pre-?approved|\bwin\b'
    r'|cashback|discount|voucher|coupon|reward points?|\bcoins?\b|\bbonus\b|referral'
    r'|survey|feedback|credit score|loan of up to|cyber ?fraud|scam alert|phishing'
    r'|\bflat\s+(?:₹|rs|inr|\d+%)|\bupto\s+(?:₹|rs|inr)|\bup to\s+(?:₹|rs|inr)'
    r'|\boff\s+on\b|\bfree\s+(?:data|talktime|sms|trial)|\bget\s+(?:₹|rs\.?|inr)'
    r'|\bsave\s+(?:₹|rs\.?|inr)|\bearn\s+(?:₹|rs\.?|inr)',
  ).hasMatch(lower)) {
    return null;
  }
  final today = DateTime(receivedAt.year, receivedAt.month, receivedAt.day);
  final card = _card(text);

  // A payment that did not go through.
  if (RegExp(
    r'could not be (?:completed|processed)|\bdeclined\b|\bfailed\b|\bunsuccessful\b',
  ).hasMatch(lower)) {
    final reason =
        RegExp(
          r'international (?:online )?usage (?:is )?disabled',
        ).hasMatch(lower)
        ? 'International online use is off on the card'
        : RegExp(r'insufficient (?:funds|balance)').hasMatch(lower)
        ? 'Not enough balance'
        : RegExp(r'limit').hasMatch(lower)
        ? 'Card limit reached'
        : null;
    return RadarSignal(
      kind: RadarKind.failedPayment,
      merchant:
          _firstGroup(text, [
            r'(?:payment|transaction) (?:for|to|at) ([A-Za-z0-9 .&-]{2,40}?)(?: of| using| on| could| was| has|\.|,|$)',
            r'\bat ([A-Za-z0-9 .&-]{2,40}?)(?: on| could| was|\.|,|$)',
          ]) ??
          'A payment',
      amountMinor: _amount(text),
      dueDate: today,
      cardLast4: card,
      reason: reason,
    );
  }

  // An auto-pay set up: e-mandate, standing instruction, UPI AutoPay.
  if (RegExp(
        r'e-?mandate|standing instruction|\bsi\b|autopay|auto-?pay|auto debit',
      ).hasMatch(lower) &&
      RegExp(r'regist|set ?up|created|activated|successful').hasMatch(lower)) {
    final cycle = _cycle(lower) ?? RadarCycle.monthly;
    final start =
        _dateAfter(text, 'start date', receivedAt) ??
        firstDate(text, receivedAt) ??
        today;
    return RadarSignal(
      kind: RadarKind.mandate,
      merchant:
          _firstGroup(text, [
            r'payment for ([A-Za-z0-9 .&-]{2,40}?) is registered',
            r'(?:mandate|autopay|auto-?pay|instruction) (?:for|to|towards) ([A-Za-z0-9 .&-]{2,40}?)(?: of| has| is| for| on|\.|,|$)',
            r'\bfor ([A-Za-z0-9 .&-]{2,40}?) (?:has been|is) (?:registered|set|created)',
          ]) ??
          'Auto-pay',
      amountMinor:
          _amount(text, label: 'current transaction amount') ??
          _amount(text, label: 'amount') ??
          _amount(text),
      // The first charge usually goes through as the mandate is set up,
      // so the next one is the following cycle from tomorrow on.
      dueDate: nextDue(start, cycle, today.add(const Duration(days: 1))),
      cycle: cycle,
      cardLast4: card,
    );
  }

  // A debit announced ahead of time.
  if (RegExp(
    r'will be (?:debited|deducted|charged)|to be debited|is scheduled',
  ).hasMatch(lower)) {
    return RadarSignal(
      kind: RadarKind.preDebit,
      merchant:
          _firstGroup(text, [
            r'(?:towards|for|to) ([A-Za-z0-9 .&-]{2,40}?)(?: on| via| using| from|\.|,|$)',
          ]) ??
          'A payment',
      amountMinor: _amount(text),
      dueDate: firstDate(text, receivedAt) ?? today,
      cycle: _cycle(lower),
      cardLast4: card,
    );
  }

  final dueWords = RegExp(
    r'\bdue\b|\bdue date\b|pay by|payable by|last date',
  ).hasMatch(lower);

  // A credit card statement.
  if (RegExp(
        r'total amount due|minimum amount due|statement',
      ).hasMatch(lower) &&
      RegExp(r'card').hasMatch(lower)) {
    return RadarSignal(
      kind: RadarKind.cardStatement,
      merchant: card == null ? 'Credit card' : 'Card $card',
      amountMinor:
          _amount(text, label: 'total amount due') ??
          _amount(text, label: 'total due') ??
          _amount(text),
      dueDate:
          _dateAfter(text, 'due date', receivedAt) ??
          _dateAfter(text, 'due by', receivedAt) ??
          _dateAfter(text, 'due on', receivedAt) ??
          firstDate(text, receivedAt),
      cycle: RadarCycle.monthly,
      cardLast4: card,
    );
  }

  // A loan EMI.
  if (RegExp(r'\bemi\b').hasMatch(lower) &&
      (dueWords || RegExp(r'\bon\b').hasMatch(lower))) {
    return RadarSignal(
      kind: RadarKind.emi,
      merchant:
          _firstGroup(text, [
            r'emi (?:for|of|towards) (?:your )?([A-Za-z0-9 .&-]{2,40}?)(?: loan)?(?: of| is| due| on|\.|,|$)',
          ]) ??
          'Loan EMI',
      amountMinor: _amount(text),
      dueDate:
          _dateAfter(text, 'due', receivedAt) ?? firstDate(text, receivedAt),
      cycle: RadarCycle.monthly,
    );
  }

  // A renewal, premium or plan ending (skip generic prepaid recharge spam).
  if (RegExp(
        r'renew|premium (?:is )?due|plan (?:expires|will expire|ends)|subscription (?:expires|ends|renews)|validity (?:expires|ends)',
      ).hasMatch(lower) &&
      !RegExp(
        r'\b(recharge\s+(?:now|with|pack|offer)|data\s+pack|talktime|unlimited\s+calls?|gb/day|mb/day)\b',
      ).hasMatch(lower)) {
    final name = _firstGroup(text, [
      r'your ([A-Za-z0-9 .&-]{2,40}?) (?:plan|subscription|policy|membership)',
      r'(?:plan|subscription|policy|membership) (?:for|of|with) ([A-Za-z0-9 .&-]{2,40}?)(?: will| is| expires| renews| ends|\.|,|$)',
    ]);
    final amt = _amount(text);
    final due = firstDate(text, receivedAt);
    if (name != null &&
        !_junkMerchant.hasMatch(name.toLowerCase()) &&
        (amt == null || amt > 0) &&
        due != null) {
      return RadarSignal(
        kind: RadarKind.renewal,
        merchant: name,
        amountMinor: amt,
        dueDate: due,
        cycle: _cycle(lower),
      );
    }
  }

  // A bill (must name a real biller, positive amount if present, and a due date).
  if (RegExp(r'\bbill\b').hasMatch(lower) && dueWords) {
    final name = _firstGroup(text, [
      r'your ([A-Za-z0-9 .&-]{2,30}?) bill',
      r'([A-Za-z0-9.&-]{2,30}) bill',
    ]);
    final amt = _amount(text, label: 'amount') ?? _amount(text);
    final due =
        _dateAfter(text, 'due date', receivedAt) ??
        _dateAfter(text, 'due by', receivedAt) ??
        _dateAfter(text, 'due on', receivedAt) ??
        _dateAfter(text, 'pay by', receivedAt) ??
        firstDate(text, receivedAt);
    // Reject noisy SMS fragments without a meaningful biller name or due date.
    if (name != null &&
        !_junkMerchant.hasMatch(name.toLowerCase()) &&
        due != null &&
        (amt == null || amt > 0) &&
        !RegExp(
          r'generated\s+successfully|paid\s+successfully|thank\s+you\s+for\s+paying|no\s+amount\s+due',
        ).hasMatch(lower)) {
      return RadarSignal(
        kind: RadarKind.bill,
        merchant: name,
        amountMinor: amt,
        dueDate: due,
        cycle: RadarCycle.monthly,
      );
    }
  }
  return null;
}

final _junkMerchant = RegExp(
  r'^(?:a|an|the|my|your|our|pay|get|free|save|no|new|this|that|total|min|minimum|final|next|last|due|bill|current|online|monthly|amount|to|on|of|for|with|and|from|recharge|pack|plan|data|offer|order)$',
);
