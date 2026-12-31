import 'trip_itinerary.dart';

/// Auto-infers Domestic (India) vs International from a destination name
/// locally & offline — so entering "Delhi" skips asking Domestic/International
/// entirely, while unknown names return `null` so the app can ask gently.
TripScope? inferScopeFromPlace(String raw) {
  final q = raw.trim().toLowerCase();
  if (q.isEmpty) return null;

  const indiaHints = <String>{
    'india',
    'delhi',
    'new delhi',
    'ncr',
    'noida',
    'gurgaon',
    'gurugram',
    'mumbai',
    'bombay',
    'pune',
    'bangalore',
    'bengaluru',
    'hyderabad',
    'chennai',
    'kolkata',
    'bhopal',
    'indore',
    'jaipur',
    'udaipur',
    'jodhpur',
    'jaisalmer',
    'goa',
    'panaji',
    'calangute',
    'baga',
    'agra',
    'varanasi',
    'banaras',
    'ayodhya',
    'lucknow',
    'kanpur',
    'ahmedabad',
    'surat',
    'vadodara',
    'rajkot',
    'kochi',
    'cochin',
    'trivandrum',
    'thiruvananthapuram',
    'munnar',
    'alleppey',
    'wayanad',
    'mysore',
    'mysuru',
    'coorg',
    'ooty',
    'kodaikanal',
    'pondicherry',
    'puducherry',
    'shimla',
    'manali',
    'dharamshala',
    'mcleodganj',
    'kasol',
    'rishikesh',
    'haridwar',
    'dehradun',
    'mussoorie',
    'nainital',
    'jim corbett',
    'kedarnath',
    'badrinath',
    'leh',
    'ladakh',
    'srinagar',
    'gulmarg',
    'kashmir',
    'amritsar',
    'chandigarh',
    'shillong',
    'guwahati',
    'gangtok',
    'darjeeling',
    'puri',
    'bhubaneswar',
    'tirupati',
    'madurai',
    'rameswaram',
    'kanyakumari',
    'hampi',
    'gokarna',
    'lonavala',
    'mahabaleshwar',
    'nashik',
    'nagpur',
    'shirdi',
    'ujjain',
    'omkareshwar',
    'khajuraho',
    'patna',
    'ranchi',
    'raipur',
    'vizag',
    'visakhapatnam',
    'vijayawada',
    'andaman',
    'port blair',
    'rajasthan',
    'kerala',
    'himachal',
    'uttarakhand',
    'gujarat',
    'maharashtra',
    'karnataka',
    'tamil nadu',
  };

  const intlHints = <String>{
    'dubai',
    'abu dhabi',
    'uae',
    'singapore',
    'bangkok',
    'thailand',
    'phuket',
    'krabi',
    'bali',
    'indonesia',
    'kuala lumpur',
    'malaysia',
    'vietnam',
    'hanoi',
    'da nang',
    'ho chi minh',
    'tokyo',
    'osaka',
    'kyoto',
    'japan',
    'seoul',
    'korea',
    'hong kong',
    'maldives',
    'sri lanka',
    'colombo',
    'nepal',
    'kathmandu',
    'pokhara',
    'bhutan',
    'thimphu',
    'paro',
    'london',
    'uk',
    'united kingdom',
    'scotland',
    'paris',
    'france',
    'switzerland',
    'zurich',
    'geneva',
    'interlaken',
    'italy',
    'rome',
    'venice',
    'milan',
    'spain',
    'barcelona',
    'madrid',
    'amsterdam',
    'netherlands',
    'germany',
    'berlin',
    'munich',
    'austria',
    'vienna',
    'prague',
    'greece',
    'santorini',
    'athens',
    'turkey',
    'istanbul',
    'cappadocia',
    'usa',
    'us',
    'new york',
    'san francisco',
    'los angeles',
    'chicago',
    'seattle',
    'boston',
    'miami',
    'canada',
    'toronto',
    'vancouver',
    'australia',
    'sydney',
    'melbourne',
    'new zealand',
    'auckland',
    'doha',
    'qatar',
    'oman',
    'muscat',
    'mauritius',
    'seychelles',
    'egypt',
    'cairo',
    'europe',
  };

  final tokens = q.split(RegExp(r'[,/\-–→]+')).map((s) => s.trim());
  for (final part in [q, ...tokens]) {
    if (intlHints.contains(part)) return TripScope.international;
    if (indiaHints.contains(part)) return TripScope.domestic;
  }
  for (final city in intlHints) {
    if (city.length >= 4 && RegExp('\\b${RegExp.escape(city)}\\b').hasMatch(q)) {
      return TripScope.international;
    }
  }
  for (final city in indiaHints) {
    if (city.length >= 4 && RegExp('\\b${RegExp.escape(city)}\\b').hasMatch(q)) {
      return TripScope.domestic;
    }
  }
  return null;
}

/// Lightly guesses trip purpose from natural user input (e.g.
/// `"Friend's wedding"` → `TripPurpose.wedding`).
TripPurpose? inferPurposeFromText(String raw) {
  final q = raw.trim().toLowerCase();
  if (q.isEmpty) return null;
  if (RegExp(r'\b(wedding|shaadi|sangeet|haldi|marriage|reception|baraat)\b')
      .hasMatch(q)) {
    return TripPurpose.wedding;
  }
  if (RegExp(r'\b(work|office|client|conference|summit|meeting|site|business|offsite)\b')
      .hasMatch(q)) {
    return TripPurpose.work;
  }
  if (RegExp(r'\b(hospital|doctor|medical|surgery|checkup|clinic|treatment|scan)\b')
      .hasMatch(q)) {
    return TripPurpose.medical;
  }
  if (RegExp(r'\b(temple|darshan|pilgrimage|yatra|mandir|dham|ashram|puja|church|mosque)\b')
      .hasMatch(q)) {
    return TripPurpose.pilgrimage;
  }
  if (RegExp(r'\b(family|home|parents|mom|dad|relatives|bhai|didi|diwali|holi|rakhi)\b')
      .hasMatch(q)) {
    return TripPurpose.family;
  }
  if (RegExp(r'\b(road\s*trip|drive|bike|ride|highway|car\s*trip)\b')
      .hasMatch(q)) {
    return TripPurpose.roadTrip;
  }
  if (RegExp(r'\b(concert|match|festival|event|show|expo|hackathon|farewell|party)\b')
      .hasMatch(q)) {
    return TripPurpose.event;
  }
  if (RegExp(r'\b(vacation|holiday|trip|tour|explore|beach|hills|trek)\b')
      .hasMatch(q)) {
    return TripPurpose.vacation;
  }
  return null;
}

/// Builds a warm, natural default trip title from purpose + city.
String defaultTripTitle({
  required String city,
  required TripPurpose purpose,
  String? customReason,
}) {
  final reason = (customReason ?? '').trim();
  if (reason.isNotEmpty) return reason;
  final c = city.trim();
  if (c.isEmpty) return 'New trip';
  return switch (purpose) {
    TripPurpose.wedding => '$c wedding',
    TripPurpose.work => '$c work trip',
    TripPurpose.medical => '$c medical visit',
    TripPurpose.pilgrimage => '$c yatra',
    TripPurpose.family => '$c family visit',
    TripPurpose.roadTrip => '$c road trip',
    TripPurpose.event => '$c event',
    TripPurpose.vacation || TripPurpose.custom => c,
  };
}
