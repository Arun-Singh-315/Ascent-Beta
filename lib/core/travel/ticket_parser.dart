import 'metro_ticket_parser.dart';
import 'travel_stations.dart';

/// What a booking is for.
enum BookingKind {
  train('Train'),
  flight('Flight'),
  bus('Bus'),
  metro('Metro'),
  cab('Taxi'),
  stay('Hotel'),
  other('Other');

  const BookingKind(this.label);
  final String label;

  /// Takes you from one place to another.
  bool get moves => this != stay && this != other;
  static BookingKind from(String? v) =>
      values.where((k) => k.name == v).firstOrNull ?? other;
}

enum BookingStatus {
  confirmed,
  waiting,
  cancelled;

  static BookingStatus from(String? v) =>
      values.where((k) => k.name == v).firstOrNull ?? confirmed;
}

/// One person on a ticket.
class TicketSeat {
  const TicketSeat({
    this.name,
    this.coach,
    this.seat,
    this.status = 'confirmed',
    this.personId,
  });
  final String? name, coach, seat, personId;

  /// confirmed, rac, waiting or cancelled.
  final String status;

  TicketSeat copyWith({
    String? name,
    String? coach,
    String? seat,
    String? status,
    String? Function()? personId,
  }) => TicketSeat(
    name: name ?? this.name,
    coach: coach ?? this.coach,
    seat: seat ?? this.seat,
    status: status ?? this.status,
    personId: personId == null ? this.personId : personId(),
  );

  /// "S4 33", "12A", "Waiting 12" or null.
  String? get label => switch (status) {
    'waiting' => seat == null ? 'Waiting' : 'Waiting $seat',
    'rac' => seat == null ? 'RAC' : 'RAC $seat',
    'cancelled' => 'Cancelled',
    _ when seat == null && coach == null => null,
    _ => [coach, seat].whereType<String>().join(' '),
  };
  @override
  String toString() => '${name ?? '-'}:${label ?? '-'}';
}

/// A ticket as read from its text. Anything not found stays null: the
/// screen asks for it, and nothing is ever guessed silently.
class TicketDraft {
  const TicketDraft({
    this.kind = BookingKind.other,
    this.title,
    this.number,
    this.ref,
    this.status = BookingStatus.confirmed,
    this.start,
    this.end,
    this.startTimed = false,
    this.endTimed = false,
    this.from,
    this.to,
    this.address,
    this.phone,
    this.price,
    this.priceOr,
    this.note,
    this.seats = const [],
  });
  final BookingKind kind;
  final String? title, number, ref, from, to, address, phone, note;
  final BookingStatus status;
  final DateTime? start, end;
  final bool startTimed, endTimed;
  final double? price;

  /// The other way to read [price]: a photographed ₹ often looks like a 7, so
  /// "₹6,000" arrives as "76,000". Set only when both are possible; the
  /// person picks.
  final double? priceOr;
  final List<TicketSeat> seats;

  TicketDraft copyWith({
    BookingKind? kind,
    String? Function()? title,
    String? Function()? number,
    String? Function()? ref,
    BookingStatus? status,
    DateTime? Function()? start,
    DateTime? Function()? end,
    bool? startTimed,
    bool? endTimed,
    String? Function()? from,
    String? Function()? to,
    String? Function()? address,
    String? Function()? phone,
    double? Function()? price,
    double? Function()? priceOr,
    String? Function()? note,
    List<TicketSeat>? seats,
  }) => TicketDraft(
    kind: kind ?? this.kind,
    title: title == null ? this.title : title(),
    number: number == null ? this.number : number(),
    ref: ref == null ? this.ref : ref(),
    status: status ?? this.status,
    start: start == null ? this.start : start(),
    end: end == null ? this.end : end(),
    startTimed: startTimed ?? this.startTimed,
    endTimed: endTimed ?? this.endTimed,
    from: from == null ? this.from : from(),
    to: to == null ? this.to : to(),
    address: address == null ? this.address : address(),
    phone: phone == null ? this.phone : phone(),
    price: price == null ? this.price : price(),
    priceOr: priceOr == null ? this.priceOr : priceOr(),
    note: note == null ? this.note : note(),
    seats: seats ?? this.seats,
  );

  /// What must be known before it can be saved.
  List<String> get missing => [
    if (start == null) kind == BookingKind.stay ? 'check-in date' : 'date',
    if (kind == BookingKind.stay && (title ?? '').isEmpty) 'hotel name',
    if (kind.moves && (to ?? '').isEmpty) 'where it goes',
    if (kind == BookingKind.other && (title ?? '').isEmpty) 'what it is',
  ];

  /// Nothing useful was read.
  bool get isEmpty =>
      start == null &&
      number == null &&
      ref == null &&
      title == null &&
      to == null;
}

/// Turns the words on a ticket, voucher or booking SMS into a
/// [TicketDraft]. Pure: the same text always gives the same result.
class TicketParser {
  const TicketParser();

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };
  static const _airlines = {
    '6E': 'IndiGo',
    'AI': 'Air India',
    'IX': 'Air India Express',
    'SG': 'SpiceJet',
    'QP': 'Akasa Air',
    'UK': 'Vistara',
    'I5': 'AIX Connect',
    '9I': 'Alliance Air',
    'S5': 'Star Air',
    'EK': 'Emirates',
    'EY': 'Etihad',
    'QR': 'Qatar Airways',
    'SQ': 'Singapore Airlines',
    'TG': 'Thai Airways',
    'BA': 'British Airways',
    'LH': 'Lufthansa',
    'UL': 'SriLankan Airlines',
    'FZ': 'flydubai',
    'AK': 'AirAsia',
    'FD': 'Thai AirAsia',
    'MH': 'Malaysia Airlines',
  };

  static RegExp _r(String p) => RegExp(p, caseSensitive: false);

  static final _flightNo = RegExp(
    '\\b(${_airlines.keys.join('|')})[ -]{0,3}(\\d{2,4})\\b(?!\\s*(?:%|rs))',
  );
  static final _stayWords = _r(
    r'\b(hotel|resort|inn|homestay|home stay|lodge|villa|hostel|residency|guest ?house|ashram|dharamshala|palace|suites?|retreat|cottages?|sadan|oyo|zostel|bnb|homes|haveli|farm ?stay|camps?|tents?|bhawan|bhavan|niwas)\b',
  );
  static final _money = _r(
    r'(?:₹|\brs\b\.?|\binr\b)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)|([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*(?:/-|\brupees\b|\binr\b)',
  );

  /// True when [text] is clearly a booking, so text shared into Ascent goes
  /// to Travel. Strict: an ordinary note with a date is not a ticket.
  bool looksLikeTicket(String text) {
    final t = text.toLowerCase();
    if (_dates(_tidy(text), DateTime(2026)).isEmpty) return false;
    var score = 0;
    for (final p in [
      r'\bpnr\b',
      r'booking (id|no|ref|number)|confirmation (no|number|code)',
      r'\birctc\b|\btrn\b|\bdoj\b',
      r'check[ -]?in\b',
      r'check[ -]?out\b',
      r'boarding (pass|point)',
      r'\b(seat|berth|coach)s?\b',
      r'\bfare\b|total paid|amount paid',
      r'\b(flight|departure|arrival|airlines?)\b',
      r'e-?ticket|\bvoucher\b',
    ]) {
      if (RegExp(p).hasMatch(t)) score++;
    }
    return score >= 2;
  }

  /// [photo] text came from a picture, where a ₹ may have been read as a 7.
  ///
  /// Reads [raw]. [hint] fixes the kind (the person chose it). [typed] is
  /// one line in the person's own words, where a bare "2600" is the price.
  TicketDraft parse(
    String raw, {
    required DateTime now,
    BookingKind? hint,
    bool typed = false,
    bool photo = false,
  }) {
    final text = typed ? _spoken(_tidy(raw), now) : _tidy(raw);
    if (text.trim().isEmpty) {
      return TicketDraft(kind: hint ?? BookingKind.other);
    }
    // Strip multi-page legal/instructions/GST/helpline footers before reading
    // stations, PNRs, dates, or passengers so page-2 footers (like
    // "National Consumer Helpline (NCH)") never overwrite real ticket details.
    final coreText = typed ? text : _stripFooters(text);
    final detected = _kind(coreText, typed: typed, now: now);
    final kind = typed
        ? (hint ?? detected)
        : (detected != BookingKind.other ? detected : (hint ?? detected));
    final d0 = switch (kind) {
      BookingKind.train => _train(coreText, now, typed),
      BookingKind.flight => _flight(coreText, now, typed),
      BookingKind.metro => parseMetroTicket(coreText, now: now).toTicketDraft(),
      BookingKind.stay => _stay(coreText, now, typed),
      _ => _road(coreText, now, typed, kind),
    };
    // If unsorted raw PDF stream placed the passenger/PNR rows after an
    // "Acronyms:" marker, recover seats from the full text cleanly.
    final d = kind == BookingKind.train && d0.seats.isEmpty && !typed
        ? d0.copyWith(seats: _trainSeats(text))
        : d0;
    // "goa flight 3 jan": the place comes before the ride.
    final place = typed && kind.moves && d.from == null && d.to == null
        ? _first(text, '^\\s*([A-Za-z][A-Za-z ]{2,28}?)\\s+(?:$_rideWords)\\b')
        : null;
    final cancelled =
        _r(
          r'\b(has been|is|was|successfully|booking|ticket)\s+cancell?ed\b',
        ).hasMatch(coreText) ||
        _r(r'\b(status|booking status)\s*:?\s*cancell?ed\b').hasMatch(coreText);
    final waiting =
        d.seats.isNotEmpty && d.seats.every((s) => s.status == 'waiting');
    final price =
        d.price ??
        _price(coreText, typed: typed) ??
        _price(text, typed: typed);
    final less = photo ? _withoutSeven(text, price) : null;
    return d.copyWith(
      status: cancelled
          ? BookingStatus.cancelled
          : waiting
          ? BookingStatus.waiting
          : null,
      to: place == null ? null : () => _nice(place),
      price: () => less ?? price,
      priceOr: less == null ? null : () => price,
    );
  }

  static const _trainNames =
      r'rajdhani|shatabdi|duronto|vande bharat|garib rath|jan shatabdi|tejas|humsafar|express|superfast|passenger';
  static const _rideWords = r'bus|train|flight|cab|taxi|auto|volvo|sleeper';
  static const _weekdays = [
    'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun', //
  ];

  static const _mon = 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec';
  static const _weekdayFull =
      'monday|tuesday|wednesday|thursday|friday|saturday|sunday';
  static const _weekday = '$_weekdayFull|mon|tues?|wed|thurs?|thu|fri|sat|sun';

  /// How people write a day, made plain: "tomorrow", "on friday", "21/12"
  /// and "20 to 22 dec" all become "21 dec 2026".
  static String _spoken(String t, DateTime now) {
    final mon = _months.keys.toList();
    String say(DateTime d) => '${d.day} ${mon[d.month - 1]} ${d.year}';
    DateTime plus(int n) => DateTime(now.year, now.month, now.day + n);
    return t
        .replaceAllMapped(
          _r(
            r'\b(?:on )?(day after tomorrow|tomorrow|tmrw|tmr|today|tonight)\b',
          ),
          (m) {
            final w = m.group(1)!.toLowerCase();
            final n = w.startsWith('day')
                ? 2
                : w.startsWith('tm') || w == 'tomorrow'
                ? 1
                : 0;
            return say(plus(n));
          },
        )
        // A weekday beside a date only repeats it; alone it is the next one.
        // "Sun City" and "Mon Repos" are names, so short forms need a clue.
        .replaceAllMapped(
          _r(
            '\\b(?:$_weekday),?\\s+(?=\\d{1,2}(?:st|nd|rd|th)?[ /-]*(?:$_mon|\\d{1,2}\\b))',
          ),
          (_) => '',
        )
        .replaceAllMapped(
          _r(
            '\\b(?:(?:on|this|next|coming) +($_weekday)|($_weekdayFull)|($_weekday)(?= +(?:at +)?\\d{1,2}(?:[:.]\\d{2})? *[ap]m))\\b',
          ),
          (m) {
            if (_dates(t, now).isNotEmpty) return m.group(0)!;
            final w = (m.group(1) ?? m.group(2) ?? m.group(3))!
                .toLowerCase()
                .substring(0, 3);
            final want = _weekdays.indexOf(w) + 1;
            return say(plus((want - now.weekday + 7) % 7));
          },
        )
        .replaceAllMapped(
          RegExp(r'(?<![\d/.:-])(\d{1,2})[/-](\d{1,2})(?![\d/:-])'),
          (m) {
            final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
            if (d < 1 || d > 31 || mo < 1 || mo > 12) return m.group(0)!;
            return '$d ${mon[mo - 1]}';
          },
        )
        .replaceAllMapped(
          _r(
            r'(?<![\d:/.])(\d{1,2})(?:st|nd|rd|th)?\s*(?:to|-|–)\s*(\d{1,2})(?:st|nd|rd|th)?\s*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*',
          ),
          (m) => '${m.group(1)} ${m.group(3)} to ${m.group(2)} ${m.group(3)}',
        )
        .replaceAll(RegExp(r' {2,}'), ' ');
  }

  // ── Kind ───────────────────────────────────────────────────────────────

  BookingKind _kind(String t, {required bool typed, required DateTime now}) {
    final s = <BookingKind, int>{};
    void add(BookingKind k, String p, int n) {
      if (_r(p).hasMatch(t)) s[k] = (s[k] ?? 0) + n;
    }

    add(BookingKind.train, r'irctc|electronic reservation|\btrn\b|\bdoj\b', 4);
    add(BookingKind.train, r'\btrain\b', 3);
    if (typed) add(BookingKind.train, '\\b($_trainNames)\\b', 3);
    add(BookingKind.train, r'\b(berth|quota|coach|gnwl|chart)\b', 2);
    add(BookingKind.train, r'\bpnr\b\D{0,6}\d{10}\b', 3);
    add(BookingKind.flight, r'\b(airlines?|boarding pass|flight)\b', 3);
    add(
      BookingKind.flight,
      r'\b(terminal|baggage|web check|indigo|spicejet|akasa|vistara|air india)\b',
      2,
    );
    if (_flightNo.hasMatch(t)) {
      s[BookingKind.flight] = (s[BookingKind.flight] ?? 0) + 3;
    }
    add(BookingKind.bus, r'\b(redbus|abhibus|smartbus|zingbus|flixbus|bus)\b', 3);
    add(
      BookingKind.bus,
      r'\b(boarding point|dropping point|drop point|travels|volvo|intrcity|msrtc|ksrtc|upsrtc|hrtc|apsrtc|tsrtc|tgsrtc|rsrtc|gsrtc|osrtc|bsrtc|wbtc|tnstc)\b',
      2,
    );
    add(BookingKind.stay, r'check[ -]?out\b', 4);
    add(BookingKind.stay, r'(?<!web )check[ -]?in\b', 1);
    add(BookingKind.stay, r'\b\d{1,2}\s*nights?\b', 2);
    add(BookingKind.stay, r'\b(nights?|room|rooms|guests?)\b', 1);
    add(
      BookingKind.stay,
      r'\b(property|voucher|booking\.com|agoda|airbnb|oyo|fabhotels?|treebo)\b',
      2,
    );
    if (_stayWords.hasMatch(t)) {
      s[BookingKind.stay] = (s[BookingKind.stay] ?? 0) + 2;
    }
    if (looksLikeMetroTicket(t)) {
      s[BookingKind.metro] = (s[BookingKind.metro] ?? 0) + 5;
    }
    add(BookingKind.cab, r'\b(cab|taxi|driver|ola|uber|rapido|blusmart|namma yatri|savaari)\b', 3);
    if (typed && RegExp(r'(^|\s)\d{5}\b').hasMatch(t)) {
      s[BookingKind.train] = (s[BookingKind.train] ?? 0) + 2;
    }
    // "Blue Lagoon 2 jan to 4 jan": two days and no route is a place to stay.
    if (typed &&
        s.isEmpty &&
        _dates(t, now).length >= 2 &&
        _fromTo(t) == (null, null)) {
      return BookingKind.stay;
    }
    if (s.isEmpty) return BookingKind.other;
    final best = s.entries.reduce((a, b) => b.value > a.value ? b : a);
    return best.value < 2 ? BookingKind.other : best.key;
  }

  // ── Train ──────────────────────────────────────────────────────────────

  static final _codeSkip = {
    'SL', 'CC', 'EC', 'GN', 'TQ', 'FC', 'HS', 'WL', 'CNF', 'RAC', 'PNR', 'AC',
    'GST', 'PDF', 'IST', 'ERS', 'VRM', 'INR', 'SMS', 'OTP', 'PQWL', 'GNWL',
    'RLWL', 'RSWL', 'NCH', 'PRS', 'TDR', 'PG', 'IR', 'IVR', 'HRS', 'KM', 'AIC',
    'NA', 'ID', 'OR', 'EQ', 'LD', 'SS', 'DF', 'IC', 'SF', 'SP', 'NR', 'WR',
    'CR', 'ER', 'SR', 'SC', 'NC', 'NE', 'NW', 'SW', 'SE', 'WC', 'WT', 'DL',
    'MP', 'UP', 'MH', 'KA', 'TN', 'WB', 'RJ', 'GJ', 'AP', 'TS', 'KL', 'PB',
    'HR', 'BR', 'CG', 'JH', 'OD', 'UK', 'HP', 'JK', 'AS', 'GA', 'MN', 'ML',
    'MZ', 'NL', 'SK', 'TR', 'AR', 'CH', 'DN', 'PY', 'AN', 'LA', 'NO', 'TO',
    'BY', 'IN', 'OF', 'IS', 'IT', 'US', '3A', '2A', '1A', '3E', '2S', 'CK',
    'PT', 'DGCA', 'UIN', 'SAC', 'IGST', 'CGST', 'SGST', 'UT', 'OK', 'AI',
  };

  static final _stationJunk = RegExp(
    r'\b(helpline|consumer|ministry|department|bank|card|railways|govt|government|portal|website|email|charges|supply|invoice|gst|tax|policy|insurance|rules|instructions|acronyms|customer|care|enquiry|authority|corporation|limited|company|complaint|refund|cancellation|clerkage|quota|distance|class|status|booking|general|tatkal|adult|child|infant)\b',
    caseSensitive: false,
  );

  /// Cuts off legal/instructions/GST/terms footers that come AFTER the real
  /// ticket details on multi-page PDFs (IRCTC ERS, MakeMyTrip, IndiGo, RedBus).
  static String _stripFooters(String t) {
    final cut = RegExp(
      r'^\s*(?:indian railways gst details|gst details|instructions\s*:|important information\b|digi yatra\b|terms (?:and|&) conditions\b|beware of fraudulent|note\s*:\s*for any assistance|acronyms\s*:|for any assistance,?\s*use only)',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(t);
    if (cut == null) return t;
    // Only cut if there is enough main content before the footer.
    return cut.start > 120 ? t.substring(0, cut.start) : t;
  }

  TicketDraft _train(String t, DateTime now, bool typed) {
    final ref =
        _first(
          t,
          r'pnr(?:\s*(?:no|number))?\.?\s*[:#-]?\s*(\d{3}[ -]?\d{7})\b',
        ) ??
        _labelled(t, r'\bpnr\b', RegExp(r'\b(\d{10})\b')) ??
        _first(t, r'\b([1-5]\d{9})\b');
    final number =
        _first(
          t,
          r'\btr(?:ai)?n(?:\s*(?:no|number))?\.?(?:\s*/\s*name)?\s*[:#-]?\s*(\d{5})\b',
        ) ??
        _first(t, r'\b(\d{5})\s*/\s*[A-Z]') ??
        _labelled(t, r'\btrain\b', RegExp(r'(?<!\d)(\d{5})(?!\d)')) ??
        (typed ? _first(t, r'(?<!\d)(\d{5})(?!\d)') : null);
    String? title;
    if (number != null) {
      final m = RegExp(
        '$number\\s*[/| -]\\s*([A-Za-z][A-Za-z .]{3,28})',
      ).firstMatch(t);
      final n = m?.group(1)?.trim();
      if (n != null &&
          !typed &&
          !_r(
            r'^(sleeper|class|quota|doj|date|dep|on|from|general|coach|boarding|has|is|will)\b',
          ).hasMatch(n)) {
        title = _nice(
          n
              .replaceAll(_r(r'\s+(sleeper|class|quota|pnr|third|second|first|ac|chair|exec|economy|3a|2a|1a|3e|cc|ec|2s|sl)\b.*$'), '')
              .trim(),
        );
      }
    }

    // "H NIZAMUDDIN (NZM)": the first is where you board, the last is where
    // you get down.
    final places = <(String, String)>[];
    for (final m in RegExp(
      r'([A-Z][A-Za-z .]{2,28}?)\s*\(\s*([A-Z]{2,5})\s*\)',
    ).allMatches(t)) {
      final code = m.group(2)!;
      if (_codeSkip.contains(code)) continue;
      final name = m
          .group(1)!
          .replaceAll(
            _r(r'^.*\b(booked from|boarding at|boarding|from|to)\b\s*:?'),
            '',
          )
          .trim();
      if (name.length < 3 || _stationJunk.hasMatch(name)) continue;
      if (places.isEmpty || places.last.$2 != code) places.add((name, code));
    }
    String? from, to;
    if (places.length >= 2) {
      from = stationName(places.first.$2) ?? _nice(places.first.$1);
      final dest = places.skip(1).firstWhere(
        (p) => p.$2 != places.first.$2,
        orElse: () => places.last,
      );
      to = stationName(dest.$2) ?? _nice(dest.$1);
    } else {
      for (final m in RegExp(
        r'\b([A-Z]{2,5})\s*(?:-|–|→|>| TO | to )\s*([A-Z]{2,5})\b',
      ).allMatches(t)) {
        final a = m.group(1)!, b = m.group(2)!;
        if (_codeSkip.contains(a) || _codeSkip.contains(b)) continue;
        from = stationName(a) ?? a;
        to = stationName(b) ?? b;
        break;
      }
    }
    if (to == null) (from, to) = _fromTo(t);

    final seats = _trainSeats(t);
    final dates = _dates(t, now);
    var start =
        _labelledDate(
          t,
          r'\b(departure|dep|dp)\b\*?|date of journey|\bdoj\b|journey date|start date',
          now,
        ) ??
        dates.firstOrNull?.$1;
    final dep =
        _labelledTime(t, r'\b(departure|dep|dp|time)\b\*?') ??
        (typed ? _times(t).firstOrNull : null);
    final arr = _labelledTime(t, r'\b(arrival|arr)\b\*?');
    final arrDate = _labelledDate(t, r'\b(arrival|arr)\b\*?', now);
    DateTime? end;
    if (start != null) {
      if (dep != null) start = _at(start, dep);
      if (arr != null) {
        end = _at(arrDate ?? start, arr);
        if (end.isBefore(start)) end = end.add(const Duration(days: 1));
      }
    }
    return TicketDraft(
      kind: BookingKind.train,
      title: title,
      number: number,
      ref: ref?.replaceAll(RegExp(r'[ -]'), ''),
      start: start,
      startTimed: start != null && dep != null,
      end: end,
      endTimed: end != null,
      from: from,
      to: to,
      seats: seats,
      note: _class(t),
    );
  }

  static String? _class(String t) {
    for (final (p, n) in const [
      (r'\b1a\b|first ac|ac first', 'AC First'),
      (r'\b2a\b|ac 2|two tier', 'AC 2 Tier'),
      (r'\b3e\b|3 economy', 'AC 3 Economy'),
      (r'\b3a\b|ac 3|three tier', 'AC 3 Tier'),
      (r'\bsl\b|sleeper', 'Sleeper'),
      (r'\bec\b|exec', 'Executive Chair'),
      (r'\bcc\b|chair car', 'Chair Car'),
      (r'\b2s\b|second sitting', 'Second Sitting'),
    ]) {
      if (_r(p).hasMatch(t)) return n;
    }
    return null;
  }

  static final _row = RegExp(
    r'^\s*\d{1,2}[.)]?\s+([A-Za-z][A-Za-z .]{1,30}?)[\s,]+(\d{1,3})\s*(?:yrs?)?[\s,/]+(M|F|T|Male|Female|Transgender)\b(.*)$',
    caseSensitive: false,
  );

  /// The same row when the photo lost its number or the small M or F.
  static final _rowLoose = RegExp(
    r'^\s*(?:\d{1,2}[.)]?\s+)?([A-Za-z][A-Za-z .]{1,30}?)\s+(\d{1,3})\s+(?:([MFT])\s+)?((?:CNF|RAC|CAN|[A-Z]{0,4}WL)\b.*)$',
  );
  static final _cnf = RegExp(
    r'(?:CNF|Confirmed)\s*[/ ,-]\s*([A-Z]{1,2}\d{1,2})\s*[/ ,-]\s*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final _wl = RegExp(
    r'\b(RAC|[A-Z]{0,4}WL)\s*[/ #-]?\s*(\d{1,3})\b',
    caseSensitive: false,
  );
  static final _plainSeat = RegExp(
    r'\b([SBAHMDCEG]\d{1,2}|HA\d|GS\d?|CC\d?|BE\d?)\s*[,/ -]\s*(?:seat\s*)?(\d{1,3})\b(?!\s*(?:[:.]\d|-\d{1,2}-))',
  );

  List<TicketSeat> _trainSeats(String t) {
    // The table on an IRCTC ticket: one line for each passenger. The last
    // status on the line is the current one.
    final rows = <TicketSeat>[];
    for (final line in t.split('\n')) {
      final m = _row.firstMatch(line) ?? _rowLoose.firstMatch(line);
      if (m == null) continue;
      final rest = m.group(4) ?? '';
      rows.add(_status(rest).copyWith(name: _nice(m.group(1)!)));
    }
    if (rows.isNotEmpty) {
      if (rows.every((r) => r.seat != null || r.status != 'confirmed')) {
        return rows;
      }
      // The photo split the table: the statuses sit on lines of their own.
      final all = [
        for (final m in _cnf.allMatches(t)) (m.group(1)!, m.group(2)!),
      ];
      final uniq = {for (final s in all) '${s.$1}/${s.$2}': s}.values.toList();
      if (uniq.length == rows.length) {
        return [
          for (final (i, r) in rows.indexed)
            r.copyWith(coach: uniq[i].$1.toUpperCase(), seat: uniq[i].$2),
        ];
      }
      return rows;
    }
    final rawNames = [
      for (final m in RegExp(
        r'^\s*\d{1,2}[.)]\s+([A-Z][A-Za-z ]{2,28}?)\s*$',
        multiLine: true,
      ).allMatches(t))
        if (!_stationJunk.hasMatch(m.group(1)!)) _nice(m.group(1)!),
    ];
    // "S4 33 to 36", "S4 33-36".
    final range = RegExp(
      r'\b([SBAHMDCEG]\d{1,2})\s*[,/ -]\s*(\d{1,3})\s*(?:to|-|–)\s*(\d{1,3})\b(?!\s*(?:[-/]\d|[A-Za-z]{3}\b))',
      caseSensitive: false,
    ).firstMatch(t);
    if (range != null) {
      final a = int.parse(range.group(2)!), b = int.parse(range.group(3)!);
      if (b > a && b - a < 8) {
        return [
          for (var i = a; i <= b; i++)
            TicketSeat(coach: range.group(1)!.toUpperCase(), seat: '$i'),
        ];
      }
    }
    // "P1 S4,33" or "S4 33, S4 34" or "S4, 33, 34, 35, 36".
    final list = RegExp(
      r'\b([SBAHMDCEG]\d{1,2})\s*[,/ -]\s*(\d{1,2}(?:\s*[, ]\s*\d{1,2}(?![\d/:.-]))+)(?!\d)',
    ).firstMatch(t);
    final upper = _plainSeat.allMatches(t).toList();
    if (list != null && upper.length <= 1) {
      return [
        for (final n in RegExp(r'\d{1,2}').allMatches(list.group(2)!))
          TicketSeat(coach: list.group(1), seat: n.group(0)),
      ];
    }
    final seen = <String>{};
    final out = [
      for (final m in upper)
        if (seen.add('${m.group(1)}/${m.group(2)}'))
          TicketSeat(coach: m.group(1), seat: m.group(2)),
    ];
    if (out.isEmpty) {
      for (final m in _wl.allMatches(t)) {
        out.add(_status(m.group(0)!));
      }
    }
    // An SMS names the first passenger: "RAVI KUMAR+3".
    final who =
        RegExp(r'\b([A-Z][A-Z .]{2,28}?)\s*\+\s*\d').firstMatch(t) ??
        // Alone: the name comes right after the departure time.
        RegExp(
          r'\bDP:\s*\d{1,2}:\d{2}\s*,\s*([A-Z][A-Z .]{2,28}?)\s*,',
        ).firstMatch(t);
    if (who != null && out.isNotEmpty) {
      out[0] = out[0].copyWith(name: _nice(who.group(1)!));
    } else if (rawNames.isNotEmpty && out.isNotEmpty) {
      return [
        for (var i = 0; i < out.length && i < 12; i++)
          i < rawNames.length ? out[i].copyWith(name: rawNames[i]) : out[i],
      ];
    }
    return out.take(12).toList();
  }

  static TicketSeat _status(String rest) {
    final marks = <(int, TicketSeat)>[
      for (final m in _cnf.allMatches(rest))
        (
          m.start,
          TicketSeat(coach: m.group(1)!.toUpperCase(), seat: m.group(2)),
        ),
      for (final m in _wl.allMatches(rest))
        (
          m.start,
          TicketSeat(
            seat: m.group(2),
            status: m.group(1)!.toUpperCase() == 'RAC' ? 'rac' : 'waiting',
          ),
        ),
      for (final m in RegExp(
        r'\bCAN\b|cancelled',
        caseSensitive: false,
      ).allMatches(rest))
        (m.start, const TicketSeat(status: 'cancelled')),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (marks.isNotEmpty) return marks.last.$2;
    final p = _plainSeat.allMatches(rest).lastOrNull;
    return p == null
        ? const TicketSeat()
        : TicketSeat(coach: p.group(1), seat: p.group(2));
  }

  // ── Flight ─────────────────────────────────────────────────────────────

  TicketDraft _flight(String t, DateTime now, bool typed) {
    final no = _flightNo.firstMatch(t);
    final ref =
        RegExp(
              r'(?:pnr|booking ref(?:erence)?|confirmation (?:code|number|no)|record locator|e-?ticket\s*(?:no|number))(?:\s*(?:no|number))?(?:\s+is\b)?\.?[^A-Z0-9\n]{0,6}\s*\n?(?:[^\n]{0,40}\n){0,8}\s*((?=[A-Z0-9]*[A-Z])(?=[A-Z0-9]*\d)[A-Z0-9]{6})\b',
              caseSensitive: false,
            )
            .allMatches(t)
            .map((m) => m.group(1)!)
            .where((s) => s == s.toUpperCase())
            .firstOrNull ??
        RegExp(
              r'(?:pnr|booking ref(?:erence)?|confirmation (?:code|number|no)|record locator)(?:\s*(?:no|number))?(?:\s+is\b)?\.?[^A-Z0-9\n]{0,6}\n?\s*((?=[A-Z0-9]*[A-Z])[A-Z0-9]{6})\b',
              caseSensitive: false,
            )
            .allMatches(t)
            .map((m) => m.group(1)!)
            .where((s) => s == s.toUpperCase())
            .firstOrNull;
    final codes = <String>[];
    for (final m in RegExp(r'\b([A-Z]{3})\b').allMatches(t)) {
      final c = m.group(1)!;
      if (airportCity(c) != null && (codes.isEmpty || codes.last != c)) {
        codes.add(c);
      }
    }
    String? from, to;
    if (codes.length >= 2) {
      from = airportCity(codes[0]);
      to = airportCity(codes[1]);
    } else {
      (from, to) = _fromTo(t);
      from = airportCity((from ?? '').toUpperCase()) ?? from;
      to = airportCity((to ?? '').toUpperCase()) ?? to;
    }
    final dates = _dates(t, now);
    var start =
        _labelledDate(
          t,
          r'\b(departure|departs?|dep|travel date|date)\b',
          now,
        ) ??
        dates.firstOrNull?.$1;
    final times = _times(t);
    final dep =
        _labelledTime(t, r'\b(departure|departs?|dep|std|etd)\b') ??
        times.firstOrNull;
    final arr =
        _labelledTime(t, r'\b(arrival|arrives?|arr|sta|eta)\b') ??
        (typed ? null : times.where((x) => x != dep).firstOrNull);
    DateTime? end;
    if (start != null) {
      if (dep != null) start = _at(start, dep);
      if (arr != null && dep != null && arr != dep) {
        end = _at(
          _labelledDate(t, r'\b(arrival|arrives?|arr)\b', now) ?? start,
          arr,
        );
        if (end.isBefore(start)) end = end.add(const Duration(days: 1));
      }
    }
    // "Mr Arun Seat 12A": a name and seat on one line belong together.
    final together = <TicketSeat>[
      for (final line in t.split('\n'))
        if (RegExp(
              r'\b(?:MR|MRS|MS|MSTR|MISS|DR|Mr|Mrs|Ms|Mstr|Miss|Dr)\b\.?\s+([A-Z][A-Za-z ]+?)\s+(?:[Ss]eat|SEAT)\b\D{0,8}(\d{1,2}[A-K])\b',
            ).firstMatch(line)
            case final m?)
          TicketSeat(name: _nice(m.group(1)!), seat: m.group(2)),
    ];
    final rawNames = {
      for (final m in RegExp(
        r'\b(?:MR|MRS|MS|MSTR|MISS|DR|Mr|Mrs|Ms|Mstr|Miss|Dr)\b\.?[ ]+([A-Z][A-Za-z]+(?: [A-Z][A-Za-z]+){0,2})',
      ).allMatches(t))
        _nice(
          m.group(1)!.replaceAll(_r(r'\s+(seat|pnr|adult|child)\b.*$'), ''),
        ),
    }.toList();
    // Drop shorter wrapped prefixes (e.g. "Venkata Prajwal" when
    // "Venkata Prajwal Mangipudi" is already present).
    final names = [
      for (final name in rawNames)
        if (!rawNames.any(
          (other) =>
              other != name &&
              other.length > name.length &&
              other.toLowerCase().startsWith('${name.toLowerCase()} '),
        ))
          name,
    ];
    final hasExplicitSeat =
        typed ||
        _r(r'\bseat\s*(?:no|number|#|:|-)?\s*\d{1,2}[A-K]\b').hasMatch(t) ||
        (_r(r'\bseat\b').hasMatch(t) &&
            !_r(r'\btravell?er\s+seat\s+meal\b').hasMatch(t));
    final airlineCodes = RegExp(
      '\\b(?:${_airlines.keys.join('|')})\\b',
    );
    final seatNos = hasExplicitSeat
        ? {
            for (final m in RegExp(r'\b(\d{1,2}[A-K])\b').allMatches(
              // "Terminal 1D", "Gate 12A", "6E", "03 h", "7 Kgs" look like seats.
              t
                  .replaceAll(_flightNo, ' ')
                  .replaceAll(airlineCodes, ' ')
                  .replaceAll(
                    _r(r'\b(?:terminal|gate|t)\s*[-:]?\s*\d{1,2}[A-Z]?\b'),
                    ' ',
                  )
                  .replaceAll(
                    _r(r'\b\d{1,2}\s*(?:h|hr|hrs|kg|kgs|piece|pieces)\b'),
                    ' ',
                  ),
            ))
              m.group(1)!,
          }.toList()
        : const <String>[];
    final n = names.length > seatNos.length ? names.length : seatNos.length;
    return TicketDraft(
      kind: BookingKind.flight,
      title: no == null
          ? _airlines.values
                .where((a) => _r('\\b$a\\b').hasMatch(t))
                .firstOrNull
          : _airlines[no.group(1)!],
      number: no == null ? null : '${no.group(1)} ${no.group(2)}',
      ref: ref,
      start: start,
      startTimed: start != null && dep != null,
      end: end,
      endTimed: end != null,
      from: from,
      to: to,
      note: _first(
        t,
        r'\b(terminal\s*[-:]?\s*[0-9][A-Z]?)\b',
      )?.replaceAll(RegExp(r'\s*[-:]\s*'), ' '),
      seats: [
        if (together.isNotEmpty && together.length >= names.length)
          ...together
        else
          for (var i = 0; i < n; i++)
            TicketSeat(
              name: names.elementAtOrNull(i),
              seat: seatNos.elementAtOrNull(i),
            ),
      ],
    );
  }

  // ── Stay ───────────────────────────────────────────────────────────────

  /// A voucher sent as one long line (an SMS, a forwarded message), opened
  /// back into lines at the labels vouchers use.
  static String _unrolled(String t) => t.trim().contains('\n') || t.length < 60
      ? t
      : t
            .replaceAllMapped(
              _r(
                r'[,;]?\s+(?=(?:booking|reservation|confirmation|voucher) (?:id|no|number|ref)\b|(?:hotel |property )?address\b|check[ -]?(?:in|out)\b|phone\b|contact\b|mobile\b|guest(?: name)?\b|total\b|amount\b|paid\b|\d{1,2} (?:rooms?|nights?|adults?)\b|(?:near|opp|opposite)\b)',
              ),
              (_) => '\n',
            )
            .replaceAllMapped(
              _r(
                r'((?:confirmed|confirmation|booked|voucher)[.!,:]?)\s+(?=\S)',
              ),
              (m) => '${m[1]}\n',
            )
            .replaceAllMapped(
              _r(
                r'((?:booking|reservation|confirmation|voucher) (?:id|no|number|ref))\.?\s+(?=[A-Z0-9-]*\d)',
              ),
              (m) => '${m[1]}: ',
            );

  TicketDraft _stay(String said, DateTime now, bool typed) {
    final t = typed ? said : _unrolled(said);
    final dates = _dates(t, now);
    var start = _labelledDate(t, r'check[ -]?in\b(?: date)?', now);
    var end = _labelledDate(t, r'check[ -]?out\b(?: date)?', now);
    if (start == null || end == null || !end.isAfter(start)) {
      // Both labels on one line, both dates on the next.
      final at = _r(r'check[ -]?in\b').firstMatch(t)?.start ?? 0;
      final after = dates.where((d) => d.$2 >= at).map((d) => d.$1).toList();
      final use = after.length >= 2 ? after : dates.map((d) => d.$1).toList();
      start ??= use.firstOrNull;
      end = use.where((d) => start != null && d.isAfter(start)).firstOrNull;
    }
    final nights = int.tryParse(_first(t, r'\b(\d{1,2})\s*nights?\b') ?? '');
    if (end == null && start != null && nights != null) {
      end = DateTime(start.year, start.month, start.day + nights);
    }
    var inT = _labelledTime(t, r'check[ -]?in\b(?: time)?');
    var outT = _labelledTime(t, r'check[ -]?out\b(?: time)?');
    if (inT != null && inT == outT) {
      final ts = _times(t);
      if (ts.length >= 2) (inT, outT) = (ts[0], ts[1]);
    }
    // "from 12:00 PM   until 10:00 AM", under the dates: said outright, so
    // it beats whichever time merely stands near the label.
    (int, int)? right(String word) {
      final m = _r(
        '\\b(?:$word)\\s+(\\d{1,2}(?:[:.]\\d{2})?\\s*[ap]\\.?m|\\d{1,2}:\\d{2})',
      ).firstMatch(t);
      return m == null ? null : _times(m.group(1)!).firstOrNull;
    }

    inT = right('from|after') ?? inT;
    outT = right('until|till|before') ?? outT;
    if (start != null && inT != null) start = _at(start, inT);
    if (end != null && outT != null) end = _at(end, outT);

    String? town;
    String? title = _first(
      t,
      r'^\s*(?:hotel name|property(?: name)?|hotel|accommodation)\s*:\s*([^\n]{3,60})',
      multi: true,
    );
    title ??= _first(
      t,
      r'(?:booking|reservation|stay|room)s?\s+(?:(?:id|no|number|ref(?:erence)?)\b\.?\s*:?\s*\S+\s+)?(?:is\s+)?(?:confirmed\s+)?(?:at|in|with)\s+([A-Z][^\n,.;]{2,50}?)(?=\s+(?:is|has|from|for|on)\b|[\n,.;]|$)',
    );
    if (title == null && typed) {
      // "Shreemata Sadan 20 dec to 22 dec 6000": the words before the date.
      final cut = dates.isEmpty ? t.length : dates.first.$2;
      final head = t
          .substring(0, cut)
          .replaceAll(_r(r'\b(on|from|for|check[ -]?in|booked|at)\b\s*$'), '')
          .replaceAll(RegExp(r'[,\s]+$'), '')
          .replaceAll(RegExp(r',?\s*\d+$'), '');
      if (head.trim().length >= 3) title = head.trim();
    }
    if (title == null) {
      for (final line in t.split('\n')) {
        final l = line.trim();
        if (l.length < 4 || l.length > 60) continue;
        if (!_stayWords.hasMatch(l) || _dates(l, now).isNotEmpty) continue;
        if (_r(
          r'check[ -]?(in|out)|booking|voucher|policy|contact|confirm|address|details|your|@|www|http|thank|:',
        ).hasMatch(l)) {
          continue;
        }
        // "Hotel Sea Breeze, Calangute, Goa." is a name and where it is.
        final cut = l.indexOf(',');
        title = (cut > 3 ? l.substring(0, cut) : l)
            .replaceFirst(_r(r'^at\s+'), '')
            .replaceFirst(RegExp(r'[\s.,]+$'), '');
        if (cut > 3) {
          town = l.substring(cut + 1).replaceFirst(RegExp(r'[\s.,]+$'), '');
        }
        break;
      }
    }
    // A name with no telling word ("Zinnia Amarkantak"): the first short line
    // above the dates that reads like a name and not like the app's own words.
    if (title == null && !typed) {
      final until = _r(r'check[ -]?in\b').firstMatch(t)?.start ?? t.length;
      for (final line in t.substring(0, until).split('\n')) {
        final l = line.trim();
        if (l.length < 4 || l.length > 50) continue;
        if (!RegExp(
          r"^[A-Z][A-Za-z&'’.-]*(?: (?:[A-Z&][A-Za-z&'’.-]*|by|the|of|and)){0,6}$",
        ).hasMatch(l)) {
          continue;
        }
        if (_r(
          r'\b(booking|confirm\w*|reservation|voucher|receipt|invoice|hi|hello|dear|thanks?|congratulations|details|guest|itinerary|payment|paid|stay|trip|sample|testing|makemytrip|goibibo|agoda|airbnb|yatra|cleartrip|easemytrip|expedia|gmail|whatsapp|share|print|download|help)\b',
        ).hasMatch(l)) {
          continue;
        }
        title = l;
        break;
      }
    }
    var address = _first(
      t,
      r'^\s*(?:hotel |property )?(?:address|location)\s*:?\s*\n?\s*([^\n]{8,140}(?:\n(?=[^\n:]*\b\d{6}\b)[^\n]{4,80})?)',
      multi: true,
    )?.replaceAll('\n', ' ');
    // No label: the line that ends in a PIN code.
    address ??= _first(
      t,
      r'^\s*([^\n:]{6,130},[^\n:]{2,60}\b\d{6})\b\s*$',
      multi: true,
    );
    if (town != null && town.trim().length > 2) address ??= town;
    final rooms =
        _first(t, r'\b(\d{1,2}\s*(?:x\s*)?(?:rooms?)\b)') ??
        _first(t, r'\brooms?\s*:\s*(\d{1,2})\b');
    final guest = _first(
      t,
      r'^\s*(?:guest(?: name)?|primary guest|lead guest|booked by|name)\s*:\s*(?:mrs?|ms|dr)?\.?\s*([A-Za-z][A-Za-z ]{2,40})$',
      multi: true,
    );
    return TicketDraft(
      kind: BookingKind.stay,
      title: title == null ? null : _nice(title),
      ref: _ref(t),
      start: start,
      startTimed: start != null && inT != null,
      end: end,
      endTimed: end != null && outT != null,
      address: address?.trim(),
      phone: _phone(t),
      note: rooms == null
          ? null
          : RegExp(r'^\d+$').hasMatch(rooms)
          ? '$rooms ${rooms == '1' ? 'room' : 'rooms'}'
          : rooms.toLowerCase(),
      seats: [if (guest != null) TicketSeat(name: _nice(guest))],
    );
  }

  // ── Bus, taxi and anything else ────────────────────────────────────────

  TicketDraft _road(String t, DateTime now, bool typed, BookingKind kind) {
    var (from, to) = _fromTo(t);
    final dates = _dates(t, now);
    var start =
        _labelledDate(
          t,
          r'date of journey|journey date|departure|\bdoj\b|travel date|pick[ -]?up',
          now,
        ) ??
        dates.firstOrNull?.$1;
    final dep =
        _labelledTime(t, r'\b(departure|dep)(?!\s+date\b)(?:\s+time)?\b') ??
        _labelledTime(
          t,
          r'\b(boarding time|reporting time|pick[ -]?up(?: time)?|time)\b',
        ) ??
        _times(t).firstOrNull;
    final arr = _labelledTime(
      t,
      r'\b(arrival|arr|dropping time|drop(?: time)?)\b',
    );
    DateTime? end;
    if (start != null && dep != null) {
      start = _at(start, dep);
      if (arr != null && arr != dep) {
        end = _at(start, arr);
        if (end.isBefore(start)) end = end.add(const Duration(days: 1));
      }
    }
    final seatText = _first(
      t,
      r'\bseats?(?:\s*(?:no|nos|number|numbers))?\.?(?:\(s\))?\s*[:#-]?\s*((?:[A-Z]{0,2}\d{1,2}[A-Z]?)(?:\s*[,/& ]\s*[A-Z]{0,2}\d{1,2}[A-Z]?\b(?![:.]))*)',
    );
    final title =
        _first(
          t,
          r'\b((?:[A-Z][A-Za-z.]+ ){1,3}(?:Travels|Tours|Transport|Roadways|Bus Service|Cabs))\b',
          exact: true,
        ) ??
        _first(t, r'\b([A-Z]{2,5}RTC)\b', exact: true) ??
        _first(
          t,
          r'^\s*(?:operator|bus operator|travels|event|movie|place)\s*:\s*([^\n]{3,50})',
          multi: true,
        );
    // The arrow between two towns was not read: "Amarkantak   Jabalpur".
    if (from == null && to == null && !typed) {
      for (final line in t.split('\n').take(8)) {
        final m = RegExp(
          r'^\s*([A-Z][A-Za-z]{2,}(?: [A-Z][A-Za-z]+)?) {2,}([A-Z][A-Za-z]{2,}(?: [A-Z][A-Za-z]+)?)\s*$',
        ).firstMatch(line);
        if (m == null ||
            _r(
              r'ticket|booking|seat|date|time|name|fare|bus|from|status',
            ).hasMatch(line)) {
          continue;
        }
        (from, to) = (_nice(m.group(1)!), _nice(m.group(2)!));
        break;
      }
    }
    return TicketDraft(
      kind: kind,
      title: title == null ? null : _nice(title),
      ref: _ref(t),
      start: start,
      startTimed: start != null && dep != null,
      end: end,
      endTimed: end != null,
      from: from,
      to: to,
      address: _first(
        t,
        r'^\s*(?:boarding point|pick[ -]?up(?: point| address)?|venue|address)\s*:\s*([^\n]{4,120})',
        multi: true,
      ),
      phone: _phone(t),
      seats: [
        if (seatText != null && kind == BookingKind.bus)
          for (final m in RegExp(
            r'[A-Z]{0,2}\d{1,2}[A-Z]?',
          ).allMatches(seatText.toUpperCase()))
            TicketSeat(seat: m.group(0)),
      ],
    );
  }

  // ── Shared pieces ──────────────────────────────────────────────────────

  /// Straightens spaces, and the letters a camera reads for digits inside a
  /// date or number ("2O26", "S4 3l" is left alone).
  static String _tidy(String raw) => raw
      .replaceAll(RegExp(r'[\u00a0\u2007\u202f\t]'), ' ')
      .replaceAll('\r', '')
      .replaceAllMapped(RegExp(r'(?<=\d)[Oo](?=\d)'), (_) => '0')
      .replaceAllMapped(RegExp(r'(?<=\d)[lI](?=\d)'), (_) => '1')
      // "CNF/S4/33" and "RAC/21" read off a photo as "CNFIS4/33", "RACI21".
      .replaceAllMapped(
        RegExp(r'\b(CNF|RAC|[A-Z]{0,4}WL)[Il|](?=[A-Z]{0,2}\d)'),
        (m) => '${m.group(1)}/',
      )
      .replaceAll(RegExp(r' {3,}'), '  ');

  static String? _first(
    String t,
    String p, {
    bool multi = false,
    bool exact = false,
  }) {
    final m = RegExp(p, caseSensitive: exact, multiLine: multi).firstMatch(t);
    final v = m?.group(1)?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  /// The first match of [want] shortly after [label].
  static String? _labelled(
    String t,
    String label,
    RegExp want, {
    int within = 90,
  }) {
    for (final m in _r(label).allMatches(t)) {
      final end = m.end + within;
      final hit = want.firstMatch(
        t.substring(m.end, end > t.length ? t.length : end),
      );
      if (hit != null) return hit.group(1);
    }
    return null;
  }

  static DateTime? _labelledDate(String t, String label, DateTime now) {
    for (final m in _r(label).allMatches(t)) {
      final end = m.end + 48;
      final hit = _dates(
        t.substring(m.end, end > t.length ? t.length : end),
        now,
      ).firstOrNull;
      if (hit != null) return hit.$1;
    }
    return null;
  }

  static (int, int)? _labelledTime(String t, String label) {
    for (final m in _r(label).allMatches(t)) {
      final end = m.end + 48;
      final hit = _times(
        t.substring(m.end, end > t.length ? t.length : end),
      ).firstOrNull;
      if (hit != null) return hit;
    }
    return null;
  }

  static DateTime _at(DateTime d, (int, int) t) =>
      DateTime(d.year, d.month, d.day, t.$1, t.$2);

  /// Every time in order: "17:25", "5:25 pm", "1725 hrs".
  static List<(int, int)> _times(String t) {
    final out = <(int, (int, int))>[];
    for (final m in _r(
      r'(?<!\d)(?<!\d[:.])(\d{1,2})(?:[:.](\d{2}))?\s*([ap])\.?m\b\.?',
    ).allMatches(t)) {
      final h = int.parse(m.group(1)!), mi = int.parse(m.group(2) ?? '0');
      if (h < 1 || h > 12 || mi > 59) continue;
      final pm = m.group(3)!.toLowerCase() == 'p';
      out.add((m.start, (h % 12 + (pm ? 12 : 0), mi)));
    }
    for (final m in _r(
      r'(?<!\d)(?<!\d[:.])([01]?\d|2[0-3]):([0-5]\d)(?::\d{2})?(?!\d|\s*[ap]\.?m\b)',
    ).allMatches(t)) {
      out.add((m.start, (int.parse(m.group(1)!), int.parse(m.group(2)!))));
    }
    for (final m in _r(
      r'\b([01]\d|2[0-3])([0-5]\d)\s*(?:hrs|hours)\b',
    ).allMatches(t)) {
      out.add((m.start, (int.parse(m.group(1)!), int.parse(m.group(2)!))));
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final x in out) x.$2];
  }

  /// Every date with where it was found. A date with no year is the next
  /// one to come.
  static List<(DateTime, int)> _dates(String t, DateTime now) {
    final out = <int, DateTime>{};
    void add(int at, int? y, int m, int d) {
      if (m < 1 || m > 12 || d < 1 || d > 31) return;
      var year = y == null ? now.year : (y < 100 ? 2000 + y : y);
      if (year < 2000 || year > 2100) return;
      var v = DateTime(year, m, d);
      if (v.month != m) return;
      if (y == null &&
          v.isBefore(DateTime(now.year, now.month, now.day - 60))) {
        v = DateTime(++year, m, d);
      }
      if (!out.keys.any((k) => (k - at).abs() < 4)) out[at] = v;
    }

    const mon = r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?';
    for (final m in _r(
      r'\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b',
    ).allMatches(t)) {
      add(
        m.start,
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    for (final m in _r(
      "\\b(\\d{1,2})(?:st|nd|rd|th)?[ -/,]{0,2}(?:of )?$mon(?:[ ,'’/-]{0,3}(20\\d{2}|\\d{2})(?![\\d:]|\\s*[ap]m|\\s*to\\b))?",
    ).allMatches(t)) {
      add(
        m.start,
        m.group(3) == null ? null : int.parse(m.group(3)!),
        _months[m.group(2)!.toLowerCase()]!,
        int.parse(m.group(1)!),
      );
    }
    for (final m in _r(
      "\\b$mon\\s*(\\d{1,2})(?:st|nd|rd|th)?(?![\\d:])(?:\\s*,?\\s*(20\\d{2}))?",
    ).allMatches(t)) {
      // "19 Dec 2026" must not read again as "Dec 20".
      if (out.keys.any((k) => m.start - k >= 0 && m.start - k < 8)) continue;
      add(
        m.start,
        m.group(3) == null ? null : int.parse(m.group(3)!),
        _months[m.group(1)!.toLowerCase()]!,
        int.parse(m.group(2)!),
      );
    }
    for (final m in RegExp(
      r'(?<![\d/.-])(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2}|\d{2})(?![\d/-])',
    ).allMatches(t)) {
      add(
        m.start,
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
    final keys = out.keys.toList()..sort();
    return [for (final k in keys) (out[k]!, k)];
  }

  static (String?, String?) _fromTo(String t) {
    String? clean(String? v) {
      final s = v
          ?.replaceAll(
            _r(
              r'\s+(on|at|via|by|date|seat|seats|dep|departure|for|is|has|with|bus|train|flight|cab|taxi)\b.*$',
            ),
            '',
          )
          .replaceAll(RegExp(r'[\s,.-]+$'), '')
          .trim();
      return s == null || s.length < 3 || s.length > 40 ? null : _nice(s);
    }

    final from = _first(
      t,
      r'^\s*(?:from|source|boarding)\s*:\s*([^\n:]{3,50})$',
      multi: true,
    );
    final to = _first(
      t,
      r'^\s*(?:to|destination|dropping|drop)\s*:\s*([^\n:]{3,50})$',
      multi: true,
    );
    if (from != null && to != null) return (clean(from), clean(to));
    // Not a date range ("20 dec to 22 dec") or seats ("33 to 36").
    for (final m in _r(
      r'(?:\bfrom\s+)?([A-Za-z][A-Za-z]{2,}(?: [A-Za-z]+){0,2}?)\s*(?:\bto\b|→|➝|->|=>|–| - )\s*([A-Za-z][A-Za-z]{2,}(?: [A-Za-z]+){0,2})',
    ).allMatches(t)) {
      final head = m
          .group(1)!
          .replaceAll(
            _r(
              r'^.*\b(from|bus|train|flight|cab|taxi|ticket|trip|travel|journey|pm|am|for)\s+',
            ),
            '',
          );
      final b = clean(m.group(2));
      // "Train to Goa", "rajdhani to Mumbai": a ride, not where it starts.
      if (b != null &&
          _r(
            '^(?:the )?(?:$_rideWords|$_trainNames)\$',
          ).hasMatch(head.trim())) {
        return (null, b);
      }
      final a = clean(head);
      if (a == null || b == null) continue;
      bool bad(String s) => _r(
        r'^(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|check|the|your|you|please|subject|welcome|how|due|able|want|need|have|valid|liable)\b|\b(tickets?|booking|pass|slip|sample|confirmed|receipt|invoice|itinerary)\b',
      ).hasMatch(s);
      if (bad(a) || bad(b)) continue;
      return (a, b);
    }
    return (clean(from), clean(to));
  }

  static String? _ref(String t) =>
      RegExp(
        r'(?:booking|reservation|confirmation|ticket|voucher|order|pnr|crn)\s*(?:id|no|number|ref(?:erence)?|code|pin)?\.?\s*[:#-]\s*#?\s*((?=[A-Z0-9.-]*\d)[A-Z0-9][A-Z0-9.-]{3,23})',
        caseSensitive: false,
      )
          .firstMatch(t)
          ?.group(1)
          ?.replaceFirst(RegExp(r'[.-]+$'), '')
          .toUpperCase() ??
      _refSaid(t);

  /// As a message says it, with no colon: "Booking Reference GO88123",
  /// "Ticket no TS123", "PNR is QX7K2P". Never a date.
  static String? _refSaid(String t) => RegExp(
    r'(?:\bpnr|\b(?:booking|reservation|confirmation|ticket|voucher)\s+(?:id|no|number|ref(?:erence)?|code))\.?\s+(?:is\s+)?(?!\d{1,2}-\d{1,2}-)((?=[A-Z0-9-]*\d)[A-Z0-9][A-Z0-9-]{4,23})\b',
    caseSensitive: false,
  ).firstMatch(t)?.group(1)?.toUpperCase();

  static String? _phone(String t) {
    final m = _r(
      r'(?:phone|contact|mobile|call|tel|helpline|ph)[^\d+\n]{0,24}(\+?\d[\d -]{8,15}\d)',
    ).firstMatch(t);
    final v = m?.group(1)?.trim();
    if (v == null) return null;
    final digits = v.replaceAll(RegExp(r'\D'), '');
    return digits.length < 10 || digits.length > 13 ? null : v;
  }

  /// What [price] would be if its first 7 was really a ₹; null when the
  /// ticket shows a ₹ or Rs. in front of it, or the rest is no amount.
  static double? _withoutSeven(String t, double? price) {
    if (price == null || price < 1000) return null;
    final s = price.truncateToDouble() == price
        ? price.toStringAsFixed(0)
        : price.toStringAsFixed(2);
    if (!s.startsWith('7') || s[1] == '0') return null;
    final marked = _money
        .allMatches(t)
        .any(
          (m) =>
              double.tryParse(
                (m.group(1) ?? m.group(2) ?? '').replaceAll(',', ''),
              ) ==
              price,
        );
    return marked ? null : double.parse(s.substring(1));
  }

  static double? _price(String t, {required bool typed}) {
    double? num_(String? s) =>
        s == null ? null : double.tryParse(s.replaceAll(',', ''));
    bool ok(double? v) => v != null && v >= 1 && v < 10000000;
    for (final label in [
      r'total fare(?:\s*\([^)]*\))?|grand total|total amount(?:\s*\([^)]*\))?|total paid|amount paid|total price|total payable|you paid|paid amount|total cost|net amount',
      r'\btotal\b',
      r'\bfare\b|\bprice\b|\bpaid\b|\bamount\b',
    ]) {
      for (final m in _r(label).allMatches(t)) {
        final end = m.end + 90;
        final near = t.substring(m.end, end > t.length ? t.length : end);
        final money = _money.firstMatch(near);
        // OCR often turns "₹ 19,964" into "7 19,964"; skip that lone "7".
        final cleanedNear = money != null
            ? near
            : near.replaceFirst(
                RegExp(
                  r'(?<!\d)7\s+(?=\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d{2,}(?:\.\d{1,2})?(?!\d))',
                ),
                '',
              );
        final hit = RegExp(
          r'(?<!\d)(?<!\d[.:/-])([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![\d:/%-]|\s*(?:nights?|rooms?|guests?|adults?|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec))',
          caseSensitive: false,
        ).firstMatch(cleanedNear);
        final v =
            num_(money?.group(1) ?? money?.group(2)) ?? num_(hit?.group(1));
        if (ok(v)) return v;
      }
    }
    final all = [
      for (final m in _money.allMatches(t)) num_(m.group(1) ?? m.group(2)),
    ].whereType<double>().where(ok);
    if (all.isNotEmpty) return all.reduce((a, b) => a > b ? a : b);
    if (!typed) return null;
    // "…, 2600": the last bare number of three digits or more, not a train
    // number, year or PNR.
    final bare = RegExp(
      r'(?<![\d:/.-])(\d{1,3}(?:,\d{2,3})+|\d{3,6})(?![\d:/-])\s*$',
    ).firstMatch(t.trim());
    final v = num_(bare?.group(1));
    final s = bare?.group(1) ?? '';
    final trainNo = s.length == 5 && bare!.start == 0;
    final year =
        RegExp(r'^20[2-9]\d$').hasMatch(s) &&
        _r(
          r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[ ,]*$',
        ).hasMatch(t.trim().substring(0, bare!.start));
    return ok(v) && !trainNo && !year ? v : null;
  }

  /// "RAVI KUMAR" → "Ravi Kumar"; mixed case is kept.
  static String _nice(String v) {
    final s = v.trim().replaceAll(RegExp(r'\s+'), ' ');
    final shout = s == s.toUpperCase() || s == s.toLowerCase();
    return s
        .split(' ')
        .map(
          (w) => w.isEmpty
              ? w
              : w[0].toUpperCase() +
                    (shout ? w.substring(1).toLowerCase() : w.substring(1)),
        )
        .join(' ');
  }
}
