import 'package:flutter/foundation.dart';

/// Offline emergency, currency, and timezone reference for international trips.
/// Zero internet required while travelling.
@immutable
class CountryTravelInfo {
  const CountryTravelInfo({
    required this.country,
    required this.currency,
    required this.emergencyNumber,
    required this.timezoneNote,
    required this.visaHint,
    this.keywords = const [],
  });

  final String country;
  final String currency;
  final String emergencyNumber;
  final String timezoneNote;
  final String visaHint;
  final List<String> keywords;
}

const _intlDirectory = <CountryTravelInfo>[
  CountryTravelInfo(
    country: 'UAE',
    currency: 'AED (Dirham)',
    emergencyNumber: '999',
    timezoneNote: 'IST − 1h 30m',
    visaHint: 'e-Visa / Visa on arrival if eligible (US/UK/Schengen visa)',
    keywords: ['uae', 'dubai', 'abu dhabi', 'sharjah', 'dxb', 'auh', 'shj'],
  ),
  CountryTravelInfo(
    country: 'Thailand',
    currency: 'THB (Baht)',
    emergencyNumber: '191',
    timezoneNote: 'IST + 1h 30m',
    visaHint: 'Check current visa-exempt / e-Visa rules & return ticket',
    keywords: ['thailand', 'bangkok', 'phuket', 'krabi', 'chiang mai', 'pattaya', 'bkk', 'dmk', 'hkt', 'cnx'],
  ),
  CountryTravelInfo(
    country: 'Singapore',
    currency: 'SGD (Dollar)',
    emergencyNumber: '999',
    timezoneNote: 'IST + 2h 30m',
    visaHint: 'Tourist visa + SG Arrival Card (3 days before landing)',
    keywords: ['singapore', 'sin', 'sentosa'],
  ),
  CountryTravelInfo(
    country: 'Japan',
    currency: 'JPY (Yen)',
    emergencyNumber: '110',
    timezoneNote: 'IST + 3h 30m',
    visaHint: 'Sticker visa / e-Visa; Visit Japan Web QR for immigration',
    keywords: ['japan', 'tokyo', 'osaka', 'kyoto', 'sapporo', 'nara', 'hnd', 'nrt', 'kix', 'itm'],
  ),
  CountryTravelInfo(
    country: 'Indonesia',
    currency: 'IDR (Rupiah)',
    emergencyNumber: '112',
    timezoneNote: 'IST + 2h 30m (Bali)',
    visaHint: 'e-VoA / Visa on arrival + Bali tourist levy & customs QR',
    keywords: ['indonesia', 'bali', 'jakarta', 'ubud', 'kuta', 'dps', 'cgk'],
  ),
  CountryTravelInfo(
    country: 'Malaysia',
    currency: 'MYR (Ringgit)',
    emergencyNumber: '999',
    timezoneNote: 'IST + 2h 30m',
    visaHint: 'MDAC digital arrival card within 3 days before arrival',
    keywords: ['malaysia', 'kuala lumpur', 'penang', 'langkawi', 'kul'],
  ),
  CountryTravelInfo(
    country: 'Vietnam',
    currency: 'VND (Dong)',
    emergencyNumber: '113',
    timezoneNote: 'IST + 1h 30m',
    visaHint: 'Apply for e-Visa online; carry printed copy',
    keywords: ['vietnam', 'hanoi', 'ho chi minh', 'saigon', 'da nang', 'phu quoc', 'han', 'sgn', 'dad'],
  ),
  CountryTravelInfo(
    country: 'Sri Lanka',
    currency: 'LKR (Rupee)',
    emergencyNumber: '119',
    timezoneNote: 'Same as IST',
    visaHint: 'Check ETA online before flying',
    keywords: ['sri lanka', 'colombo', 'kandy', 'galle', 'ella', 'cmb'],
  ),
  CountryTravelInfo(
    country: 'Nepal',
    currency: 'NPR (Rupee)',
    emergencyNumber: '100',
    timezoneNote: 'IST + 15m',
    visaHint: 'No visa needed for Indian citizens (Passport or Voter ID)',
    keywords: ['nepal', 'kathmandu', 'pokhara', 'ktm'],
  ),
  CountryTravelInfo(
    country: 'Bhutan',
    currency: 'BTN / INR',
    emergencyNumber: '113',
    timezoneNote: 'IST + 30m',
    visaHint: 'Permit required (SDF fee); Passport or Voter ID',
    keywords: ['bhutan', 'paro', 'thimphu', 'pbh'],
  ),
  CountryTravelInfo(
    country: 'Maldives',
    currency: 'MVR (Rufiyaa)',
    emergencyNumber: '119',
    timezoneNote: 'IST − 30m',
    visaHint: 'Free VoA + IMUGA Traveller Declaration QR',
    keywords: ['maldives', 'male', 'mle'],
  ),
  CountryTravelInfo(
    country: 'United Kingdom',
    currency: 'GBP (Pound)',
    emergencyNumber: '999',
    timezoneNote: 'IST − 5h 30m (winter)',
    visaHint: 'UK Standard Visitor visa required in advance',
    keywords: ['uk', 'united kingdom', 'london', 'edinburgh', 'manchester', 'england', 'scotland', 'lhr', 'lgw', 'stn'],
  ),
  CountryTravelInfo(
    country: 'Europe / Schengen',
    currency: 'EUR (Euro)',
    emergencyNumber: '112',
    timezoneNote: 'IST − 4h 30m (winter)',
    visaHint: 'Schengen visa + mandatory €30k medical insurance',
    keywords: [
      'europe', 'schengen', 'france', 'paris', 'italy', 'rome', 'milan', 'venice',
      'spain', 'madrid', 'barcelona', 'germany', 'munich', 'frankfurt', 'berlin',
      'netherlands', 'amsterdam', 'switzerland', 'zurich', 'geneva', 'austria',
      'vienna', 'prague', 'greece', 'athens', 'santorini', 'portugal', 'lisbon',
      'cdg', 'ory', 'ams', 'fra', 'muc', 'zrh', 'gva', 'fco', 'mxp', 'mad', 'bcn',
    ],
  ),
  CountryTravelInfo(
    country: 'United States',
    currency: 'USD (Dollar)',
    emergencyNumber: '911',
    timezoneNote: 'IST − 9h 30m to − 13h 30m',
    visaHint: 'B1/B2 tourist visa required in advance',
    keywords: ['usa', 'us', 'united states', 'new york', 'nyc', 'san francisco', 'los angeles', 'chicago', 'miami', 'jfk', 'ewr', 'lga', 'lax', 'sfo', 'ord'],
  ),
  CountryTravelInfo(
    country: 'Canada',
    currency: 'CAD (Dollar)',
    emergencyNumber: '911',
    timezoneNote: 'IST − 9h 30m to − 13h 30m',
    visaHint: 'Visitor visa (or eTA if eligible) required',
    keywords: ['canada', 'toronto', 'vancouver', 'montreal', 'yyz', 'yvr'],
  ),
  CountryTravelInfo(
    country: 'Australia',
    currency: 'AUD (Dollar)',
    emergencyNumber: '000',
    timezoneNote: 'IST + 4h 30m to + 5h 30m',
    visaHint: 'Visitor visa (Subclass 600) applied online',
    keywords: ['australia', 'sydney', 'melbourne', 'brisbane', 'perth', 'syd', 'mel'],
  ),
  CountryTravelInfo(
    country: 'South Korea',
    currency: 'KRW (Won)',
    emergencyNumber: '112',
    timezoneNote: 'IST + 3h 30m',
    visaHint: 'Tourist visa required in advance',
    keywords: ['korea', 'south korea', 'seoul', 'busan', 'jeju', 'icn', 'gmp'],
  ),
  CountryTravelInfo(
    country: 'Turkey',
    currency: 'TRY (Lira)',
    emergencyNumber: '112',
    timezoneNote: 'IST − 2h 30m',
    visaHint: 'Sticker visa or e-Visa (if valid US/UK/Schengen visa)',
    keywords: ['turkey', 'turkiye', 'istanbul', 'cappadocia', 'antalya', 'ist', 'saw'],
  ),
  CountryTravelInfo(
    country: 'Qatar',
    currency: 'QAR (Riyal)',
    emergencyNumber: '999',
    timezoneNote: 'IST − 2h 30m',
    visaHint: 'Hayya / Visa on arrival with confirmed hotel booking',
    keywords: ['qatar', 'doha', 'doh'],
  ),
  CountryTravelInfo(
    country: 'Georgia',
    currency: 'GEL (Lari)',
    emergencyNumber: '112',
    timezoneNote: 'IST − 1h 30m',
    visaHint: 'e-Visa required; carry hotel, insurance & return ticket',
    keywords: ['georgia', 'tbilisi', 'batumi', 'tbs'],
  ),
];

/// Looks up offline travel info for the first matching stop or trip name.
CountryTravelInfo? detectCountryInfo(List<String> places) {
  for (final raw in places) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty) continue;
    for (final info in _intlDirectory) {
      for (final kw in info.keywords) {
        if (norm == kw || norm.contains(kw)) return info;
      }
    }
  }
  return null;
}

/// Station / airport code & alias map so tickets like `NDLS → YNRK` or
/// `BPL → DEL` or `DXB → HND` match structured city stops automatically.
const _placeAliases = <String, List<String>>{
  // Major Indian stations & airports
  'delhi': ['ndls', 'nzm', 'dli', 'dec', 'dee', 'anvt', 'del', 'new delhi', 'hazrat nizamuddin', 'indira gandhi'],
  'bhopal': ['bpl', 'rkmp', 'hbj', 'bho', 'rani kamalapati', 'rani kamlapati', 'habibganj'],
  'rishikesh': ['ynrk', 'rksh', 'yog nagari'],
  'haridwar': ['hw'],
  'dehradun': ['ddn', 'ded', 'jolly grant'],
  'mumbai': ['bom', 'csmt', 'bct', 'mmct', 'ltt', 'bdts', 'dr', 'kyn', 'chhatrapati'],
  'pune': ['pnq', 'pune jn'],
  'bengaluru': ['blr', 'sbc', 'ypr', 'smvb', 'kjm', 'bangalore', 'kempegowda'],
  'bangalore': ['blr', 'sbc', 'ypr', 'smvb', 'kjm', 'bengaluru'],
  'hyderabad': ['hyd', 'sc', 'hyb', 'kcg', 'secunderabad', 'rajiv gandhi'],
  'chennai': ['maa', 'mas', 'ms', 'tbm', 'madras'],
  'kolkata': ['ccu', 'hwh', 'sdah', 'koaa', 'howrah', 'sealdah', 'calcutta'],
  'goa': ['goi', 'gox', 'mao', 'thvm', 'krmi', 'dabolim', 'mopa', 'madgaon', 'panaji'],
  'jaipur': ['jai', 'jp'],
  'udaipur': ['udr', 'udz'],
  'jodhpur': ['jdh', 'ju'],
  'ahmedabad': ['amd', 'adi'],
  'lucknow': ['lko', 'lbn', 'lkn'],
  'varanasi': ['vns', 'bsb', 'bsbs', 'benaras', 'kashi'],
  'agra': ['agc', 'af', 'agr'],
  'gwalior': ['gwl'],
  'jhansi': ['vglj', 'jhs'],
  'indore': ['idr', 'indb'],
  'nagpur': ['nag', 'ngp'],
  'patna': ['pat', 'pnbe', 'ppt'],
  'chandigarh': ['ixc', 'cdg'],
  'amritsar': ['atq', 'asr'],
  'srinagar': ['sxr', 'sina'],
  'leh': ['ixl'],
  'kochi': ['cok', 'ers', 'ern', 'cochin', 'ernakulam'],
  'trivandrum': ['trv', 'tvc', 'thiruvananthapuram'],
  'thiruvananthapuram': ['trv', 'tvc', 'trivandrum'],
  'guwahati': ['gau', 'ghy'],
  'bagdogra': ['ixb', 'njp', 'siliguri', 'darjeeling'],
  'bhubaneswar': ['bbi', 'bbs'],
  'visakhapatnam': ['vtz', 'vskp', 'vizag'],
  'ranchi': ['ixr', 'rnc'],
  'raipur': ['rpr', 'r'],
  'surat': ['stv', 'st'],
  'vadodara': ['bdq', 'brc', 'baroda'],
  'jabalpur': ['jlr', 'jbp'],
  'kanpur': ['knu', 'cnb'],
  // International airports & city hubs
  'dubai': ['dxb', 'dwc'],
  'abu dhabi': ['auh'],
  'sharjah': ['shj'],
  'doha': ['doh'],
  'singapore': ['sin', 'changi'],
  'bangkok': ['bkk', 'dmk', 'suvarnabhumi', 'don mueang'],
  'phuket': ['hkt'],
  'chiang mai': ['cnx'],
  'kuala lumpur': ['kul', 'klia'],
  'bali': ['dps', 'ngurah rai', 'denpasar', 'ubud', 'kuta'],
  'jakarta': ['cgk', 'hlp'],
  'colombo': ['cmb'],
  'kathmandu': ['ktm'],
  'paro': ['pbh'],
  'male': ['mle', 'maldives'],
  'tokyo': ['hnd', 'nrt', 'haneda', 'narita'],
  'osaka': ['kix', 'itm', 'kansai'],
  'kyoto': ['kix', 'itm', 'osaka'],
  'seoul': ['icn', 'gmp', 'incheon', 'gimpo'],
  'hong kong': ['hkg'],
  'taipei': ['tpe'],
  'hanoi': ['han'],
  'ho chi minh': ['sgn', 'saigon'],
  'da nang': ['dad'],
  'london': ['lhr', 'lgw', 'stn', 'ltn', 'lcy', 'heathrow', 'gatwick'],
  'paris': ['cdg', 'ory', 'bva', 'charles de gaulle', 'orly'],
  'amsterdam': ['ams', 'schiphol'],
  'frankfurt': ['fra'],
  'munich': ['muc'],
  'zurich': ['zrh'],
  'geneva': ['gva'],
  'rome': ['fco', 'cia', 'fiumicino'],
  'milan': ['mxp', 'lin', 'bgy'],
  'madrid': ['mad'],
  'barcelona': ['bcn'],
  'istanbul': ['ist', 'saw'],
  'new york': ['jfk', 'ewr', 'lga', 'nyc'],
  'los angeles': ['lax'],
  'san francisco': ['sfo'],
  'chicago': ['ord', 'mdw'],
  'toronto': ['yyz', 'ytz'],
  'vancouver': ['yvr'],
  'sydney': ['syd'],
  'melbourne': ['mel'],
  'tbilisi': ['tbs'],
};

/// Returns true when [place] (from a ticket PDF, SMS, or hotel voucher) refers
/// to [city], handling exact names, substrings, and station/airport codes.
bool placeMatchesCity(String? place, String city) {
  if (place == null || place.trim().isEmpty || city.trim().isEmpty) {
    return false;
  }
  final p = place.trim().toLowerCase();
  final c = city.trim().toLowerCase();
  if (p == c) return true;

  // Tokenize place so 1–4 letter codes match cleanly without false substrings
  // (e.g. `DEL` matches `DEL` / `DEL - IGI`, not `"model"`, and `R` never
  // matches `"Paris"` or `"Agra"`).
  final pTokens = p
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .toSet();
  final cTokens = c
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .toSet();

  bool matchesBounded(String haystack, Set<String> hayTokens, String needle) {
    if (needle.isEmpty) return false;
    if (needle.length <= 4) return hayTokens.contains(needle);
    return RegExp('\\b${RegExp.escape(needle)}\\b').hasMatch(haystack);
  }

  if (matchesBounded(p, pTokens, c) || matchesBounded(c, cTokens, p)) {
    return true;
  }

  for (final entry in _placeAliases.entries) {
    final canonical = entry.key;
    final aliases = entry.value;
    final cityMatchesEntry =
        matchesBounded(c, cTokens, canonical) ||
        matchesBounded(canonical, {canonical}, c) ||
        aliases.any((a) => matchesBounded(c, cTokens, a));
    if (!cityMatchesEntry) continue;

    if (matchesBounded(p, pTokens, canonical)) return true;
    for (final alias in aliases) {
      if (matchesBounded(p, pTokens, alias)) return true;
    }
  }
  return false;
}
