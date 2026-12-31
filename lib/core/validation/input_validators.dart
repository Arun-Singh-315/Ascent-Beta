/// Shared, pure, offline input validators used across Travel, Money, Care,
/// Nourish, Settings, and core services so empty, junk, negative, or absurd
/// values are rejected consistently with clear inline messages.
library;

const _kJunkWords = <String>{
  'test',
  'testing',
  'tester',
  'tests',
  'temp',
  'tmp',
  'sample',
  'demo',
  'dummy',
  'placeholder',
  'asdf',
  'asdfg',
  'asdfgh',
  'qwerty',
  'qwert',
  'zxcv',
  'abc',
  'abcd',
  'abcde',
  'xyz',
  'foo',
  'bar',
  'baz',
  'na',
  'n/a',
  'nil',
  'null',
  'none',
  'idk',
  'blah',
  'bla',
  'whatever',
  'something',
  'anything',
  'random',
  'lol',
  'lmao',
  'haha',
  'xxx',
  'zzz',
  'aaa',
  'bbb',
};

final _kHasLetterRe = RegExp(r'[A-Za-z\u00C0-\u024F\u0900-\u097F]');
final _kRepeatedCharRe = RegExp(r'^(.)\1{2,}$');
final _kUpiRe = RegExp(r'^[a-zA-Z0-9._-]{2,256}@[a-zA-Z]{2,64}$');
final _kMoneyCleanRe = RegExp(r'[₹$€£¥,\s]');

/// Returns true for obvious placeholder/test/repeated-character junk inputs.
bool isJunkText(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.isEmpty) return true;
  if (!_kHasLetterRe.hasMatch(s)) return true;
  final compact = s.replaceAll(RegExp(r'\s+'), '');
  if (_kRepeatedCharRe.hasMatch(compact)) return true;
  final words = s.split(RegExp(r'[\s\-_.,]+')).where((w) => w.isNotEmpty);
  if (words.isNotEmpty && words.every(_kJunkWords.contains)) return true;
  return false;
}

/// Validates a city / destination / venue name (e.g. `"Jaipur"`, `"New Delhi"`).
String? validatePlaceName(
  String raw, {
  String field = 'Destination',
  int minLen = 2,
  int maxLen = 80,
}) {
  final s = raw.trim();
  if (s.isEmpty) return 'Enter a $field.';
  if (s.length < minLen) return '$field must be at least $minLen characters.';
  if (s.length > maxLen) return '$field must be $maxLen characters or fewer.';
  if (isJunkText(s)) {
    return 'Enter a real ${field.toLowerCase()} (avoid placeholders like "$s").';
  }
  return null;
}

/// Validates a person's name (crew member, profile, contact).
String? validateHumanName(
  String raw, {
  String field = 'Name',
  int minLen = 2,
  int maxLen = 50,
}) {
  final s = raw.trim();
  if (s.isEmpty) return 'Enter a ${field.toLowerCase()}.';
  if (s.length < minLen) return '$field must be at least $minLen characters.';
  if (s.length > maxLen) return '$field must be $maxLen characters or fewer.';
  if (isJunkText(s)) return 'Enter a real ${field.toLowerCase()}.';
  return null;
}

/// Validates a general user-authored title (trip item, checklist, stop, habit).
String? validateTitle(
  String raw, {
  String field = 'Title',
  int minLen = 2,
  int maxLen = 120,
  bool blockJunk = true,
}) {
  final s = raw.trim();
  if (s.isEmpty) return 'Enter a ${field.toLowerCase()}.';
  if (s.length < minLen) return '$field must be at least $minLen characters.';
  if (s.length > maxLen) return '$field must be $maxLen characters or fewer.';
  if (blockJunk && isJunkText(s)) {
    return 'Enter a meaningful ${field.toLowerCase()}.';
  }
  return null;
}

/// Parses a cleaned numeric money string (strips currency symbols, commas, spaces).
double? parseMoneyInput(String raw) {
  final cleaned = raw.replaceAll(_kMoneyCleanRe, '');
  if (cleaned.isEmpty) return null;
  final v = double.tryParse(cleaned);
  if (v == null || !v.isFinite) return null;
  return v;
}

/// Validates a currency amount with finite min/max & optional decimal precision.
String? validateAmount(
  String raw, {
  String field = 'Amount',
  double min = 0.01,
  double max = 100000000,
  bool required = true,
  int maxDecimals = 2,
}) {
  final cleaned = raw.replaceAll(_kMoneyCleanRe, '');
  if (cleaned.isEmpty) {
    return required ? 'Enter a valid ${field.toLowerCase()}.' : null;
  }
  final v = double.tryParse(cleaned);
  if (v == null || !v.isFinite) {
    return 'Enter a valid number for ${field.toLowerCase()}.';
  }
  if (v < min) {
    return min >= 1
        ? '$field must be at least ${min.toStringAsFixed(0)}.'
        : '$field must be greater than 0.';
  }
  if (v > max) {
    return '$field cannot exceed ${max.toStringAsFixed(0)}.';
  }
  final dot = cleaned.indexOf('.');
  if (dot != -1 && cleaned.length - dot - 1 > maxDecimals) {
    return '$field can have at most $maxDecimals decimal places.';
  }
  return null;
}

/// Validates a whole integer (e.g. medicine stock, days, passengers).
String? validateWholeNumber(
  String raw, {
  String field = 'Value',
  int min = 0,
  int max = 10000,
  bool required = false,
}) {
  final s = raw.trim();
  if (s.isEmpty) {
    return required ? 'Enter a whole number for ${field.toLowerCase()}.' : null;
  }
  final n = int.tryParse(s);
  if (n == null) return '$field must be a whole number.';
  if (n < min) return '$field cannot be less than $min.';
  if (n > max) return '$field cannot exceed $max.';
  return null;
}

/// Validates a calendar date range (`end >= start`, sane max length).
String? validateDateRange(DateTime? start, DateTime? end, {int maxDays = 366}) {
  if (start == null || end == null) return null;
  final s = DateTime.utc(start.year, start.month, start.day);
  final e = DateTime.utc(end.year, end.month, end.day);
  if (e.isBefore(s)) return 'End date cannot be before start date.';
  if (e.difference(s).inDays > maxDays) {
    return 'Trip duration cannot exceed $maxDays days.';
  }
  return null;
}

/// Validates a UPI VPA (`name@bank`).
String? validateUpiId(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return 'Enter a UPI ID (e.g. name@bank).';
  if (!_kUpiRe.hasMatch(s)) return 'UPI ID should look like name@bank.';
  return null;
}

/// Checks case-insensitive uniqueness against [existing] labels.
String? validateUniqueName(
  String raw,
  Iterable<String> existing, {
  String field = 'Name',
  String? allowSameAs,
}) {
  final key = raw.trim().toLowerCase();
  if (allowSameAs != null && key == allowSameAs.trim().toLowerCase()) {
    return null;
  }
  for (final e in existing) {
    if (e.trim().toLowerCase() == key) {
      return '"${raw.trim()}" already exists.';
    }
  }
  return null;
}

/// Rejects trivially weak 4-digit PINs (`0000`, `1111`, `1234`, `4321`).
String? validateMasterPin(String pin) {
  final s = pin.trim();
  if (s.length != 4 || int.tryParse(s) == null) {
    return 'PIN must be 4 digits.';
  }
  const weak = {
    '0000',
    '1111',
    '2222',
    '3333',
    '4444',
    '5555',
    '6666',
    '7777',
    '8888',
    '9999',
    '1234',
    '4321',
    '0123',
    '2580',
  };
  if (weak.contains(s)) {
    return 'Choose a stronger PIN (avoid repeated or sequential digits).';
  }
  return null;
}
