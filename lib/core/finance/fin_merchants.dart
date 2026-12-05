/// Merchant names and categories, decided on the device with fixed rules.
/// The user's own corrections (stored per merchant key) always win over
/// these guesses.
library;

/// Spending categories, in the order lists show them.
abstract final class FinCategory {
  static const food = 'Food & Dining';
  static const groceries = 'Groceries';
  static const shopping = 'Shopping';
  static const transport = 'Transportation';
  static const fuel = 'Fuel';
  static const bills = 'Bills & Utilities';
  static const rent = 'Rent & Housing';
  static const health = 'Health & Fitness';
  static const entertainment = 'Entertainment';
  static const travel = 'Travel';
  static const education = 'Education';
  static const subscriptions = 'Subscriptions';
  static const personalCare = 'Personal Care';
  static const investments = 'Investments';
  static const transfers = 'Transfers';

  /// Money sent to a person (a friend, a shared bill): real spending,
  /// unlike [transfers], which is money moved between your own accounts.
  static const people = 'People';
  static const cash = 'Cash Withdrawals';
  static const income = 'Income';
  static const refunds = 'Refunds';
  static const other = 'Other';

  static const all = [
    food,
    groceries,
    shopping,
    transport,
    fuel,
    bills,
    rent,
    health,
    entertainment,
    travel,
    education,
    subscriptions,
    personalCare,
    people,
    investments,
    transfers,
    cash,
    income,
    refunds,
    other,
  ];

  /// Categories from the older Money screen, mapped onto these.
  static String fromLegacy(String old) {
    final l = old.trim().toLowerCase();
    if (l.isEmpty) return other;
    for (final c in all) {
      if (c.toLowerCase() == l) return c;
    }
    return switch (l) {
      'food & groceries' || 'food' => food,
      'transport' => transport,
      'bills & subscriptions' || 'bills' => bills,
      'health' => health,
      'savings' => investments,
      _ => old,
    };
  }
}

/// A known merchant: its display name and category.
class KnownMerchant {
  const KnownMerchant(this.name, this.category);
  final String name, category;
}

/// Keyword → merchant. Matched against the merchant key (lower case,
/// letters and digits only), longest keyword first.
const _known = <String, KnownMerchant>{
  'swiggy': KnownMerchant('Swiggy', FinCategory.food),
  'zomato': KnownMerchant('Zomato', FinCategory.food),
  'dominos': KnownMerchant('Domino’s', FinCategory.food),
  'mcdonald': KnownMerchant('McDonald’s', FinCategory.food),
  'starbucks': KnownMerchant('Starbucks', FinCategory.food),
  'kfc': KnownMerchant('KFC', FinCategory.food),
  'eatclub': KnownMerchant('EatClub', FinCategory.food),
  'blinkit': KnownMerchant('Blinkit', FinCategory.groceries),
  'zepto': KnownMerchant('Zepto', FinCategory.groceries),
  'bigbasket': KnownMerchant('BigBasket', FinCategory.groceries),
  'instamart': KnownMerchant('Swiggy Instamart', FinCategory.groceries),
  'dmart': KnownMerchant('DMart', FinCategory.groceries),
  'jiomart': KnownMerchant('JioMart', FinCategory.groceries),
  'amazonpay': KnownMerchant('Amazon', FinCategory.shopping),
  'amazon': KnownMerchant('Amazon', FinCategory.shopping),
  'flipkart': KnownMerchant('Flipkart', FinCategory.shopping),
  'myntra': KnownMerchant('Myntra', FinCategory.shopping),
  'ajio': KnownMerchant('AJIO', FinCategory.shopping),
  'meesho': KnownMerchant('Meesho', FinCategory.shopping),
  'nykaa': KnownMerchant('Nykaa', FinCategory.personalCare),
  'urbancompany': KnownMerchant('Urban Company', FinCategory.personalCare),
  'uber': KnownMerchant('Uber', FinCategory.transport),
  'olacabs': KnownMerchant('Ola', FinCategory.transport),
  'rapido': KnownMerchant('Rapido', FinCategory.transport),
  'metro': KnownMerchant('Metro', FinCategory.transport),
  'fastag': KnownMerchant('FASTag', FinCategory.transport),
  'hpcl': KnownMerchant('HP Petrol', FinCategory.fuel),
  'bpcl': KnownMerchant('Bharat Petroleum', FinCategory.fuel),
  'iocl': KnownMerchant('Indian Oil', FinCategory.fuel),
  'indianoil': KnownMerchant('Indian Oil', FinCategory.fuel),
  'shellindia': KnownMerchant('Shell', FinCategory.fuel),
  'airtel': KnownMerchant('Airtel', FinCategory.bills),
  'jio': KnownMerchant('Jio', FinCategory.bills),
  'vodafone': KnownMerchant('Vi', FinCategory.bills),
  'bescom': KnownMerchant('BESCOM', FinCategory.bills),
  'tatapower': KnownMerchant('Tata Power', FinCategory.bills),
  'adanielectricity': KnownMerchant('Adani Electricity', FinCategory.bills),
  'bsesrajdhani': KnownMerchant('BSES', FinCategory.bills),
  'mahanagargas': KnownMerchant('Mahanagar Gas', FinCategory.bills),
  'actfibernet': KnownMerchant('ACT Fibernet', FinCategory.bills),
  'nobroker': KnownMerchant('NoBroker', FinCategory.rent),
  'apollo': KnownMerchant('Apollo', FinCategory.health),
  'pharmeasy': KnownMerchant('PharmEasy', FinCategory.health),
  'tata1mg': KnownMerchant('Tata 1mg', FinCategory.health),
  'practo': KnownMerchant('Practo', FinCategory.health),
  'cultfit': KnownMerchant('cult.fit', FinCategory.health),
  'bookmyshow': KnownMerchant('BookMyShow', FinCategory.entertainment),
  'pvr': KnownMerchant('PVR', FinCategory.entertainment),
  'netflix': KnownMerchant('Netflix', FinCategory.subscriptions),
  'spotify': KnownMerchant('Spotify', FinCategory.subscriptions),
  'hotstar': KnownMerchant('Disney+ Hotstar', FinCategory.subscriptions),
  'primevideo': KnownMerchant('Prime Video', FinCategory.subscriptions),
  'youtubepremium': KnownMerchant('YouTube Premium', FinCategory.subscriptions),
  'googleplay': KnownMerchant('Google Play', FinCategory.subscriptions),
  'applecom': KnownMerchant('Apple', FinCategory.subscriptions),
  'irctc': KnownMerchant('IRCTC', FinCategory.travel),
  'makemytrip': KnownMerchant('MakeMyTrip', FinCategory.travel),
  'goibibo': KnownMerchant('Goibibo', FinCategory.travel),
  'indigo': KnownMerchant('IndiGo', FinCategory.travel),
  'airindia': KnownMerchant('Air India', FinCategory.travel),
  'oyo': KnownMerchant('OYO', FinCategory.travel),
  'redbus': KnownMerchant('redBus', FinCategory.travel),
  'udemy': KnownMerchant('Udemy', FinCategory.education),
  'coursera': KnownMerchant('Coursera', FinCategory.education),
  'byjus': KnownMerchant('BYJU’S', FinCategory.education),
  'zerodha': KnownMerchant('Zerodha', FinCategory.investments),
  'groww': KnownMerchant('Groww', FinCategory.investments),
};

final _knownKeys = _known.keys.toList()
  ..sort((a, b) => b.length.compareTo(a.length));

/// Words payment processors add around a merchant's name.
final _processorNoise = RegExp(
  r'\b(payu|razorpay|rzp|paytm|bharatpe|phonepe|gpay|pinelabs|cashfree|ccavenue|billdesk|india|pvt|ltd|private|limited|technologies|services|online|com|www|in)\b',
);

/// A stable key for a merchant: "AMAZON PAY INDIA", "amazonpay@apl" and
/// "Amazon Pay" all become the same key; a UPI handle keeps only the part
/// before "@".
String merchantKey(String raw) {
  var s = raw.toLowerCase().trim();
  final at = s.indexOf('@');
  if (at > 0) s = s.substring(0, at);
  s = s.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  for (final k in _knownKeys) {
    if (s.replaceAll(' ', '').contains(k)) return k;
  }
  s = s.replaceAll(_processorNoise, ' ').replaceAll(RegExp(r'\d+'), ' ');
  return s.replaceAll(RegExp(r'\s+'), '');
}

/// A UPI handle that looks like a person ("rahul.s@okaxis",
/// "9876543210@ybl"), not a business.
bool looksLikePerson(String raw) {
  final l = raw.toLowerCase();
  if (!l.contains('@')) return false;
  if (looksLikeQr(raw)) return false;
  if (_known.keys.any(
    (k) => l.replaceAll(RegExp(r'[^a-z0-9]'), '').contains(k),
  )) {
    return false;
  }
  return RegExp(
    r'@(ok(axis|hdfcbank|icici|sbi)|ybl|ibl|axl|paytm|apl|upi|oksbi)$',
  ).hasMatch(l);
}

/// A shop's QR code or a payment-gateway id rather than a name
/// ("paytmqr2810050501ab@paytm", "q123456789@ybl", "bharatpe.90012@icici").
bool looksLikeQr(String raw) {
  final l = raw.toLowerCase();
  final at = l.indexOf('@');
  final local = at > 0 ? l.substring(0, at) : l;
  return RegExp(r'qr|bharatpe|^q\d|^pos|\d{6,}').hasMatch(local) &&
      !_known.keys.any(
        (k) => local.replaceAll(RegExp(r'[^a-z0-9]'), '').contains(k),
      );
}

/// A readable name: the known brand, or the raw text in title case.
/// All-capitals names ("THE CHAI ROOM") read as "The Chai Room"; short
/// capitals inside mixed text (HP, KFC) stay.
String merchantName(String raw) {
  final known = _known[merchantKey(raw)];
  if (known != null) return known.name;
  if (raw.contains('@') && looksLikeQr(raw)) return 'QR payment';
  var s = raw.trim();
  final at = s.indexOf('@');
  if (at > 0) s = s.substring(0, at).replaceAll(RegExp(r'[._]'), ' ');
  // Company suffixes say nothing: "ACME TECH PVT LTD" is Acme Tech.
  final noise = RegExp(
    r'^(pvt|ltd|private|limited|llp|inc|co)\.?$',
    caseSensitive: false,
  );
  final allCaps = s == s.toUpperCase();
  return s
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !noise.hasMatch(w))
      .map(
        (w) => !allCaps && w.length <= 3 && w.toUpperCase() == w
            ? w
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
      )
      .join(' ');
}

/// The category a merchant suggests, or null when unknown.
String? merchantCategory(String raw) {
  final known = _known[merchantKey(raw)]?.category;
  if (known != null) return known;
  return _byWords(raw.toLowerCase());
}

/// Everyday words that say what a payment was for.
String? _byWords(String l) {
  for (final (re, cat) in _words) {
    if (re.hasMatch(l)) return cat;
  }
  return null;
}

final _words = <(RegExp, String)>[
  (
    RegExp(r'\b(rent|landlord|house ?owner|pg|hostel|society|maintenance)\b'),
    FinCategory.rent,
  ),
  (
    RegExp(
      r'\b(tea|chai|coffee|cafe|lunch|dinner|breakfast|snack|restaurant|food|pizza|biryani|dhaba|bakery)\b',
    ),
    FinCategory.food,
  ),
  (
    RegExp(
      r'\b(grocery|groceries|vegetables?|fruits?|kirana|milk|supermarket|mart)\b',
    ),
    FinCategory.groceries,
  ),
  (RegExp(r'\b(petrol|diesel|fuel|cng)\b'), FinCategory.fuel),
  (
    RegExp(r'\b(cab|taxi|auto|metro|bus|train|parking|toll)\b'),
    FinCategory.transport,
  ),
  (
    RegExp(
      r'\b(electricity|water bill|gas bill|recharge|broadband|wifi|internet|mobile bill|dth)\b',
    ),
    FinCategory.bills,
  ),
  (
    RegExp(
      r'\b(doctor|hospital|clinic|medicine|pharmacy|chemist|gym|lab test)\b',
    ),
    FinCategory.health,
  ),
  (
    RegExp(r'\b(movie|cinema|concert|game|outing)\b'),
    FinCategory.entertainment,
  ),
  (RegExp(r'\b(flight|hotel|trip|holiday|travel)\b'), FinCategory.travel),
  (
    RegExp(r'\b(course|book|books|tuition|school|college|exam|fees?)\b'),
    FinCategory.education,
  ),
  (RegExp(r'\b(salon|haircut|spa|parlour|parlor)\b'), FinCategory.personalCare),
  (RegExp(r'\b(clothes|shoes|shopping|gift)\b'), FinCategory.shopping),
];

/// The best guess for what a payment described in [text] was for:
/// a known brand, everyday words, else [FinCategory.other].
String guessCategory(String text) {
  if (text.trim().isEmpty) return FinCategory.other;
  return merchantCategory(text) ??
      _byWords(text.toLowerCase()) ??
      FinCategory.other;
}
