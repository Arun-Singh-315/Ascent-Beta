/// What someone asked for in one line: "Goa with Neha next Friday for 4 days".
class TripAsk {
  const TripAsk({
    required this.place,
    this.from,
    this.start,
    this.days,
    this.people = const [],
    this.alone = false,
  });

  /// The words left once days and people are taken out.
  final String place;

  /// Where they said they start: "Goa from Pune".
  final String? from;
  final DateTime? start;
  final int? days;
  final List<String> people;
  final bool alone;
}

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];
const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const _month =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _day =
    r'(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues?|wed|thurs?|fri|sat|sun)';
const _numbers = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'a': 1,
};

/// Reads [text] on the phone, with no network. Anything it can't place stays
/// in [TripAsk.place], so nothing typed is silently dropped.
TripAsk parseTripAsk(String text, DateTime now) {
  var t = ' ${text.trim().replaceAll(RegExp(r'\s+'), ' ')} ';
  final today = DateTime(now.year, now.month, now.day);
  DateTime plus(int n) => DateTime(today.year, today.month, today.day + n);
  DateTime? start;
  int? days;
  var weekend = false;
  RegExp r(String p) => RegExp(p, caseSensitive: false);

  /// Takes the first match of [p] out of the line.
  RegExpMatch? take(String p) {
    final m = r(p).firstMatch(t);
    if (m != null) t = '${t.substring(0, m.start)} ${t.substring(m.end)}';
    return m;
  }

  int monthOf(String w) => _months.indexOf(w.toLowerCase().substring(0, 3)) + 1;

  /// The next time this day and month comes round.
  DateTime? date(int d, int m) {
    var x = DateTime(today.year, m, d);
    if (x.month != m) return null;
    if (x.isBefore(today)) x = DateTime(today.year + 1, m, d);
    return x.month == m ? x : null;
  }

  void span(DateTime? a, DateTime? b) {
    if (a == null) return;
    start = a;
    if (b == null) return;
    // "28 dec to 2 jan" runs into the next year.
    final end = b.isBefore(a) ? DateTime(b.year + 1, b.month, b.day) : b;
    final n = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
    if (n >= 0 && n < 60) days = n + 1;
  }

  const on = r'\b(?:on |from |between )?(?:the )?';
  const to = r'\s*(?:to|till|until|and|-|–)\s*(?:the )?';
  const th = r'(?:st|nd|rd|th)?';
  if (take(
        '$on(\\d{1,2})$th (?:of )?$_month$to(\\d{1,2})$th (?:of )?$_month\\b',
      )
      case final m?) {
    span(
      date(int.parse(m[1]!), monthOf(m[2]!)),
      date(int.parse(m[3]!), monthOf(m[4]!)),
    );
  } else if (take('$on(\\d{1,2})$th$to(\\d{1,2})$th (?:of )?$_month\\b')
      case final m?) {
    span(
      date(int.parse(m[1]!), monthOf(m[3]!)),
      date(int.parse(m[2]!), monthOf(m[3]!)),
    );
  } else if (take('$on$_month (\\d{1,2})$th$to(\\d{1,2})$th\\b')
      case final m?) {
    span(
      date(int.parse(m[2]!), monthOf(m[1]!)),
      date(int.parse(m[3]!), monthOf(m[1]!)),
    );
  } else if (take('$on(\\d{1,2})$th (?:of )?$_month\\b') case final m?) {
    start = date(int.parse(m[1]!), monthOf(m[2]!));
  } else if (take('$on$_month (\\d{1,2})$th\\b') case final m?) {
    start = date(int.parse(m[2]!), monthOf(m[1]!));
  } else if (take(r'\b(this|next|the|coming) (?:long )?weekend\b')
      case final m?) {
    final sat = (6 - today.weekday + 7) % 7;
    final sunday = today.weekday == 7;
    var n = sunday ? 6 : sat;
    if (m[1]!.toLowerCase() == 'next' && !sunday) n += 7;
    start = plus(n);
    weekend = true;
  } else if (take(r'\bday after tomorrow\b') != null) {
    start = plus(2);
  } else if (take(r'\b(?:tomorrow|tmrw|tmr)\b') != null) {
    start = plus(1);
  } else if (take(r'\b(?:today|tonight|now)\b') != null) {
    start = today;
  } else if (take(r'\bnext week\b') != null) {
    start = plus(8 - today.weekday);
  } else if (take(r'\bnext month\b') != null) {
    start = _firstSaturday(DateTime(today.year, today.month + 1), today);
  } else if (take('\\b(?:(next|this|on|coming) )$_day\\b') case final m?) {
    start = plus(_until(m[2]!, today, next: m[1]!.toLowerCase() == 'next'));
  } else if (take(
        r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
      )
      case final m?) {
    start = plus(_until(m[1]!, today, next: false));
  } else if (take('\\b(?:in|during|this|next) (?:early |late )?$_month\\b')
      case final m?) {
    var first = DateTime(today.year, monthOf(m[1]!));
    if (first.month < today.month) {
      first = DateTime(today.year + 1, first.month);
    }
    start = _firstSaturday(first, today);
  }

  if (take(
        r'\b(?:for )?(?:a )?(\d{1,2}|one|two|three|four|five|six|seven|a)[ -](day|night|week)s?\b(?: trip)?',
      )
      case final m?) {
    final n = int.tryParse(m[1]!) ?? _numbers[m[1]!.toLowerCase()] ?? 1;
    final got = switch (m[2]!.toLowerCase()) {
      'night' => n + 1,
      'week' => n * 7,
      _ => n,
    };
    if (got > 0 && got <= 45) days ??= got;
  }
  if (weekend) {
    days ??= 2;
    // Three days around a weekend start on the Friday.
    if (days == 3 && start!.isAfter(today)) {
      start = DateTime(start!.year, start!.month, start!.day - 1);
    }
  }

  final people = <String>[];
  final alone = take(r'\b(?:alone|solo|by myself|on my own)\b') != null;
  if (take(
        r'\bwith ((?:my |the )?[\p{L}][\p{L} ,&]*?)(?= (?:to|for|in|on|from|at|near|by)\b| *$)'
            .replaceAll(r'\p{L}', 'A-Za-zऀ-ॿ'),
      )
      case final m?) {
    for (final w in m[1]!.split(RegExp(r',|&|\band\b', caseSensitive: false))) {
      final n = w.trim();
      // "my friends" says nothing about who.
      if (n.isEmpty ||
          r(
            r'^(?:my |the )?(?:friends?|family|group|team|colleagues|cousins|everyone|all|people|kids|parents|wife|husband)$',
          ).hasMatch(n) ||
          // "with free afternoons", "with lots of temples".
          r(
            r'\b(free|slow|lots?|some|more|less|no|full|easy|afternoons?|mornings?|evenings?|days?|nights?|time|views?|food|budget|temples?|beach(?:es)?|forts?|falls|waterfalls?|snow|rooms?|car|bike|dog|luggage)\b',
          ).hasMatch(n)) {
        continue;
      }
      final name = n.replaceFirst(r(r'^(?:my|the) '), '');
      people.add('${name[0].toUpperCase()}${name.substring(1)}');
    }
  }

  // "from Jabalpur", with the dates already taken out of the line.
  var from = take(
    r'\bfrom ([A-Za-zऀ-ॿ][A-Za-zऀ-ॿ .]*?)(?= (?:to|for|in|on|with|at|by)\b|,| *$)',
  )?[1]?.trim();
  if (from != null &&
      r(r'^(?:my |the )?(?:home|here|house|my place|office)$').hasMatch(from)) {
    from = null;
  }

  final place = t
      .replaceFirst(
        r(
          r"^\s*(?:hey |hi |please )*(?:(?:i |we |i'd |we'd |let'?s |lets )?(?:want to |wanna |would like to |like to |are |am |'m )?(?:plan(?:ning)?|go(?:ing)?|travel(?:ling|ing)?|take|visit(?:ing)?|make|book|trip)\b\s*)+(?:me |us |for )?(?:a |an |my |our )?(?:short |quick |weekend |long |family )*(?:trip |holiday |vacation |visit |tour )?(?:to |for |at |in )?(?:the )?",
        ),
        '',
      )
      .replaceFirst(
        r(
          r'^\s*(?:(?:a |my |our )?(?:short |quick |weekend |long |family )*(?:trip|holiday|vacation|visit|tour) to|to|visit)\s+',
        ),
        '',
      )
      .replaceAll(r(r'\s+(?:trip|tour|holiday|vacation|plan)\s*$'), ' ')
      .replaceAll(r(r'\s+(?:on|for|from|in|at|with|and|to)\s*$'), ' ')
      .replaceAll(RegExp(r'[,.!?]+\s*$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return TripAsk(
    place: place,
    from: from,
    start: start,
    days: days,
    people: people,
    alone: alone,
  );
}

/// "friday" is the next one; "next friday" skips the one in this week.
int _until(String word, DateTime today, {required bool next}) {
  final want = _weekdays.indexOf(word.toLowerCase().substring(0, 3)) + 1;
  var n = (want - today.weekday + 7) % 7;
  if (next && (n == 0 || want > today.weekday)) n += 7;
  return n;
}

DateTime _firstSaturday(DateTime month, DateTime today) {
  var d = month.isBefore(today) ? today : month;
  while (d.weekday != 6) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return d;
}
