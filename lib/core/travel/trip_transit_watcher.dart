import '../database/app_database.dart';
import 'nearby_finder.dart' show metersBetween;
import 'trip_purpose.dart';

/// Pure opt-in detection helpers for active live trips:
/// - Spots cab / metro / fuel / toll clues in SMS text (excluding OTPs & refunds).
/// - Spots meaningful local transit hops (`>= 1.5 km`) from periodic trail dots.
/// Never sends anything off-device, and every result becomes an editable prompt.

final _otpOrCancel = RegExp(
  r'\b(otp|one[ -]?time password|verification code|cancelled|canceled|refund initiated|refund of)\b',
  caseSensitive: false,
);

final _metroRx = RegExp(
  r'\b(dmrc|delhi metro|bmrcl|namma metro|mumbai metro|hyderabad metro|l&t metro|cmrl|chennai metro|kolkata metro|pune metro|kochi metro|nmrc|noida metro|jaipur metro|jmrc|lucknow metro|upmrcl|ahmedabad metro|nagpur metro|metro rail|metro qr|metro ticket|metro token|rapid metro|aqua line|blue line|yellow line|red line|green line|pink line|violet line|magenta line|purple line)\b',
  caseSensitive: false,
);

final _cabRx = RegExp(
  r'\b(uber|ola ?cabs?|rapido|blusmart|namma yatri|meru|savaari|mega cabs|cab ride|auto ride|trip fare|ride fare|your ride with)\b',
  caseSensitive: false,
);

final _fuelRx = RegExp(
  r'\b(hpcl|bpcl|iocl|indian ?oil|bharat petroleum|hindustan petroleum|shell|jio-bp|petrol|diesel|fuel station|cng)\b',
  caseSensitive: false,
);

final _tollRx = RegExp(
  r'\b(fastag|toll plaza|nhai|netc|toll deducted|parking fee)\b',
  caseSensitive: false,
);

final _amountRx = RegExp(
  r'(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);

final _fromToRx = RegExp(
  r'\bfrom\s+([A-Za-z][A-Za-z0-9 .\-]{2,28}?)\s+to\s+([A-Za-z][A-Za-z0-9 .\-]{2,28}?)(?=\s+(?:on|at|for|rs|inr|₹|fare|via|valid|ref|token|qr|ticket|with|is)\b|[.,;\n]|$)',
  caseSensitive: false,
);

/// Extracts a calm, editable [TripTransitPrompt] from an SMS / receipt snippet,
/// or `null` if it doesn't look like a cab, metro, fuel, or toll event.
TripTransitPrompt? detectTransitHintFromSms(
  String body, {
  String? id,
  DateTime? at,
}) {
  final text = body.trim();
  if (text.isEmpty || _otpOrCancel.hasMatch(text)) return null;

  TripTransitKind? kind;
  String? op;
  if (_metroRx.hasMatch(text)) {
    kind = TripTransitKind.metro;
    op = _metroRx.firstMatch(text)?.group(0)?.trim();
  } else if (_cabRx.hasMatch(text)) {
    kind = TripTransitKind.cab;
    op = _cabRx.firstMatch(text)?.group(0)?.trim();
  } else if (_tollRx.hasMatch(text)) {
    kind = TripTransitKind.toll;
    op = 'FASTag / Toll';
  } else if (_fuelRx.hasMatch(text)) {
    kind = TripTransitKind.fuel;
    op = _fuelRx.firstMatch(text)?.group(0)?.trim();
  }
  if (kind == null) return null;

  final amtRaw = _amountRx.firstMatch(text)?.group(1)?.replaceAll(',', '');
  final amount = amtRaw == null ? null : double.tryParse(amtRaw);
  final route = _fromToRx.firstMatch(text);
  final fromPlace = route?.group(1)?.trim();
  final toPlace = route?.group(2)?.trim();
  final when = at ?? DateTime.now();
  final promptId = id ?? 'sms:${kind.name}:${when.millisecondsSinceEpoch}';

  final (title, subtitle) = switch (kind) {
    TripTransitKind.metro => (
      'Used the metro?',
      fromPlace != null && toPlace != null
          ? '$fromPlace → $toPlace · tap to review & add bill'
          : 'Scan or attach your metro ticket to extract fare & stations.',
    ),
    TripTransitKind.cab => (
      'Looks like you took a cab',
      amount != null
          ? 'Add ₹${amount.round()} ${op ?? 'cab'} bill to this trip?'
          : 'Want to add the cab or auto bill to this trip?',
    ),
    TripTransitKind.toll => (
      'Toll / parking detected',
      amount != null
          ? 'Add ₹${amount.round()} toll to this trip?'
          : 'Want to log this toll or parking fee?',
    ),
    TripTransitKind.fuel => (
      'Fuel stop detected',
      amount != null
          ? 'Add ₹${amount.round()} fuel bill to this trip?'
          : 'Want to log this fuel expense?',
    ),
  };

  return TripTransitPrompt(
    id: promptId,
    kind: kind,
    title: title,
    subtitle: subtitle,
    at: when,
    source: 'sms',
    amount: amount,
    fromPlace: fromPlace,
    toPlace: toPlace,
    operatorName: op,
  );
}

/// Detects a meaningful city transit hop from recent trail points during an
/// active live trip (only when user opted into Live Trip Watch).
/// Triggers only once a hop is between `1.5 km` and `45 km` within 90 minutes,
/// avoiding inter-city trains or tiny walks around a hotel.
TripTransitPrompt? detectTransitHop(
  List<TripPointRow> points, {
  required Set<String> seenIds,
  DateTime? now,
}) {
  if (points.length < 2) return null;
  final sorted = [...points]..sort((a, b) => a.at.compareTo(b.at));
  final current = now ?? sorted.last.at;
  // Look only at recent movement (last 2 hours).
  final recent = sorted
      .where((p) => current.difference(p.at).inMinutes <= 120)
      .toList();
  if (recent.length < 2) return null;

  final start = recent.first;
  final end = recent.last;
  final minutes = end.at.difference(start.at).inMinutes;
  if (minutes < 6 || minutes > 90) return null;

  final km = metersBetween(start.lat, start.lon, end.lat, end.lon) / 1000.0;
  if (km < 1.5 || km > 45.0) return null;

  // Bucket by hour so we ask at most once per hop window.
  final bucket =
      'hop:${end.at.year}-${end.at.month}-${end.at.day}:${end.at.hour}';
  if (seenIds.contains(bucket)) return null;

  final kmLabel = km.toStringAsFixed(1);
  return TripTransitPrompt(
    id: bucket,
    kind: TripTransitKind.cab,
    title: 'Moved ~$kmLabel km — took a cab or metro?',
    subtitle:
        'Log the bill or scan a metro ticket so your trip spend stays accurate.',
    at: end.at,
    source: 'movement',
  );
}
