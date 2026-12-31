/// One candidate row extracted offline from a pasted WhatsApp message,
/// travel agent email, or plain-text itinerary.
class ParsedItineraryItem {
  const ParsedItineraryItem({
    required this.title,
    this.at,
    this.timed = false,
    this.venue,
    this.selected = true,
    this.isDuplicate = false,
  });

  final String title;
  final DateTime? at;
  final bool timed;
  final String? venue;
  final bool selected;
  final bool isDuplicate;

  ParsedItineraryItem copyWith({
    String? title,
    DateTime? Function()? at,
    bool? timed,
    String? Function()? venue,
    bool? selected,
  }) => ParsedItineraryItem(
    title: title ?? this.title,
    at: at == null ? this.at : at(),
    timed: timed ?? this.timed,
    venue: venue == null ? this.venue : venue(),
    selected: selected ?? this.selected,
    isDuplicate: isDuplicate,
  );
}

const _months = <String, int>{
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

final _waPrefix = RegExp(
  r'^\[?\d{1,2}[/\-.]\d{1,2}(?:[/\-.]\d{2,4})?,?\s+\d{1,2}:\d{2}(?::\d{2})?\s*(?:am|pm)?\]?\s*[-–]?\s*[^:]{1,40}:\s*',
  caseSensitive: false,
);
final _bulletPrefix = RegExp(r'^(?:[-*•·▪▸►→]|\d+[.)])\s*');
final _dayNumHeader = RegExp(r'^day\s*(\d{1,2})\b', caseSensitive: false);
final _explicitDateHeader = RegExp(
  r'\b(\d{1,2})\s*(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\b',
  caseSensitive: false,
);
final _timeLead = RegExp(
  r'^(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?\s*(?:[-–—:]\s*|\s+)',
  caseSensitive: false,
);
final _venueCue = RegExp(r'\s+(?:at|@)\s+([^,;|\n]{2,60})$', caseSensitive: false);

String _normKey(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

/// Parses messy WhatsApp / Notes / agent itineraries strictly offline.
/// - Strips WhatsApp timestamps/senders (`[18/12, 9:10 am] Alex:`).
/// - Tracks `Day 1`, `Day 2`, and `18 Dec` headers aligned to [tripStart].
/// - Extracts leading times (`11:00 AM`, `5pm`, `18:30`) and `at / @` venues.
/// - Flags duplicates against [existingTitles] (unselected by default so
///   re-pasting appends only new items!).
List<ParsedItineraryItem> parseItineraryText(
  String raw, {
  DateTime? tripStart,
  Iterable<String> existingTitles = const [],
}) {
  final existing = {
    for (final t in existingTitles)
      if (_normKey(t).isNotEmpty) _normKey(t),
  };
  final seen = <String>{};
  final baseDay = tripStart == null
      ? DateTime.now()
      : DateTime(tripStart.year, tripStart.month, tripStart.day);
  DateTime? activeDay = tripStart == null ? null : baseDay;

  final out = <ParsedItineraryItem>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    var line = rawLine.trim();
    if (line.isEmpty) continue;
    line = line.replaceFirst(_waPrefix, '').trim();
    if (line.isEmpty) continue;

    // Check Day / Date headers first.
    final dm = _dayNumHeader.firstMatch(line);
    final em = _explicitDateHeader.firstMatch(line);
    if (dm != null || (em != null && line.length <= 32)) {
      if (em != null) {
        final day = int.tryParse(em.group(1)!);
        final mo = _months[em.group(2)!.toLowerCase()];
        if (day != null && mo != null && day >= 1 && day <= 31) {
          activeDay = DateTime(baseDay.year, mo, day);
        }
      } else if (dm != null) {
        final dayIdx = int.tryParse(dm.group(1)!) ?? 1;
        activeDay = baseDay.add(Duration(days: (dayIdx - 1).clamp(0, 90)));
      }
      // If the header contains an inline event after `:`, parse the rest.
      final colon = line.indexOf(':');
      if (colon >= 0 && colon < line.length - 2) {
        line = line.substring(colon + 1).trim();
      } else {
        continue;
      }
    }

    line = line.replaceFirst(_bulletPrefix, '').trim();
    if (line.length < 2) continue;

    // Extract optional leading time (`11:00 AM - Haldi`, `5pm Dinner`, `18:30 Meetup`).
    int? hour;
    int? minute;
    final tm = _timeLead.firstMatch(line);
    if (tm != null) {
      final rawH = int.tryParse(tm.group(1)!);
      final rawM = int.tryParse(tm.group(2) ?? '0') ?? 0;
      final mer = (tm.group(3) ?? '').toLowerCase();
      final looksLikeTime = tm.group(2) != null || mer.isNotEmpty;
      if (looksLikeTime && rawH != null && rawH <= 23 && rawM <= 59) {
        var h = rawH;
        if (mer == 'pm' && h < 12) h += 12;
        if (mer == 'am' && h == 12) h = 0;
        hour = h;
        minute = rawM;
        line = line.substring(tm.end).trim();
      }
    }
    if (line.length < 2) continue;

    // Strip leading/trailing punctuation noise.
    line = line.replaceAll(RegExp(r'^[\s\-–—:]+|[\s\-–—:]+$'), '').trim();
    if (line.length < 2) continue;

    String? venue;
    final vm = _venueCue.firstMatch(line);
    if (vm != null) {
      venue = vm.group(1)?.trim();
    }

    DateTime? at;
    bool timed = false;
    if (activeDay != null) {
      if (hour != null) {
        at = DateTime(activeDay.year, activeDay.month, activeDay.day, hour, minute ?? 0);
        timed = true;
      } else {
        at = activeDay;
      }
    }

    final key = _normKey(line);
    final isDup = existing.contains(key) || !seen.add(key);
    out.add(
      ParsedItineraryItem(
        title: line,
        at: at,
        timed: timed,
        venue: venue,
        isDuplicate: isDup,
        selected: !isDup,
      ),
    );
  }
  return out;
}
