import 'package:flutter/foundation.dart';

import 'ticket_parser.dart';

/// Structured result extracted from an Indian Metro QR ticket, PDF, screenshot
/// (OCR), or SMS. Every field is editable before saving as a booking or bill.
@immutable
class MetroTicketData {
  const MetroTicketData({
    this.operatorName,
    this.city,
    this.fromStation,
    this.toStation,
    this.fare,
    this.passengers = 1,
    this.travelAt,
    this.timed = false,
    this.ticketRef,
    this.ticketType = 'Single Journey',
    this.lineName,
    this.rawText = '',
  });

  final String? operatorName;
  final String? city;
  final String? fromStation;
  final String? toStation;
  final double? fare;
  final int passengers;
  final DateTime? travelAt;
  final bool timed;
  final String? ticketRef;

  /// `'Single Journey'`, `'Return Journey'`, `'Day Pass'`, or `'Smart Card Recharge'`.
  final String ticketType;
  final String? lineName;
  final String rawText;

  bool get hasRoute =>
      (fromStation?.trim().isNotEmpty ?? false) &&
      (toStation?.trim().isNotEmpty ?? false);

  bool get hasUsefulData =>
      operatorName != null ||
      fromStation != null ||
      toStation != null ||
      fare != null ||
      ticketRef != null;

  String get displayTitle {
    if (hasRoute) return 'Metro: $fromStation → $toStation';
    if (operatorName != null) return '$operatorName ($ticketType)';
    return 'Metro ticket';
  }

  TicketDraft toTicketDraft() => TicketDraft(
    kind: BookingKind.metro,
    title: displayTitle,
    number: lineName ?? operatorName,
    ref: ticketRef,
    from: fromStation,
    to: toStation,
    price: fare,
    start: travelAt,
    startTimed: timed,
    note: [
      ?city,
      ticketType,
      if (passengers > 1) '$passengers passengers',
    ].join(' · '),
  );
}

const _metroOperators = <String, (String operator, String city)>{
  'dmrc': ('Delhi Metro (DMRC)', 'Delhi'),
  'delhi metro': ('Delhi Metro (DMRC)', 'Delhi'),
  'bmrcl': ('Namma Metro (BMRCL)', 'Bengaluru'),
  'namma metro': ('Namma Metro (BMRCL)', 'Bengaluru'),
  'bangalore metro': ('Namma Metro (BMRCL)', 'Bengaluru'),
  'bengaluru metro': ('Namma Metro (BMRCL)', 'Bengaluru'),
  'mumbai metro': ('Mumbai Metro', 'Mumbai'),
  'mmmocl': ('Mumbai Metro', 'Mumbai'),
  'mmopl': ('Mumbai Metro Line 1', 'Mumbai'),
  'mmrc': ('Mumbai Metro Aqua', 'Mumbai'),
  'aqua line': ('Mumbai Metro Aqua', 'Mumbai'),
  'hyderabad metro': ('Hyderabad Metro', 'Hyderabad'),
  'hmrl': ('Hyderabad Metro', 'Hyderabad'),
  'l&t metro': ('Hyderabad Metro', 'Hyderabad'),
  'cmrl': ('Chennai Metro (CMRL)', 'Chennai'),
  'chennai metro': ('Chennai Metro (CMRL)', 'Chennai'),
  'kolkata metro': ('Kolkata Metro', 'Kolkata'),
  'pune metro': ('Pune Metro', 'Pune'),
  'mahametro': ('Maha Metro', 'Pune / Nagpur'),
  'kochi metro': ('Kochi Metro (KMRL)', 'Kochi'),
  'kmrl': ('Kochi Metro (KMRL)', 'Kochi'),
  'nmrc': ('Noida Metro (NMRC)', 'Noida'),
  'noida metro': ('Noida Metro (NMRC)', 'Noida'),
  'jaipur metro': ('Jaipur Metro (JMRC)', 'Jaipur'),
  'jmrc': ('Jaipur Metro (JMRC)', 'Jaipur'),
  'lucknow metro': ('Lucknow Metro', 'Lucknow'),
  'upmrcl': ('Lucknow / UP Metro', 'Lucknow'),
  'ahmedabad metro': ('Ahmedabad Metro', 'Ahmedabad'),
  'gmrc': ('Gujarat Metro', 'Ahmedabad'),
  'nagpur metro': ('Nagpur Metro', 'Nagpur'),
  'rapid metro': ('Rapid Metro Gurugram', 'Gurugram'),
  'kanpur metro': ('Kanpur Metro', 'Kanpur'),
  'agra metro': ('Agra Metro', 'Agra'),
  'indore metro': ('Indore Metro', 'Indore'),
  'bhopal metro': ('Bhopal Metro', 'Bhopal'),
};

final _metroStrongSignal = RegExp(
  r'\b(dmrc|delhi metro|bmrcl|namma metro|mumbai metro|hyderabad metro|cmrl|chennai metro|kolkata metro|pune metro|kochi metro|nmrc|noida metro|jaipur metro|jmrc|lucknow metro|upmrcl|ahmedabad metro|nagpur metro|rapid metro|metro rail|metro qr|metro ticket|metro token|qr ticket|smart card recharge|source station|destination station|journey ticket|sjt|rjt)\b',
  caseSensitive: false,
);

/// True when [raw] strongly looks like a Metro QR ticket, PDF, screenshot, or SMS.
bool looksLikeMetroTicket(String raw) {
  final lower = raw.toLowerCase();
  if (_metroStrongSignal.hasMatch(lower)) return true;
  if (lower.contains('metro') &&
      (lower.contains('station') ||
          lower.contains('fare') ||
          lower.contains('token') ||
          lower.contains('qr') ||
          lower.contains('₹') ||
          lower.contains('rs.') ||
          lower.contains('inr'))) {
    return true;
  }
  return false;
}

final _months = <String, int>{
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

/// Parses Indian Metro QR tickets, PDFs, OCR screenshots, and SMS messages
/// (DMRC, BMRCL, Mumbai, Hyderabad, Chennai, Kolkata, Pune, Kochi, Noida,
/// Jaipur, Lucknow, Ahmedabad, Nagpur, Paytm/PhonePe/WhatsApp/ONDC metro).
MetroTicketData parseMetroTicket(String raw, {DateTime? now}) {
  final clean = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();
  if (clean.isEmpty) return const MetroTicketData();

  final lower = clean.toLowerCase();
  final refNow = now ?? DateTime.now();

  // 1. Operator & city
  String? operatorName;
  String? city;
  for (final entry in _metroOperators.entries) {
    if (lower.contains(entry.key)) {
      operatorName = entry.value.$1;
      city = entry.value.$2;
      break;
    }
  }
  if (operatorName == null && lower.contains('metro')) {
    operatorName = 'Metro Rail';
  }

  // 2. Line name
  final lineMatch = RegExp(
    r'\b((?:Yellow|Blue|Red|Green|Violet|Pink|Magenta|Orange|Grey|Aqua|Purple|Silver|Gold|Airport Express)\s+Line|Line\s*[0-9A-Z]+)\b',
    caseSensitive: false,
  ).firstMatch(clean);
  final lineName = lineMatch?.group(1)?.trim();

  // 3. Ticket type
  String ticketType = 'Single Journey';
  if (RegExp(
    r'\b(return|rjt|round\s*trip)\b',
    caseSensitive: false,
  ).hasMatch(clean)) {
    ticketType = 'Return Journey';
  } else if (RegExp(
    r'\b(day\s*pass|tourist\s*card|pass)\b',
    caseSensitive: false,
  ).hasMatch(clean)) {
    ticketType = 'Day Pass';
  } else if (RegExp(
    r'\b(smart\s*card|card\s*recharge|recharge|top[ -]?up)\b',
    caseSensitive: false,
  ).hasMatch(clean)) {
    ticketType = 'Smart Card Recharge';
  }

  // 4. Stations (supports labels, arrows, and "from X to Y")
  String? fromStation;
  String? toStation;

  final fromLabel = RegExp(
    r'(?:from|source(?:\s*station)?|origin|entry(?:\s*station)?|boarding(?:\s*station)?)\s*[:\-]\s*([^\n,|]+)',
    caseSensitive: false,
  ).firstMatch(clean);
  final toLabel = RegExp(
    r'(?:to|destination(?:\s*station)?|exit(?:\s*station)?|drop(?:\s*station)?)\s*[:\-]\s*([^\n,|]+)',
    caseSensitive: false,
  ).firstMatch(clean);

  if (fromLabel != null) fromStation = _cleanStation(fromLabel.group(1)!);
  if (toLabel != null) toStation = _cleanStation(toLabel.group(1)!);

  if (fromStation == null || toStation == null) {
    final arrow = RegExp(
      r'([A-Za-z][A-Za-z0-9 .\-()]{2,34}?)\s*(?:→|->|➜|—>|>>)\s*([A-Za-z][A-Za-z0-9 .\-()]{2,34}?)(?=\s+(?:fare|rs\.?|inr|₹|ticket|token|qr|valid|order|ref|date|time|passengers?|pax|on|at)\b|[.,;:\n|]|$)',
      caseSensitive: false,
    ).firstMatch(clean);
    if (arrow != null) {
      fromStation ??= _cleanStation(arrow.group(1)!);
      toStation ??= _cleanStation(arrow.group(2)!);
    }
  }

  if (fromStation == null || toStation == null) {
    final prose = RegExp(
      r'\bfrom\s+([A-Za-z][A-Za-z0-9 .\-]{2,30}?)\s+to\s+([A-Za-z][A-Za-z0-9 .\-]{2,30}?)(?=\s+(?:on|at|for|valid|fare|rs|inr|₹|qr|ticket|token|ref|id|via|line|passenger|adult|no\.?)\b|[.,;\n]|$)',
      caseSensitive: false,
    ).firstMatch(clean);
    if (prose != null) {
      fromStation ??= _cleanStation(prose.group(1)!);
      toStation ??= _cleanStation(prose.group(2)!);
    }
  }

  // 5. Fare (₹ / Rs / INR, prioritizing labeled Total/Fare)
  double? fare;
  final labeledFare = RegExp(
    r'(?:total\s*fare|ticket\s*fare|amount\s*paid|net\s*fare|total\s*amount|fare|paid|amount)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([0-9][0-9,]*(?:\.\d{1,2})?)',
    caseSensitive: false,
  ).firstMatch(clean);
  if (labeledFare != null) {
    fare = double.tryParse(labeledFare.group(1)!.replaceAll(',', ''));
  }
  if (fare == null) {
    final currency = RegExp(
      r'(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(clean);
    if (currency != null) {
      fare = double.tryParse(currency.group(1)!.replaceAll(',', ''));
    }
  }

  // 6. Passengers
  var passengers = 1;
  final paxMatch = RegExp(
    r'(?:passengers?|pax|tickets?|qty|count|persons?)\s*[:\-]?\s*(\d{1,2})\b',
    caseSensitive: false,
  ).firstMatch(clean);
  if (paxMatch != null) {
    final n = int.tryParse(paxMatch.group(1)!);
    if (n != null && n >= 1 && n <= 20) passengers = n;
  }

  // 7. Ticket / QR / Token / Order Reference
  String? ticketRef;
  final refMatch = RegExp(
    r'(?:ticket\s*(?:id|no|number)|qr\s*(?:id|ref|no)|token\s*(?:id|no)|order\s*(?:id|no)|booking\s*(?:id|no|ref)|ref(?:erence)?\s*(?:id|no)?)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{4,24})',
    caseSensitive: false,
  ).firstMatch(clean);
  if (refMatch != null) {
    final candidate = refMatch.group(1)!.trim();
    if (!RegExp(
      r'^(ticket|valid|paid|single|return|metro)$',
      caseSensitive: false,
    ).hasMatch(candidate)) {
      ticketRef = candidate;
    }
  }

  // 8. Date & time
  final (travelAt, timed) = _parseMetroDateTime(clean, refNow);

  return MetroTicketData(
    operatorName: operatorName,
    city: city,
    fromStation: fromStation,
    toStation: toStation,
    fare: fare,
    passengers: passengers,
    travelAt: travelAt,
    timed: timed,
    ticketRef: ticketRef,
    ticketType: ticketType,
    lineName: lineName,
    rawText: clean,
  );
}

String? _cleanStation(String raw) {
  var s = raw
      .replaceAll(
        RegExp(
          r'\s+(?:fare|rs\.?|inr|₹|ticket|token|qr|valid|order|ref|date|time|passengers?|pax)\b.*$',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(
        RegExp(
          r'\b(metro\s*station|station|platform|pf\s*\d+|line\s*\d+|[|•]+.*)$',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  s = s.replaceAll(RegExp(r'^[:\-.,]+|[:\-.,]+$'), '').trim();
  if (s.length < 2) return null;
  if (RegExp(
    r'^(fare|paid|valid|ticket|token|qr|total|date|time|na)$',
    caseSensitive: false,
  ).hasMatch(s)) {
    return null;
  }
  return s;
}

(DateTime?, bool) _parseMetroDateTime(String text, DateTime now) {
  DateTime? date;

  // dd/mm/yyyy or dd-mm-yyyy
  final numeric = RegExp(
    r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b',
  ).firstMatch(text);
  if (numeric != null) {
    final d = int.tryParse(numeric.group(1)!);
    final m = int.tryParse(numeric.group(2)!);
    var y = int.tryParse(numeric.group(3)!);
    if (d != null && m != null && y != null) {
      if (y < 100) y += 2000;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        date = DateTime(y, m, d);
      }
    }
  }

  // dd Mon yyyy (e.g. 28 Dec 2026)
  if (date == null) {
    final named = RegExp(
      r'\b(\d{1,2})\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s,]*(\d{4})?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (named != null) {
      final d = int.tryParse(named.group(1)!);
      final m = _months[named.group(2)!.toLowerCase().substring(0, 3)];
      final y = int.tryParse(named.group(3) ?? '') ?? now.year;
      if (d != null && m != null && d >= 1 && d <= 31) {
        date = DateTime(y, m, d);
      }
    }
  }

  // HH:mm [am|pm]
  final tm = RegExp(
    r'\b(\d{1,2}):(\d{2})(?::\d{2})?\s*(am|pm)?\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (tm != null) {
    var h = int.tryParse(tm.group(1)!) ?? 0;
    final min = int.tryParse(tm.group(2)!) ?? 0;
    final ap = tm.group(3)?.toLowerCase();
    if (ap == 'pm' && h < 12) h += 12;
    if (ap == 'am' && h == 12) h = 0;
    if (h >= 0 && h <= 23 && min >= 0 && min <= 59) {
      final base = date ?? now;
      return (DateTime(base.year, base.month, base.day, h, min), true);
    }
  }

  return (date, false);
}
