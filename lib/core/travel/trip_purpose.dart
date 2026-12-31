import 'package:flutter/foundation.dart';

import 'trip_itinerary.dart';

/// Why you're travelling. Drives which sections, schedules, documents,
/// expense tags, and progressive suggestions Ascent surfaces — so a wedding,
/// work trip, or hospital visit never feels like a tourist checklist.
enum TripPurpose {
  vacation('Vacation', 'Sightseeing, days & weather', 'Days & places'),
  wedding('Wedding', 'Functions, venues, invites & gifts', 'Functions'),
  work('Work', 'Meetings, invoices & reimbursements', 'Meetings'),
  family('Family visit', 'Host stays, gifts & flexible time', 'Plans'),
  pilgrimage(
    'Pilgrimage',
    'Darshan slots, permits & dress notes',
    'Darshan & slots',
  ),
  medical('Medical', 'Appointments, reports & recovery stay', 'Appointments'),
  roadTrip('Road trip', 'Stops, fuel, tolls & vehicle papers', 'Stops & route'),
  event('Event', 'Venue passes, gates & after-event rides', 'Event schedule'),
  custom('Custom', 'Pick only what this trip needs', 'Schedule');

  const TripPurpose(this.label, this.subtitle, this.scheduleLabel);

  final String label;
  final String subtitle;
  final String scheduleLabel;

  static TripPurpose from(String? v) => switch (v) {
    'wedding' => TripPurpose.wedding,
    'work' => TripPurpose.work,
    'family' => TripPurpose.family,
    'pilgrimage' => TripPurpose.pilgrimage,
    'medical' => TripPurpose.medical,
    'roadTrip' => TripPurpose.roadTrip,
    'event' => TripPurpose.event,
    'custom' => TripPurpose.custom,
    _ => TripPurpose.vacation,
  };

  /// Suggested quick event names offered only when the user taps to add.
  List<String> get eventTemplates => switch (this) {
    TripPurpose.wedding => const [
      'Haldi',
      'Mehendi',
      'Sangeet',
      'Wedding ceremony',
      'Reception',
    ],
    TripPurpose.work => const [
      'Client meeting',
      'Conference session',
      'Team dinner',
      'Site visit',
    ],
    TripPurpose.family => const [
      'Family lunch',
      'Visit relatives',
      'Temple visit',
      'Departure dinner',
    ],
    TripPurpose.pilgrimage => const [
      'Morning darshan',
      'Aarti slot',
      'Prasad / langar',
      'Parikrama',
    ],
    TripPurpose.medical => const [
      'Doctor consultation',
      'Lab tests / scan',
      'Follow-up review',
      'Pharmacy pickup',
    ],
    TripPurpose.roadTrip => const [
      'Fuel & tea break',
      'Scenic viewpoint',
      'Lunch stop',
      'Check-in stop',
    ],
    TripPurpose.event => const [
      'Entry gate opens',
      'Main event',
      'After-party / dinner',
    ],
    TripPurpose.vacation ||
    TripPurpose.custom => const ['Morning spot', 'Lunch', 'Evening walk'],
  };

  /// Tailored bill categories surfaced first for this trip purpose.
  List<String> get billCategories => switch (this) {
    TripPurpose.wedding => const [
      'gifts',
      'cab',
      'metro',
      'food',
      'stay',
      'outfit',
      'other',
    ],
    TripPurpose.work => const [
      'cab',
      'metro',
      'flight',
      'stay',
      'food',
      'client',
      'other',
    ],
    TripPurpose.roadTrip => const [
      'fuel',
      'toll',
      'parking',
      'food',
      'stay',
      'other',
    ],
    TripPurpose.medical => const [
      'hospital',
      'pharmacy',
      'cab',
      'metro',
      'stay',
      'food',
      'other',
    ],
    _ => const ['cab', 'metro', 'food', 'stay', 'tickets', 'shopping', 'other'],
  };
}

/// Real-life timing window for a trip. Controls what surfaces *when* so packing
/// never shouts 2 weeks early and `Start trip` arrives right on the start day.
enum TripTimingStage {
  earlyPlanning,
  gettingCloser,
  almostTime,
  readyToStart,
  live,
  wrappingUp,
  ended;

  String get badgeLabel => switch (this) {
    TripTimingStage.earlyPlanning => 'Planning',
    TripTimingStage.gettingCloser => 'Coming up',
    TripTimingStage.almostTime => 'Soon · ≤48h',
    TripTimingStage.readyToStart => 'Starts today',
    TripTimingStage.live => 'Live',
    TripTimingStage.wrappingUp => 'Wrapping up',
    TripTimingStage.ended => 'Completed',
  };

  /// Packing & last-minute carry items surface prominently ONLY in the final
  /// 48 hours (or while starting/live if still open), never weeks ahead.
  bool get showsPackingProminent =>
      this == TripTimingStage.almostTime ||
      this == TripTimingStage.readyToStart;

  bool get shouldPromptStart => this == TripTimingStage.readyToStart;
}

/// Pure resolver mapping dates + explicit [startedAt] + [endedAt] into the
/// exact stage the UI should present right now.
TripTimingStage resolveTripStage({
  required DateTime? startDay,
  required DateTime? endDay,
  required DateTime? startedAt,
  required DateTime? endedAt,
  required DateTime now,
}) {
  if (endedAt != null) return TripTimingStage.ended;
  if (startedAt != null) {
    if (endDay != null && calendarDays(endDay, now) > 0) {
      return TripTimingStage.wrappingUp;
    }
    return TripTimingStage.live;
  }
  if (startDay == null) return TripTimingStage.earlyPlanning;
  final daysUntilStart = calendarDays(now, startDay);
  if (daysUntilStart > 14) return TripTimingStage.earlyPlanning;
  if (daysUntilStart > 2) return TripTimingStage.gettingCloser;
  if (daysUntilStart > 0) return TripTimingStage.almostTime;
  if (endDay != null && calendarDays(endDay, now) > 0) {
    return TripTimingStage.wrappingUp;
  }
  return TripTimingStage.readyToStart;
}

/// Quiet headline explaining *why* the trip screen is showing what it shows.
({String title, String subtitle}) stageMessage({
  required TripTimingStage stage,
  required TripPurpose purpose,
  required int? daysUntilStart,
  required bool isInternational,
}) {
  switch (stage) {
    case TripTimingStage.earlyPlanning:
      return (
        title: isInternational
            ? 'Lock route, flights & Passport/Visa'
            : 'Lock route, bookings & key papers',
        subtitle: daysUntilStart == null
            ? 'Packing stays tucked away until dates are close.'
            : 'In $daysUntilStart days · packing opens 2 days before.',
      );
    case TripTimingStage.gettingCloser:
      return (
        title: switch (purpose) {
          TripPurpose.wedding => 'Confirm stays, venue times & invites',
          TripPurpose.work => 'Confirm meetings, stays & travel docs',
          TripPurpose.medical => 'Keep appointments & reports ready',
          TripPurpose.roadTrip => 'Check vehicle papers, stops & stays',
          _ => 'Confirm stays, transfers & documents',
        },
        subtitle: daysUntilStart == null
            ? 'Almost there — packing opens 2 days before.'
            : 'In $daysUntilStart days · packing opens 2 days before.',
      );
    case TripTimingStage.almostTime:
      return (
        title: 'Final prep window',
        subtitle: daysUntilStart == 1
            ? 'Leaves tomorrow — add what you want to carry.'
            : 'Leaves in 2 days — add what you want to carry.',
      );
    case TripTimingStage.readyToStart:
      return (
        title: 'Ready to start your trip?',
        subtitle:
            'Tap Start trip when you head out so Ascent can keep track of cabs, metro rides & bills.',
      );
    case TripTimingStage.live:
      return (
        title: 'Trip is live',
        subtitle: 'Log rides, scan metro tickets, and keep everything offline.',
      );
    case TripTimingStage.wrappingUp:
      return (
        title: 'Wrapping up',
        subtitle:
            'Review bills, check return details, and end the trip when home.',
      );
    case TripTimingStage.ended:
      return (
        title: 'Trip completed',
        subtitle: 'Your schedule, receipts & records are archived here.',
      );
  }
}

/// Category for a user-authored prep item (no forced 10-chip dumps).
enum TripPrepCategory {
  carry('Carry'),
  doBefore('Do before'),
  atVenue('At venue'),
  buy('Buy'),
  home('Home');

  const TripPrepCategory(this.label);
  final String label;

  static TripPrepCategory from(String? v) =>
      values.where((c) => c.name == v).firstOrNull ?? TripPrepCategory.carry;
}

/// When a prep item should gently appear.
enum TripPrepTiming {
  now('Anytime'),
  twoDays('2 days before'),
  nightBefore('Night before'),
  dayOf('Day of trip');

  const TripPrepTiming(this.label);
  final String label;

  static TripPrepTiming from(String? v) =>
      values.where((t) => t.name == v).firstOrNull ?? TripPrepTiming.twoDays;
}

/// Lifecycle state for a single city / stop chapter inside a trip.
/// Enables 1-day no-hotel trips, multi-day multi-hotel stays, and multi-city
/// journeys where finished cities lock into read-only done snapshots.
enum TripCityStatus {
  upcoming('Upcoming'),
  active('Active'),
  done('Done');

  const TripCityStatus(this.label);
  final String label;

  static TripCityStatus from(String? v) =>
      values.where((s) => s.name == v).firstOrNull ?? TripCityStatus.upcoming;
}

/// One city / stop chapter inside a trip (supports 1-day no-hotel, multi-day,
/// and multi-city trips with independent stays, itineraries & checklists).
@immutable
class TripCityChapter {
  const TripCityChapter({
    required this.id,
    required this.city,
    this.startDay,
    this.endDay,
    this.needsStay = true,
    this.status = TripCityStatus.upcoming,
    this.completedAt,
    this.locked = false,
    this.notes,
  });

  final String id;
  final String city;
  final DateTime? startDay;
  final DateTime? endDay;

  /// False cleanly for 1-day trips or host/transit stops so no "missing hotel"
  /// warning ever nags the user.
  final bool needsStay;
  final TripCityStatus status;
  final DateTime? completedAt;

  /// True once completed & saved as a fixed snapshot (requires explicit unlock
  /// confirmation to edit past records).
  final bool locked;
  final String? notes;

  bool get isDone => status == TripCityStatus.done;
  bool get isActive => status == TripCityStatus.active;
  bool get isReadOnly => locked && isDone;

  TripCityChapter copyWith({
    String? city,
    DateTime? Function()? startDay,
    DateTime? Function()? endDay,
    bool? needsStay,
    TripCityStatus? status,
    DateTime? Function()? completedAt,
    bool? locked,
    String? Function()? notes,
  }) => TripCityChapter(
    id: id,
    city: city ?? this.city,
    startDay: startDay == null ? this.startDay : startDay(),
    endDay: endDay == null ? this.endDay : endDay(),
    needsStay: needsStay ?? this.needsStay,
    status: status ?? this.status,
    completedAt: completedAt == null ? this.completedAt : completedAt(),
    locked: locked ?? this.locked,
    notes: notes == null ? this.notes : notes(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'city': city,
    if (startDay != null) 'startDay': startDay!.toIso8601String(),
    if (endDay != null) 'endDay': endDay!.toIso8601String(),
    if (!needsStay) 'needsStay': false,
    if (status != TripCityStatus.upcoming) 'status': status.name,
    if (completedAt != null) 'completedAt': completedAt!.toIso8601String(),
    if (locked) 'locked': true,
    if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
  };

  factory TripCityChapter.fromJson(Map<String, dynamic> j) => TripCityChapter(
    id: '${j['id'] ?? ''}',
    city: '${j['city'] ?? ''}',
    startDay: j['startDay'] is String
        ? DateTime.tryParse(j['startDay'] as String)
        : null,
    endDay: j['endDay'] is String
        ? DateTime.tryParse(j['endDay'] as String)
        : null,
    needsStay: j['needsStay'] != false,
    status: TripCityStatus.from(j['status'] as String?),
    completedAt: j['completedAt'] is String
        ? DateTime.tryParse(j['completedAt'] as String)
        : null,
    locked: j['locked'] == true,
    notes: j['notes'] as String?,
  );
}

/// Supported offline trip currencies (default INR ₹).
const kTripCurrencySymbols = <String, String>{
  'INR': '₹',
  'USD': '\$',
  'EUR': '€',
  'GBP': '£',
  'AED': 'AED ',
  'THB': '฿',
  'SGD': 'S\$',
  'JPY': '¥',
};

String tripCurrencySymbol(String code) =>
    kTripCurrencySymbols[code.toUpperCase()] ?? '₹';

String formatTripMoney(double amount, {String currencyCode = 'INR'}) {
  final sym = tripCurrencySymbol(currencyCode);
  return '$sym${amount.round()}';
}

/// A user-created custom checklist inside a trip (e.g. "Shopping", "Work gear",
/// "Carry-on"). Stored cleanly inside `TripItinerary` JSON (zero Drift migration).
@immutable
class TripCustomList {
  const TripCustomList({
    required this.id,
    required this.name,
    this.isPackList = false,
  });

  final String id;
  final String name;
  final bool isPackList;

  TripCustomList copyWith({String? name, bool? isPackList}) => TripCustomList(
    id: id,
    name: name ?? this.name,
    isPackList: isPackList ?? this.isPackList,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (isPackList) 'isPackList': true,
  };

  factory TripCustomList.fromJson(Map<String, dynamic> j) => TripCustomList(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    isPackList: j['isPackList'] == true,
  );
}

@immutable
class TripPrepItem {
  const TripPrepItem({
    required this.id,
    required this.title,
    this.category = TripPrepCategory.carry,
    this.timing = TripPrepTiming.twoDays,
    this.done = false,
    this.assignee,
    this.note,
    this.suggestionKey,
    this.listId,
    this.cityId,
  });

  final String id;
  final String title;
  final TripPrepCategory category;
  final TripPrepTiming timing;
  final bool done;
  final String? assignee;
  final String? note;
  final String? suggestionKey;

  /// Null = built-in `Before` / `Pack` list; otherwise matches a [TripCustomList.id].
  final String? listId;

  /// Optional [TripCityChapter.id] scoping this item to a specific city stop.
  final String? cityId;

  TripPrepItem copyWith({
    String? title,
    TripPrepCategory? category,
    TripPrepTiming? timing,
    bool? done,
    String? Function()? assignee,
    String? Function()? note,
    String? Function()? listId,
    String? Function()? cityId,
  }) => TripPrepItem(
    id: id,
    title: title ?? this.title,
    category: category ?? this.category,
    timing: timing ?? this.timing,
    done: done ?? this.done,
    assignee: assignee == null ? this.assignee : assignee(),
    note: note == null ? this.note : note(),
    suggestionKey: suggestionKey,
    listId: listId == null ? this.listId : listId(),
    cityId: cityId == null ? this.cityId : cityId(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category.name,
    'timing': timing.name,
    'done': done,
    if (assignee != null) 'assignee': assignee,
    if (note != null) 'note': note,
    if (suggestionKey != null) 'suggestionKey': suggestionKey,
    if (listId != null && listId!.isNotEmpty) 'listId': listId,
    if (cityId != null && cityId!.isNotEmpty) 'cityId': cityId,
  };

  factory TripPrepItem.fromJson(Map<String, dynamic> j) => TripPrepItem(
    id: '${j['id'] ?? ''}',
    title: '${j['title'] ?? ''}',
    category: TripPrepCategory.from(j['category'] as String?),
    timing: TripPrepTiming.from(j['timing'] as String?),
    done: j['done'] == true,
    assignee: j['assignee'] as String?,
    note: j['note'] as String?,
    suggestionKey: j['suggestionKey'] as String?,
    listId: (j['listId'] as String?)?.isEmpty == true
        ? null
        : j['listId'] as String?,
    cityId: (j['cityId'] as String?)?.isEmpty == true
        ? null
        : j['cityId'] as String?,
  );
}

/// One gentle, context-aware suggestion shown *one at a time* — never dumped
/// as a wall of 10 pre-checked items.
@immutable
class TripPrepSuggestion {
  const TripPrepSuggestion({
    required this.key,
    required this.title,
    required this.reason,
    required this.category,
    required this.timing,
  });

  final String key;
  final String title;
  final String reason;
  final TripPrepCategory category;
  final TripPrepTiming timing;
}

/// Returns **at most ONE** next suggestion that fits the current trip stage,
/// purpose, scope, and weather — skipping anything already added or dismissed.
TripPrepSuggestion? nextPrepSuggestion({
  required TripPurpose purpose,
  required TripScope scope,
  required TripTimingStage stage,
  required List<TripPrepItem> existing,
  required Set<String> dismissed,
  bool hasRain = false,
  bool isCold = false,
  bool hasOvernightLeg = false,
}) {
  final usedKeys = <String>{
    ...dismissed,
    for (final item in existing)
      if (item.suggestionKey != null) item.suggestionKey!,
  };
  final usedTitles = {
    for (final item in existing) item.title.trim().toLowerCase(),
  };

  final candidates = <TripPrepSuggestion>[];

  // Stage-gated: ONLY suggest high-level prep early; carry items only ≤48h.
  if (stage == TripTimingStage.earlyPlanning ||
      stage == TripTimingStage.gettingCloser) {
    if (scope == TripScope.international) {
      candidates.add(
        const TripPrepSuggestion(
          key: 'intl_forex_enable',
          title: 'Enable international card spend',
          reason: 'International trip',
          category: TripPrepCategory.doBefore,
          timing: TripPrepTiming.now,
        ),
      );
      candidates.add(
        const TripPrepSuggestion(
          key: 'intl_esim',
          title: 'Sort eSIM or roaming pack',
          reason: 'International trip',
          category: TripPrepCategory.doBefore,
          timing: TripPrepTiming.now,
        ),
      );
    }
    switch (purpose) {
      case TripPurpose.wedding:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'wed_rsvp',
            title: 'Confirm attendance with the host',
            reason: 'Wedding trip',
            category: TripPrepCategory.doBefore,
            timing: TripPrepTiming.now,
          ),
          TripPrepSuggestion(
            key: 'wed_gift',
            title: 'Decide gift or shagun envelope',
            reason: 'Wedding trip',
            category: TripPrepCategory.buy,
            timing: TripPrepTiming.twoDays,
          ),
        ]);
      case TripPurpose.work:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'work_gst',
            title: 'Save company GST details for invoices',
            reason: 'Work trip',
            category: TripPrepCategory.doBefore,
            timing: TripPrepTiming.now,
          ),
        ]);
      case TripPurpose.medical:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'med_reports',
            title: 'Gather recent prescriptions & lab reports',
            reason: 'Medical trip',
            category: TripPrepCategory.doBefore,
            timing: TripPrepTiming.now,
          ),
        ]);
      case TripPurpose.roadTrip:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'road_fastag',
            title: 'Check FASTag balance & tyres',
            reason: 'Road trip',
            category: TripPrepCategory.doBefore,
            timing: TripPrepTiming.twoDays,
          ),
        ]);
      case TripPurpose.pilgrimage:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'pilg_slot',
            title: 'Check darshan slot & dress code',
            reason: 'Pilgrimage',
            category: TripPrepCategory.doBefore,
            timing: TripPrepTiming.now,
          ),
        ]);
      default:
        break;
    }
    candidates.add(
      TripPrepSuggestion(
        key: 'doc_id_check',
        title: scope == TripScope.international
            ? 'Double-check Passport expiry (6+ months)'
            : 'Keep ticket-matching ID ready',
        reason: 'Before you book final legs',
        category: TripPrepCategory.doBefore,
        timing: TripPrepTiming.now,
      ),
    );
  } else if (stage == TripTimingStage.almostTime ||
      stage == TripTimingStage.readyToStart ||
      stage == TripTimingStage.live) {
    // Only now surface practical carry suggestions — 1 at a time!
    if (hasRain) {
      candidates.add(
        const TripPrepSuggestion(
          key: 'weather_rain',
          title: 'Umbrella or rain jacket',
          reason: 'Rain in the forecast',
          category: TripPrepCategory.carry,
          timing: TripPrepTiming.twoDays,
        ),
      );
    }
    if (isCold) {
      candidates.add(
        const TripPrepSuggestion(
          key: 'weather_cold',
          title: 'Warm layer or jacket',
          reason: 'Cool evenings expected',
          category: TripPrepCategory.carry,
          timing: TripPrepTiming.twoDays,
        ),
      );
    }
    switch (purpose) {
      case TripPurpose.wedding:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'wed_outfits',
            title: 'Outfits & footwear per function',
            reason: 'Wedding trip',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.twoDays,
          ),
          TripPrepSuggestion(
            key: 'wed_gift_env',
            title: 'Gift / shagun envelope & invite copy',
            reason: 'Wedding trip',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.nightBefore,
          ),
        ]);
      case TripPurpose.work:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'work_laptop',
            title: 'Laptop, charger & office ID badge',
            reason: 'Work trip',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.nightBefore,
          ),
        ]);
      case TripPurpose.medical:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'med_file',
            title: 'Printed reports & current medicines',
            reason: 'Medical trip',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.nightBefore,
          ),
        ]);
      case TripPurpose.roadTrip:
        candidates.addAll(const [
          TripPrepSuggestion(
            key: 'road_docs',
            title: 'DL, RC, insurance & PUC handy',
            reason: 'Road trip',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.nightBefore,
          ),
        ]);
      default:
        break;
    }
    if (hasOvernightLeg) {
      candidates.add(
        const TripPrepSuggestion(
          key: 'overnight_power',
          title: 'Power bank & cable charged',
          reason: 'Overnight journey',
          category: TripPrepCategory.carry,
          timing: TripPrepTiming.nightBefore,
        ),
      );
    }
    if (scope == TripScope.international) {
      candidates.add(
        const TripPrepSuggestion(
          key: 'intl_adapter',
          title: 'Universal plug adapter',
          reason: 'International trip',
          category: TripPrepCategory.carry,
          timing: TripPrepTiming.twoDays,
        ),
      );
    }
    candidates.add(
      const TripPrepSuggestion(
        key: 'home_lock',
        title: 'Switch off geyser, gas & check windows',
        reason: 'Night before leaving',
        category: TripPrepCategory.home,
        timing: TripPrepTiming.dayOf,
      ),
    );
  }

  for (final c in candidates) {
    if (usedKeys.contains(c.key)) continue;
    if (usedTitles.contains(c.title.trim().toLowerCase())) continue;
    return c;
  }
  return null;
}

/// Purpose-aware scheduled entry: wedding function, meeting, doctor visit,
/// darshan slot, road stop, or sightseeing stop.
@immutable
class TripEventItem {
  const TripEventItem({
    required this.id,
    required this.title,
    this.at,
    this.timed = false,
    this.venue,
    this.address,
    this.contact,
    this.note,
    this.dressOrTip,
    this.done = false,
    this.source = 'manual',
    this.lat,
    this.lon,
    this.loggedAt,
    this.cityId,
  });

  final String id;
  final String title;
  final DateTime? at;
  final bool timed;
  final String? venue;
  final String? address;
  final String? contact;
  final String? note;
  final String? dressOrTip;
  final bool done;

  /// Origin of this entry: `'manual'`, `'imported'` (WhatsApp/text), or `'gps'`
  /// (live 1-tap `I'm here` check-in while the trip is active).
  final String source;
  final double? lat;
  final double? lon;
  final DateTime? loggedAt;

  /// Optional [TripCityChapter.id] scoping this itinerary stop to a city chapter.
  final String? cityId;

  bool get isGpsLog => source == 'gps';
  bool get isImported => source == 'imported';

  TripEventItem copyWith({
    String? title,
    DateTime? Function()? at,
    bool? timed,
    String? Function()? venue,
    String? Function()? address,
    String? Function()? contact,
    String? Function()? note,
    String? Function()? dressOrTip,
    bool? done,
    String? source,
    double? Function()? lat,
    double? Function()? lon,
    DateTime? Function()? loggedAt,
    String? Function()? cityId,
  }) => TripEventItem(
    id: id,
    title: title ?? this.title,
    at: at == null ? this.at : at(),
    timed: timed ?? this.timed,
    venue: venue == null ? this.venue : venue(),
    address: address == null ? this.address : address(),
    contact: contact == null ? this.contact : contact(),
    note: note == null ? this.note : note(),
    dressOrTip: dressOrTip == null ? this.dressOrTip : dressOrTip(),
    done: done ?? this.done,
    source: source ?? this.source,
    lat: lat == null ? this.lat : lat(),
    lon: lon == null ? this.lon : lon(),
    loggedAt: loggedAt == null ? this.loggedAt : loggedAt(),
    cityId: cityId == null ? this.cityId : cityId(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (at != null) 'at': at!.toIso8601String(),
    'timed': timed,
    if (venue != null) 'venue': venue,
    if (address != null) 'address': address,
    if (contact != null) 'contact': contact,
    if (note != null) 'note': note,
    if (dressOrTip != null) 'dressOrTip': dressOrTip,
    'done': done,
    if (source != 'manual') 'source': source,
    if (lat != null) 'lat': lat,
    if (lon != null) 'lon': lon,
    if (loggedAt != null) 'loggedAt': loggedAt!.toIso8601String(),
    if (cityId != null && cityId!.isNotEmpty) 'cityId': cityId,
  };

  factory TripEventItem.fromJson(Map<String, dynamic> j) => TripEventItem(
    id: '${j['id'] ?? ''}',
    title: '${j['title'] ?? ''}',
    at: j['at'] is String ? DateTime.tryParse(j['at'] as String) : null,
    timed: j['timed'] == true,
    venue: j['venue'] as String?,
    address: j['address'] as String?,
    contact: j['contact'] as String?,
    note: j['note'] as String?,
    dressOrTip: j['dressOrTip'] as String?,
    done: j['done'] == true,
    source: j['source'] is String ? j['source'] as String : 'manual',
    lat: (j['lat'] as num?)?.toDouble(),
    lon: (j['lon'] as num?)?.toDouble(),
    loggedAt: j['loggedAt'] is String
        ? DateTime.tryParse(j['loggedAt'] as String)
        : null,
    cityId: (j['cityId'] as String?)?.isEmpty == true
        ? null
        : j['cityId'] as String?,
  );
}

/// Structured sections separating Domestic vs International documents cleanly.
enum TripDocSection {
  // Domestic
  identity('Identity & Travel IDs', true),
  eventPapers('Invites, Passes & Letters', false),
  healthDomestic('Health & Insurance', true),
  vehicle('Vehicle & Road Papers', true),
  // International
  passport('Passport & Validity', true),
  visa('Visa & Immigration', true),
  healthIntl('Health, Insurance & Vaccines', true),
  forex('Forex, Cards & eSIM', true),
  drivingIntl('Driving & Permits', false),
  // Shared
  other('Other Attachments', false);

  const TripDocSection(this.label, this.defaultSensitive);
  final String label;
  final bool defaultSensitive;

  static List<TripDocSection> forTrip({
    required TripScope scope,
    required TripPurpose purpose,
  }) {
    if (scope == TripScope.international) {
      return const [
        TripDocSection.passport,
        TripDocSection.visa,
        TripDocSection.healthIntl,
        TripDocSection.forex,
        TripDocSection.drivingIntl,
        TripDocSection.eventPapers,
        TripDocSection.other,
      ];
    }
    return [
      TripDocSection.identity,
      TripDocSection.eventPapers,
      TripDocSection.healthDomestic,
      if (purpose == TripPurpose.roadTrip) TripDocSection.vehicle,
      TripDocSection.other,
    ];
  }
}

/// Metadata attached to a document slot (reference number, expiry, note, lock).
@immutable
class TripDocMeta {
  const TripDocMeta({
    this.refNumber,
    this.expiry,
    this.note,
    this.sensitive = false,
  });

  final String? refNumber;
  final DateTime? expiry;
  final String? note;
  final bool sensitive;

  TripDocMeta copyWith({
    String? Function()? refNumber,
    DateTime? Function()? expiry,
    String? Function()? note,
    bool? sensitive,
  }) => TripDocMeta(
    refNumber: refNumber == null ? this.refNumber : refNumber(),
    expiry: expiry == null ? this.expiry : expiry(),
    note: note == null ? this.note : note(),
    sensitive: sensitive ?? this.sensitive,
  );

  Map<String, dynamic> toJson() => {
    if (refNumber != null) 'refNumber': refNumber,
    if (expiry != null) 'expiry': expiry!.toIso8601String(),
    if (note != null) 'note': note,
    'sensitive': sensitive,
  };

  factory TripDocMeta.fromJson(Map<String, dynamic> j) => TripDocMeta(
    refNumber: j['refNumber'] as String?,
    expiry: j['expiry'] is String
        ? DateTime.tryParse(j['expiry'] as String)
        : null,
    note: j['note'] as String?,
    sensitive: j['sensitive'] == true,
  );
}

/// Masks sensitive ID/Passport/PNR strings while locked or in previews.
String maskSensitiveValue(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  if (clean.length <= 4) return '•' * clean.length;
  final tail = clean.substring(clean.length - 4);
  return '•••• $tail';
}

/// Categories in the unified multi-file Attachments Hub.
enum TripAttachmentCategory {
  ticket('Ticket'),
  stay('Stay / Venue'),
  invite('Invite / Event'),
  identity('ID / Legal'),
  health('Health / Insurance'),
  receipt('Bill / Receipt'),
  qrPass('QR / Pass'),
  note('Note'),
  other('Other');

  const TripAttachmentCategory(this.label);
  final String label;

  static TripAttachmentCategory from(String? v) =>
      values.where((c) => c.name == v).firstOrNull ??
      TripAttachmentCategory.other;
}

/// Structured purpose-tailored document slot template.
@immutable
class StructuredDocSlot {
  const StructuredDocSlot({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.section,
    this.isSensitiveDefault = false,
  });

  final String key;
  final String title;
  final String subtitle;
  final TripDocSection section;
  final bool isSensitiveDefault;
}

/// Curated document slots grouped properly for Domestic vs International AND
/// adapted to the trip's purpose (wedding invites, work letters, RC/PUC, etc.).
List<StructuredDocSlot> structuredDocsForTrip({
  required TripScope scope,
  required TripPurpose purpose,
  List<String> customDocs = const [],
}) {
  final slots = <StructuredDocSlot>[];

  if (scope == TripScope.international) {
    slots.addAll(const [
      StructuredDocSlot(
        key: 'passport',
        title: 'Passport',
        subtitle: '6+ months validity past return date',
        section: TripDocSection.passport,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'visa',
        title: 'Visa / e-Visa',
        subtitle: 'Approval PDF & printed immigration copy',
        section: TripDocSection.visa,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'immigration_proof',
        title: 'Return ticket & stay proof',
        subtitle: 'Immigration desk backup',
        section: TripDocSection.visa,
      ),
      StructuredDocSlot(
        key: 'intl_insurance',
        title: 'Travel & medical insurance',
        subtitle: 'Policy PDF & 24×7 helpline',
        section: TripDocSection.healthIntl,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'vaccination',
        title: 'Vaccination / health cert',
        subtitle: 'Only if required by destination',
        section: TripDocSection.healthIntl,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'forex_esim',
        title: 'Forex, cards & eSIM QR',
        subtitle: 'Card limits, cash slip & SIM QR',
        section: TripDocSection.forex,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'idp',
        title: 'International driving permit',
        subtitle: 'Only if renting a vehicle',
        section: TripDocSection.drivingIntl,
      ),
    ]);
  } else {
    slots.addAll(const [
      StructuredDocSlot(
        key: 'id_proof',
        title: 'ID proof (Aadhaar / PAN / Voter)',
        subtitle: 'Name must match ticket',
        section: TripDocSection.identity,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'driving_licence',
        title: 'Driving licence',
        subtitle: 'For vehicle hire or self-drive',
        section: TripDocSection.identity,
        isSensitiveDefault: true,
      ),
      StructuredDocSlot(
        key: 'insurance',
        title: 'Health / travel insurance',
        subtitle: 'Policy card & helpline',
        section: TripDocSection.healthDomestic,
        isSensitiveDefault: true,
      ),
    ]);
    if (purpose == TripPurpose.roadTrip) {
      slots.addAll(const [
        StructuredDocSlot(
          key: 'vehicle_rc',
          title: 'Vehicle RC & Insurance',
          subtitle: 'Registration & motor cover PDF',
          section: TripDocSection.vehicle,
          isSensitiveDefault: true,
        ),
        StructuredDocSlot(
          key: 'vehicle_puc',
          title: 'PUC certificate',
          subtitle: 'Keep valid copy offline',
          section: TripDocSection.vehicle,
        ),
      ]);
    }
  }

  // Purpose-specific real-life papers.
  switch (purpose) {
    case TripPurpose.wedding:
      slots.add(
        const StructuredDocSlot(
          key: 'wedding_invite',
          title: 'Wedding invitation & venue map',
          subtitle: 'PDF / WhatsApp card for functions & gate entry',
          section: TripDocSection.eventPapers,
        ),
      );
    case TripPurpose.work:
      slots.add(
        const StructuredDocSlot(
          key: 'work_letter',
          title: 'Office ID / event badge / GST sheet',
          subtitle: 'For venue entry & tax invoices',
          section: TripDocSection.eventPapers,
        ),
      );
    case TripPurpose.medical:
      slots.add(
        StructuredDocSlot(
          key: 'medical_reports',
          title: 'Prescriptions & lab reports',
          subtitle: 'Keep locked for privacy',
          section: scope == TripScope.international
              ? TripDocSection.healthIntl
              : TripDocSection.healthDomestic,
          isSensitiveDefault: true,
        ),
      );
    case TripPurpose.pilgrimage:
      slots.add(
        const StructuredDocSlot(
          key: 'darshan_pass',
          title: 'Darshan / aarti / permit pass',
          subtitle: 'QR or booking slip',
          section: TripDocSection.eventPapers,
        ),
      );
    case TripPurpose.event:
      slots.add(
        const StructuredDocSlot(
          key: 'event_pass',
          title: 'Event ticket / QR pass',
          subtitle: 'Entry gate & seating info',
          section: TripDocSection.eventPapers,
        ),
      );
    default:
      if (scope == TripScope.domestic) {
        slots.add(
          const StructuredDocSlot(
            key: 'permits',
            title: 'Permits & passes',
            subtitle: 'Park, trek, monument or ILP permit',
            section: TripDocSection.eventPapers,
          ),
        );
      }
  }

  for (final name in customDocs) {
    final clean = name.trim();
    if (clean.isEmpty) continue;
    slots.add(
      StructuredDocSlot(
        key: 'custom:${clean.toLowerCase()}',
        title: clean,
        subtitle: 'Custom document',
        section: TripDocSection.other,
      ),
    );
  }
  return slots;
}

/// Kind of live transit check-in prompt raised during an active trip.
enum TripTransitKind {
  cab('Cab / Auto'),
  metro('Metro'),
  fuel('Fuel'),
  toll('Toll / Parking');

  const TripTransitKind(this.label);
  final String label;

  static TripTransitKind from(String? v) =>
      values.where((k) => k.name == v).firstOrNull ?? TripTransitKind.cab;
}

enum TripTransitPromptStatus {
  pending,
  logged,
  dismissed;

  static TripTransitPromptStatus from(String? v) =>
      values.where((s) => s.name == v).firstOrNull ??
      TripTransitPromptStatus.pending;
}

/// A contextual live-trip prompt ("Looks like you took a cab — add the bill?"
/// or "Used the metro? Scan your ticket"). Always editable & dismissible.
@immutable
class TripTransitPrompt {
  const TripTransitPrompt({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.at,
    this.source = 'movement',
    this.amount,
    this.fromPlace,
    this.toPlace,
    this.operatorName,
    this.status = TripTransitPromptStatus.pending,
  });

  final String id;
  final TripTransitKind kind;
  final String title;
  final String subtitle;
  final DateTime at;

  /// `'sms'`, `'movement'`, or `'manual'`.
  final String source;
  final double? amount;
  final String? fromPlace;
  final String? toPlace;
  final String? operatorName;
  final TripTransitPromptStatus status;

  TripTransitPrompt copyWith({
    String? title,
    String? subtitle,
    double? Function()? amount,
    String? Function()? fromPlace,
    String? Function()? toPlace,
    String? Function()? operatorName,
    TripTransitPromptStatus? status,
  }) => TripTransitPrompt(
    id: id,
    kind: kind,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    at: at,
    source: source,
    amount: amount == null ? this.amount : amount(),
    fromPlace: fromPlace == null ? this.fromPlace : fromPlace(),
    toPlace: toPlace == null ? this.toPlace : toPlace(),
    operatorName: operatorName == null ? this.operatorName : operatorName(),
    status: status ?? this.status,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'subtitle': subtitle,
    'at': at.toIso8601String(),
    'source': source,
    if (amount != null) 'amount': amount,
    if (fromPlace != null) 'fromPlace': fromPlace,
    if (toPlace != null) 'toPlace': toPlace,
    if (operatorName != null) 'operatorName': operatorName,
    'status': status.name,
  };

  factory TripTransitPrompt.fromJson(Map<String, dynamic> j) =>
      TripTransitPrompt(
        id: '${j['id'] ?? ''}',
        kind: TripTransitKind.from(j['kind'] as String?),
        title: '${j['title'] ?? ''}',
        subtitle: '${j['subtitle'] ?? ''}',
        at:
            DateTime.tryParse('${j['at'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        source: '${j['source'] ?? 'movement'}',
        amount: (j['amount'] as num?)?.toDouble(),
        fromPlace: j['fromPlace'] as String?,
        toPlace: j['toPlace'] as String?,
        operatorName: j['operatorName'] as String?,
        status: TripTransitPromptStatus.from(j['status'] as String?),
      );
}
