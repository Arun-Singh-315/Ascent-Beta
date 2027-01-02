import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';
import 'booking_service.dart';
import 'doc_validation.dart';
import 'intl_country_info.dart';
import 'ticket_parser.dart';
import 'trip_purpose.dart';

export 'booking_service.dart' show ascentDocNotePrefix, isDocBooking;
export 'intl_country_info.dart'
    show CountryTravelInfo, detectCountryInfo, placeMatchesCity;
export 'trip_purpose.dart';

/// Passport validity check against the trip return date (6-month rule).
enum PassportValidity { unknown, expired, underSixMonths, valid }

/// Domestic vs International trip lifecycle. Drives which setup cycle runs
/// before the common Tickets · Hotels · Docs hub.
enum TripScope {
  domestic,
  international;

  static TripScope from(String? v) =>
      v == 'international' ? TripScope.international : TripScope.domestic;
}

/// Visa state captured on the International Prep screen.
enum VisaState {
  unknown,
  needToApply,
  haveIt,
  onArrival,
  visaFree;

  static VisaState from(String? v) => switch (v) {
    'needToApply' => VisaState.needToApply,
    'haveIt' => VisaState.haveIt,
    'onArrival' => VisaState.onArrival,
    'visaFree' => VisaState.visaFree,
    _ => VisaState.unknown,
  };

  String get label => switch (this) {
    VisaState.unknown => 'Not chosen yet',
    VisaState.needToApply => 'Need to apply',
    VisaState.haveIt => 'Already have visa',
    VisaState.onArrival => 'Visa on arrival',
    VisaState.visaFree => 'Visa-free',
  };

  bool get isReady =>
      this == VisaState.haveIt ||
      this == VisaState.onArrival ||
      this == VisaState.visaFree;
}

/// One curated document item in a trip's offline Documents folder.
@immutable
class TripDocItem {
  const TripDocItem({
    required this.key,
    required this.title,
    required this.subtitle,
    this.isCustom = false,
  });

  final String key;
  final String title;
  final String subtitle;
  final bool isCustom;
}

/// One transport leg implied by adjacent cities in [TripItinerary.routeCities].
@immutable
class TripLegSlot {
  const TripLegSlot({
    required this.index,
    required this.from,
    required this.to,
  });

  final int index;
  final String from;
  final String to;

  String get key => 'leg:$index:${from.toLowerCase()}->${to.toLowerCase()}';
  String get label => '$from → $to';
}

/// One city stay slot implied by [TripItinerary.stops]. Uses [index] so
/// revisiting the same city (e.g. Delhi → Rishikesh → Delhi) tracks each stay
/// independently.
@immutable
class TripStaySlot {
  const TripStaySlot({
    required this.index,
    required this.city,
    this.isReturnStop = false,
  });

  final int index;
  final String city;
  final bool isReturnStop;

  String get key => 'stay:$index:${city.toLowerCase()}';
}

const domesticDocTemplates = <TripDocItem>[
  TripDocItem(
    key: 'id_proof',
    title: 'ID proof',
    subtitle: 'Aadhaar, PAN or Voter ID (match ticket name)',
  ),
  TripDocItem(
    key: 'driving_licence',
    title: 'Driving licence',
    subtitle: 'Needed if renting a bike or car',
  ),
  TripDocItem(
    key: 'permits',
    title: 'Permits & passes',
    subtitle: 'Trek, national park, temple or inner-line permit',
  ),
  TripDocItem(
    key: 'insurance',
    title: 'Travel / medical insurance',
    subtitle: 'Policy PDF or emergency helpline card',
  ),
];

const internationalDocTemplates = <TripDocItem>[
  TripDocItem(
    key: 'passport',
    title: 'Passport',
    subtitle: 'Check 6+ months validity beyond return date',
  ),
  TripDocItem(
    key: 'visa',
    title: 'Visa / e-Visa',
    subtitle: 'Approval PDF & printed immigration copy',
  ),
  TripDocItem(
    key: 'intl_insurance',
    title: 'Travel & medical insurance',
    subtitle: 'Policy number, coverage & emergency contact',
  ),
  TripDocItem(
    key: 'forex_esim',
    title: 'Forex, cards & eSIM',
    subtitle: 'Intl. spend limits enabled & SIM QR saved',
  ),
  TripDocItem(
    key: 'vaccination',
    title: 'Vaccination / health cert',
    subtitle: 'Only if required by destination country',
  ),
  TripDocItem(
    key: 'idp',
    title: 'International driving permit',
    subtitle: 'Required if renting a vehicle abroad',
  ),
];

/// DST-safe calendar-day difference between two dates (`end - start`).
int calendarDays(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

/// Persistent structured multi-city & international itinerary metadata per trip.
/// Stored in SharedPreferences per tripId (zero Drift migration needed).
@immutable
class TripItinerary {
  const TripItinerary({
    required this.tripId,
    this.scope = TripScope.domestic,
    this.purpose = TripPurpose.vacation,
    this.startCity = '',
    this.stops = const [],
    this.roundTrip = true,
    this.visaState = VisaState.unknown,
    this.passportExpiry,
    this.emergencyNumber,
    this.legLinks = const {},
    this.stayLinks = const {},
    this.vaultDocLinks = const {},
    this.skippedLegs = const {},
    this.skippedStays = const {},
    this.unlinkedLegs = const {},
    this.unlinkedStays = const {},
    this.checkedDocs = const {},
    this.skippedDocs = const {},
    this.customDocs = const [],
    // Travel 3.0 fields (all optional & backward-compatible):
    this.startedAt,
    this.watchEnabled = false,
    this.lockedDocSections = const {},
    this.lockedDocKeys = const {},
    this.docMeta = const {},
    this.prepItems = const [],
    this.customLists = const [],
    this.dismissedSuggestions = const {},
    this.events = const [],
    this.transitPrompts = const [],
    this.attachmentCategories = const {},
    this.attachmentLocks = const {},
    this.attachmentNotes = const {},
    // Guided flow v4 fields (all optional & backward-compatible):
    this.skippedSteps = const {},
    this.onwardCity = '',
    this.localPlanNote = '',
    this.remindOnArrival = false,
    this.carryPhysicalIdReminder = true,
    this.unlockedDocOverrides = const {},
    this.cityChapters = const [],
    this.currencyCode = 'INR',
    this.fxRateToInr,
    this.isDraft = false,
  });

  final String tripId;
  final TripScope scope;

  /// Why you're travelling (vacation, wedding, work, family, medical, etc.).
  final TripPurpose purpose;

  /// Starting city selected in Step 2 (e.g. `Bhopal`).
  final String startCity;

  /// Ordered destination stops added one by one in Step 2 (e.g. `['Delhi', 'Rishikesh', 'Delhi']`).
  final List<String> stops;

  /// Whether the traveller returns to [startCity] after the final stop.
  final bool roundTrip;

  /// Visa readiness captured during the International Prep cycle.
  final VisaState visaState;

  /// Optional passport expiry date for the automatic 6-month rule check.
  final DateTime? passportExpiry;

  /// Optional manual emergency number override (otherwise auto-detected offline).
  final String? emergencyNumber;

  /// Manual override links when a ticket/hotel PDF uses an unusual name/code.
  final Map<String, String> legLinks;
  final Map<String, String> stayLinks;

  /// Links from Travel document slot (`docKey`) to a saved Vault item (`id`).
  final Map<String, int> vaultDocLinks;

  final Set<String> skippedLegs;
  final Set<String> skippedStays;
  final Set<String> unlinkedLegs;
  final Set<String> unlinkedStays;
  final Set<String> checkedDocs;
  final Set<String> skippedDocs;
  final List<String> customDocs;

  /// Explicit moment user tapped **Start trip**. Null until confirmed.
  final DateTime? startedAt;

  /// Opt-in live watch (periodic movement + cab/metro check-in prompts).
  final bool watchEnabled;

  /// Document section names (`TripDocSection.name`) explicitly locked via Vault auth.
  final Set<String> lockedDocSections;

  /// Individual document keys explicitly locked via Vault auth.
  final Set<String> lockedDocKeys;

  /// Editable metadata (ref no., expiry, note, sensitivity) per document key.
  final Map<String, TripDocMeta> docMeta;

  /// User-first prep/packing items (zero forced 10-chip dumps).
  final List<TripPrepItem> prepItems;

  /// User-created extra checklists (e.g. Shopping, Work gear, Carry-on).
  final List<TripCustomList> customLists;

  /// Suggestion keys user skipped so Ascent advances to the next suggestion.
  final Set<String> dismissedSuggestions;

  /// Purpose-aware schedule entries (wedding functions, meetings, appointments, etc.).
  final List<TripEventItem> events;

  /// Live cab/metro/fuel/toll check-in prompts.
  final List<TripTransitPrompt> transitPrompts;

  /// Custom attachment category tag per bookingId (`TripAttachmentCategory.name`).
  final Map<String, String> attachmentCategories;

  /// Individual attachment bookingIds marked sensitive (require Vault auth).
  final Set<String> attachmentLocks;

  /// Short editable note per attachment bookingId.
  final Map<String, String> attachmentNotes;

  /// Guided setup step keys the user explicitly skipped (shown in Checklist
  /// and gently reminded until completed).
  final Set<String> skippedSteps;

  /// Optional onward destination when not returning home (e.g. `Bengaluru`
  /// for a multi-city `Mumbai → Bengaluru` leg).
  final String onwardCity;

  /// Optional local arrival cab/metro note captured in Chapter 3.
  final String localPlanNote;

  /// Whether to send a gentle check-in when the trip's arrival day begins.
  final bool remindOnArrival;

  /// Remind the day before departure to carry physical Government ID.
  final bool carryPhysicalIdReminder;

  /// Explicit overrides when the user intentionally unlocks a default-locked
  /// Government ID slot.
  final Set<String> unlockedDocOverrides;

  /// Ordered city/stop chapters (supports 1-day no-hotel, multi-day multi-hotel,
  /// and multi-city Active → Done/Locked snapshots).
  final List<TripCityChapter> cityChapters;

  /// True when launched as a local roaming / quick outing (no arrive, stay,
  /// or depart tickets expected).
  bool get isQuickOuting =>
      skippedSteps.contains('arrive') &&
      skippedSteps.contains('stay') &&
      skippedSteps.contains('depart');

  /// Trip spending display currency (e.g. `INR`, `USD`, `AED`, `THB`, `EUR`).
  final String currencyCode;

  /// Optional offline conversion rate (`1 currency unit = fxRateToInr INR`).
  final double? fxRateToInr;

  /// True while created mid-wizard before final confirmation so Travel Hub
  /// marks unfinalized plans clearly as `Draft` instead of ghost trips.
  final bool isDraft;

  /// The currently active city chapter (or first non-done chapter if none marked active).
  TripCityChapter? get activeCityChapter {
    if (cityChapters.isEmpty) return null;
    return cityChapters.where((c) => c.isActive).firstOrNull ??
        cityChapters.where((c) => !c.isDone).firstOrNull ??
        cityChapters.last;
  }

  /// Effective lock check: Government IDs auto-lock by default unless the
  /// user explicitly unlocks them via [unlockedDocOverrides].
  bool isDocLocked(StructuredDocSlot slot) => isSlotEffectivelyLocked(
    slot: slot,
    lockedDocKeys: lockedDocKeys,
    lockedDocSections: lockedDocSections,
    unlockedDocOverrides: unlockedDocOverrides,
    metaSensitive: docMeta[slot.key]?.sensitive == true,
  );

  /// Pending cab / metro / fuel / toll check-in prompts awaiting action.
  List<TripTransitPrompt> get pendingTransitPrompts => [
    for (final p in transitPrompts)
      if (p.status == TripTransitPromptStatus.pending) p,
  ];

  /// Checks passport expiry relative to [refDate] (trip return date, or today).
  PassportValidity passportValidity(DateTime refDate) {
    final exp = passportExpiry;
    if (exp == null) return PassportValidity.unknown;
    final e = DateTime(exp.year, exp.month, exp.day);
    final r = DateTime(refDate.year, refDate.month, refDate.day);
    if (e.isBefore(r)) return PassportValidity.expired;
    final sixMonthsAfter = DateTime(r.year, r.month + 6, r.day);
    if (e.isBefore(sixMonthsAfter)) return PassportValidity.underSixMonths;
    return PassportValidity.valid;
  }

  /// Auto-detected offline country info (currency, emergency #, timezone, visa tip).
  CountryTravelInfo? countryInfo(String tripName) =>
      detectCountryInfo([...stops, tripName]);

  /// Best local emergency number for this trip (manual override → detected → India 112).
  String resolvedEmergencyNumber(String tripName) {
    final custom = emergencyNumber?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (isInternational) {
      return countryInfo(tripName)?.emergencyNumber ?? '112';
    }
    return '112';
  }

  bool get isInternational => scope == TripScope.international;

  /// Ordered city sequence built directly from structured fields (no parsing).
  List<String> get routeCities {
    final start = startCity.trim();
    final cleanStops = [
      for (final s in stops)
        if (s.trim().isNotEmpty) s.trim(),
    ];
    if (start.isEmpty) return cleanStops;
    return [
      start,
      ...cleanStops,
      if (roundTrip && cleanStops.isNotEmpty) start,
    ];
  }

  bool get hasRoute => routeCities.length >= 2;
  bool get isMultiCity => expectedLegs.length > 2 || staySlots.length > 1;

  /// Transport legs formed by pairing adjacent cities in [routeCities].
  List<TripLegSlot> get expectedLegs => [
    for (var i = 0; i + 1 < routeCities.length; i++)
      TripLegSlot(index: i, from: routeCities[i], to: routeCities[i + 1]),
  ];

  /// Independent hotel/stay slots for every stop in [stops].
  /// Revisiting the same city (e.g. Delhi → Rishikesh → Delhi) yields
  /// separate stay slots (`Delhi`, `Rishikesh`, `Delhi (return stay)`).
  List<TripStaySlot> get staySlots {
    final seen = <String, int>{};
    final out = <TripStaySlot>[];
    for (final raw in stops) {
      final city = raw.trim();
      if (city.isEmpty) continue;
      final norm = city.toLowerCase();
      final count = (seen[norm] ?? 0) + 1;
      seen[norm] = count;
      out.add(
        TripStaySlot(index: out.length, city: city, isReturnStop: count > 1),
      );
    }
    return out;
  }

  /// Active document checklist: curated Domestic or International + custom docs.
  List<TripDocItem> get docs => [
    ...(isInternational ? internationalDocTemplates : domesticDocTemplates),
    for (final name in customDocs)
      TripDocItem(
        key: 'custom:${name.trim().toLowerCase()}',
        title: name.trim(),
        subtitle: 'Custom document',
        isCustom: true,
      ),
  ];

  /// Human-readable route chain, e.g. `"Bhopal → Delhi → Rishikesh → Delhi → Bhopal"`.
  String get routeLine => routeCities.join(' → ');

  /// Unified readiness counts across legs, per-city stays, and documents.
  /// Shared by Bookings v2, Trip Home, and Home Header so numbers never drift.
  ({
    int legsDone,
    int legsTotal,
    int staysDone,
    int staysTotal,
    int docsDone,
    int docsTotal,
    bool allReady,
  })
  readiness(List<BookingView> bookings, {bool needsStay = true}) {
    final legs = expectedLegs;
    final matchedLegs = matchLegs(
      legs,
      bookings,
      links: legLinks,
      unlinked: unlinkedLegs,
    );
    final legsDone = legs
        .where(
          (l) => matchedLegs.containsKey(l.key) || skippedLegs.contains(l.key),
        )
        .length;

    final stays = needsStay ? staySlots : const <TripStaySlot>[];
    final matchedStays = matchStays(
      stays,
      bookings,
      links: stayLinks,
      unlinked: unlinkedStays,
    );
    final staysDone = stays
        .where(
          (s) =>
              matchedStays.containsKey(s.key) || skippedStays.contains(s.key),
        )
        .length;

    final activeDocs = docs;
    final docsDone = activeDocs.where((d) {
      final hasFile =
          (matchDocBooking(d.key, bookings)?.files.isNotEmpty) ?? false;
      final inVault = vaultDocLinks.containsKey(d.key);
      final visaReady = d.key == 'visa' && visaState.isReady;
      return hasFile ||
          inVault ||
          visaReady ||
          checkedDocs.contains(d.key) ||
          skippedDocs.contains(d.key);
    }).length;

    final allReady =
        legsDone >= legs.length &&
        staysDone >= stays.length &&
        docsDone >= activeDocs.length;

    return (
      legsDone: legsDone,
      legsTotal: legs.length,
      staysDone: staysDone,
      staysTotal: stays.length,
      docsDone: docsDone,
      docsTotal: activeDocs.length,
      allReady: allReady,
    );
  }

  /// Concise single-line readiness summary for headers and cards.
  String readinessLine(List<BookingView> bookings) {
    final r = readiness(bookings);
    final parts = <String>[
      if (r.legsTotal > 0) 'Tickets ${r.legsDone}/${r.legsTotal}',
      if (r.staysTotal > 0) 'Hotels ${r.staysDone}/${r.staysTotal}',
      'Docs ${r.docsDone}/${r.docsTotal}',
    ];
    return parts.join(' · ');
  }

  TripItinerary copyWith({
    TripScope? scope,
    TripPurpose? purpose,
    String? startCity,
    List<String>? stops,
    bool? roundTrip,
    VisaState? visaState,
    DateTime? passportExpiry,
    bool clearPassportExpiry = false,
    String? emergencyNumber,
    Map<String, String>? legLinks,
    Map<String, String>? stayLinks,
    Map<String, int>? vaultDocLinks,
    Set<String>? skippedLegs,
    Set<String>? skippedStays,
    Set<String>? unlinkedLegs,
    Set<String>? unlinkedStays,
    Set<String>? checkedDocs,
    Set<String>? skippedDocs,
    List<String>? customDocs,
    DateTime? startedAt,
    bool clearStartedAt = false,
    bool? watchEnabled,
    Set<String>? lockedDocSections,
    Set<String>? lockedDocKeys,
    Map<String, TripDocMeta>? docMeta,
    List<TripPrepItem>? prepItems,
    List<TripCustomList>? customLists,
    Set<String>? dismissedSuggestions,
    List<TripEventItem>? events,
    List<TripTransitPrompt>? transitPrompts,
    Map<String, String>? attachmentCategories,
    Set<String>? attachmentLocks,
    Map<String, String>? attachmentNotes,
    Set<String>? skippedSteps,
    String? onwardCity,
    String? localPlanNote,
    bool? remindOnArrival,
    bool? carryPhysicalIdReminder,
    Set<String>? unlockedDocOverrides,
    List<TripCityChapter>? cityChapters,
    String? currencyCode,
    double? Function()? fxRateToInr,
    bool? isDraft,
  }) => TripItinerary(
    tripId: tripId,
    scope: scope ?? this.scope,
    purpose: purpose ?? this.purpose,
    startCity: startCity ?? this.startCity,
    stops: stops ?? this.stops,
    roundTrip: roundTrip ?? this.roundTrip,
    visaState: visaState ?? this.visaState,
    passportExpiry: clearPassportExpiry
        ? null
        : (passportExpiry ?? this.passportExpiry),
    emergencyNumber: emergencyNumber ?? this.emergencyNumber,
    legLinks: legLinks ?? this.legLinks,
    stayLinks: stayLinks ?? this.stayLinks,
    vaultDocLinks: vaultDocLinks ?? this.vaultDocLinks,
    skippedLegs: skippedLegs ?? this.skippedLegs,
    skippedStays: skippedStays ?? this.skippedStays,
    unlinkedLegs: unlinkedLegs ?? this.unlinkedLegs,
    unlinkedStays: unlinkedStays ?? this.unlinkedStays,
    checkedDocs: checkedDocs ?? this.checkedDocs,
    skippedDocs: skippedDocs ?? this.skippedDocs,
    customDocs: customDocs ?? this.customDocs,
    startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
    watchEnabled: watchEnabled ?? this.watchEnabled,
    lockedDocSections: lockedDocSections ?? this.lockedDocSections,
    lockedDocKeys: lockedDocKeys ?? this.lockedDocKeys,
    docMeta: docMeta ?? this.docMeta,
    prepItems: prepItems ?? this.prepItems,
    customLists: customLists ?? this.customLists,
    dismissedSuggestions: dismissedSuggestions ?? this.dismissedSuggestions,
    events: events ?? this.events,
    transitPrompts: transitPrompts ?? this.transitPrompts,
    attachmentCategories: attachmentCategories ?? this.attachmentCategories,
    attachmentLocks: attachmentLocks ?? this.attachmentLocks,
    attachmentNotes: attachmentNotes ?? this.attachmentNotes,
    skippedSteps: skippedSteps ?? this.skippedSteps,
    onwardCity: onwardCity ?? this.onwardCity,
    localPlanNote: localPlanNote ?? this.localPlanNote,
    remindOnArrival: remindOnArrival ?? this.remindOnArrival,
    carryPhysicalIdReminder:
        carryPhysicalIdReminder ?? this.carryPhysicalIdReminder,
    unlockedDocOverrides: unlockedDocOverrides ?? this.unlockedDocOverrides,
    cityChapters: cityChapters ?? this.cityChapters,
    currencyCode: currencyCode ?? this.currencyCode,
    fxRateToInr: fxRateToInr == null ? this.fxRateToInr : fxRateToInr(),
    isDraft: isDraft ?? this.isDraft,
  );

  Map<String, dynamic> toJson() => {
    'scope': scope.name,
    'purpose': purpose.name,
    'startCity': startCity,
    'stops': stops,
    'roundTrip': roundTrip,
    'visaState': visaState.name,
    if (passportExpiry != null)
      'passportExpiry': passportExpiry!.toIso8601String(),
    if (emergencyNumber != null && emergencyNumber!.trim().isNotEmpty)
      'emergencyNumber': emergencyNumber!.trim(),
    if (legLinks.isNotEmpty) 'legLinks': legLinks,
    if (stayLinks.isNotEmpty) 'stayLinks': stayLinks,
    if (vaultDocLinks.isNotEmpty) 'vaultDocLinks': vaultDocLinks,
    'skipLegs': skippedLegs.toList(),
    'skipStays': skippedStays.toList(),
    if (unlinkedLegs.isNotEmpty) 'unlinkedLegs': unlinkedLegs.toList(),
    if (unlinkedStays.isNotEmpty) 'unlinkedStays': unlinkedStays.toList(),
    'checkedDocs': checkedDocs.toList(),
    'skipDocs': skippedDocs.toList(),
    'customDocs': customDocs,
    if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
    if (watchEnabled) 'watchEnabled': true,
    if (lockedDocSections.isNotEmpty)
      'lockedDocSections': lockedDocSections.toList(),
    if (lockedDocKeys.isNotEmpty) 'lockedDocKeys': lockedDocKeys.toList(),
    if (docMeta.isNotEmpty)
      'docMeta': {for (final e in docMeta.entries) e.key: e.value.toJson()},
    if (prepItems.isNotEmpty)
      'prepItems': [for (final p in prepItems) p.toJson()],
    if (customLists.isNotEmpty)
      'customLists': [for (final l in customLists) l.toJson()],
    if (dismissedSuggestions.isNotEmpty)
      'dismissedSuggestions': dismissedSuggestions.toList(),
    if (events.isNotEmpty) 'events': [for (final e in events) e.toJson()],
    if (transitPrompts.isNotEmpty)
      'transitPrompts': [for (final p in transitPrompts) p.toJson()],
    if (attachmentCategories.isNotEmpty)
      'attachmentCategories': attachmentCategories,
    if (attachmentLocks.isNotEmpty) 'attachmentLocks': attachmentLocks.toList(),
    if (attachmentNotes.isNotEmpty) 'attachmentNotes': attachmentNotes,
    if (skippedSteps.isNotEmpty) 'skippedSteps': skippedSteps.toList(),
    if (onwardCity.trim().isNotEmpty) 'onwardCity': onwardCity.trim(),
    if (localPlanNote.trim().isNotEmpty) 'localPlanNote': localPlanNote.trim(),
    if (remindOnArrival) 'remindOnArrival': true,
    if (!carryPhysicalIdReminder) 'carryPhysicalIdReminder': false,
    if (unlockedDocOverrides.isNotEmpty)
      'unlockedDocOverrides': unlockedDocOverrides.toList(),
    if (cityChapters.isNotEmpty)
      'cityChapters': [for (final c in cityChapters) c.toJson()],
    if (currencyCode != 'INR') 'currencyCode': currencyCode,
    if (fxRateToInr != null && fxRateToInr! > 0) 'fxRateToInr': fxRateToInr,
    if (isDraft) 'isDraft': true,
  };

  factory TripItinerary.fromJson(String tripId, Map<String, dynamic> j) {
    var startCity = '${j['startCity'] ?? ''}';
    var stops = [for (final x in (j['stops'] as List? ?? const [])) '$x'];
    var roundTrip = j['roundTrip'] as bool? ?? true;

    // Back-compat migration for early v1 records that stored a flat `route` list.
    if (startCity.isEmpty && stops.isEmpty && j['route'] is List) {
      final legacy = [
        for (final x in (j['route'] as List)) '$x'.trim(),
      ].where((s) => s.isNotEmpty).toList();
      if (legacy.length >= 3 &&
          legacy.first.toLowerCase() == legacy.last.toLowerCase()) {
        startCity = legacy.first;
        stops = legacy.sublist(1, legacy.length - 1);
        roundTrip = true;
      } else if (legacy.length >= 2) {
        startCity = legacy.first;
        stops = legacy.sublist(1);
        roundTrip = false;
      } else if (legacy.length == 1) {
        stops = legacy;
        roundTrip = false;
      }
    }

    return TripItinerary(
      tripId: tripId,
      scope: TripScope.from(j['scope'] as String?),
      purpose: TripPurpose.from(j['purpose'] as String?),
      startCity: startCity,
      stops: stops,
      roundTrip: roundTrip,
      visaState: VisaState.from(j['visaState'] as String?),
      passportExpiry: j['passportExpiry'] is String
          ? DateTime.tryParse(j['passportExpiry'] as String)
          : null,
      emergencyNumber: j['emergencyNumber'] as String?,
      legLinks: {
        if (j['legLinks'] is Map)
          for (final e in (j['legLinks'] as Map).entries)
            '${e.key}': '${e.value}',
      },
      stayLinks: {
        if (j['stayLinks'] is Map)
          for (final e in (j['stayLinks'] as Map).entries)
            '${e.key}': '${e.value}',
      },
      vaultDocLinks: {
        if (j['vaultDocLinks'] is Map)
          for (final e in (j['vaultDocLinks'] as Map).entries)
            if (int.tryParse('${e.value}') != null)
              '${e.key}': int.parse('${e.value}'),
      },
      skippedLegs: {for (final x in (j['skipLegs'] as List? ?? const [])) '$x'},
      skippedStays: {
        for (final x in (j['skipStays'] as List? ?? const [])) '$x',
      },
      unlinkedLegs: {
        for (final x in (j['unlinkedLegs'] as List? ?? const [])) '$x',
      },
      unlinkedStays: {
        for (final x in (j['unlinkedStays'] as List? ?? const [])) '$x',
      },
      checkedDocs: {
        for (final x in (j['checkedDocs'] as List? ?? const [])) '$x',
      },
      skippedDocs: {for (final x in (j['skipDocs'] as List? ?? const [])) '$x'},
      customDocs: [
        for (final x in (j['customDocs'] as List? ?? const [])) '$x',
      ],
      startedAt: j['startedAt'] is String
          ? DateTime.tryParse(j['startedAt'] as String)
          : null,
      watchEnabled: j['watchEnabled'] == true,
      lockedDocSections: {
        for (final x in (j['lockedDocSections'] as List? ?? const [])) '$x',
      },
      lockedDocKeys: {
        for (final x in (j['lockedDocKeys'] as List? ?? const [])) '$x',
      },
      docMeta: {
        if (j['docMeta'] is Map)
          for (final e in (j['docMeta'] as Map).entries)
            if (e.value is Map)
              '${e.key}': TripDocMeta.fromJson(
                Map<String, dynamic>.from(e.value as Map),
              ),
      },
      prepItems: [
        for (final x in (j['prepItems'] as List? ?? const []))
          if (x is Map) TripPrepItem.fromJson(Map<String, dynamic>.from(x)),
      ],
      customLists: [
        for (final x in (j['customLists'] as List? ?? const []))
          if (x is Map) TripCustomList.fromJson(Map<String, dynamic>.from(x)),
      ],
      dismissedSuggestions: {
        for (final x in (j['dismissedSuggestions'] as List? ?? const [])) '$x',
      },
      events: [
        for (final x in (j['events'] as List? ?? const []))
          if (x is Map) TripEventItem.fromJson(Map<String, dynamic>.from(x)),
      ],
      transitPrompts: [
        for (final x in (j['transitPrompts'] as List? ?? const []))
          if (x is Map)
            TripTransitPrompt.fromJson(Map<String, dynamic>.from(x)),
      ],
      attachmentCategories: {
        if (j['attachmentCategories'] is Map)
          for (final e in (j['attachmentCategories'] as Map).entries)
            '${e.key}': '${e.value}',
      },
      attachmentLocks: {
        for (final x in (j['attachmentLocks'] as List? ?? const [])) '$x',
      },
      attachmentNotes: {
        if (j['attachmentNotes'] is Map)
          for (final e in (j['attachmentNotes'] as Map).entries)
            '${e.key}': '${e.value}',
      },
      skippedSteps: {
        for (final x in (j['skippedSteps'] as List? ?? const [])) '$x',
      },
      onwardCity: '${j['onwardCity'] ?? ''}',
      localPlanNote: '${j['localPlanNote'] ?? ''}',
      remindOnArrival: j['remindOnArrival'] == true,
      carryPhysicalIdReminder: j['carryPhysicalIdReminder'] != false,
      unlockedDocOverrides: {
        for (final x in (j['unlockedDocOverrides'] as List? ?? const [])) '$x',
      },
      cityChapters: [
        for (final x in (j['cityChapters'] as List? ?? const []))
          if (x is Map) TripCityChapter.fromJson(Map<String, dynamic>.from(x)),
      ],
      currencyCode: (j['currencyCode'] as String?)?.trim().isNotEmpty == true
          ? (j['currencyCode'] as String).trim().toUpperCase()
          : 'INR',
      fxRateToInr: (j['fxRateToInr'] as num?)?.toDouble(),
      isDraft: j['isDraft'] == true,
    );
  }
}

const _itineraryPrefix = 'trip_itinerary_v1_';

/// Prefix stored in `BookingTable.note` to link an offline uploaded PDF/photo
/// directly to a trip document slot (zero Drift migrations required!).
String docNoteTag(String docKey) => '$ascentDocNotePrefix$docKey';

/// Matches each [TripLegSlot] to the best available transport booking without
/// reusing the same booking twice. Manual [links] win first, followed by
/// station/airport code & city alias matching chronologically.
Map<String, BookingView> matchLegs(
  List<TripLegSlot> legs,
  List<BookingView> bookings, {
  Map<String, String> links = const {},
  Set<String> unlinked = const {},
}) {
  final pool =
      bookings
          .where(
            (b) =>
                !b.cancelled &&
                (b.kind == BookingKind.train ||
                    b.kind == BookingKind.flight ||
                    b.kind == BookingKind.bus),
          )
          .toList()
        ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final byId = {for (final b in pool) b.id: b};
  final used = <String>{};
  final out = <String, BookingView>{};

  // Pass 1: honor explicit manual links.
  for (final leg in legs) {
    final targetId = links[leg.key];
    final linked = targetId == null ? null : byId[targetId];
    if (linked != null && used.add(linked.id)) {
      out[leg.key] = linked;
    }
  }

  // Pass 2: smart auto-match (exact, word-bounded, station & airport codes).
  // Respect slots the user explicitly unlinked so they don't re-bind instantly.
  for (final leg in legs) {
    if (out.containsKey(leg.key) || unlinked.contains(leg.key)) continue;
    final hit = pool
        .where(
          (b) =>
              !used.contains(b.id) &&
              placeMatchesCity(b.row.fromPlace, leg.from) &&
              placeMatchesCity(b.row.toPlace, leg.to),
        )
        .firstOrNull;
    if (hit != null) {
      used.add(hit.id);
      out[leg.key] = hit;
    }
  }
  return out;
}

/// Matches each [TripStaySlot] independently so revisiting a city (e.g.
/// Delhi night 1 + Delhi night 4) binds chronologically to two separate hotels.
/// Manual [links] win first, followed by city/code/alias matching.
Map<String, BookingView> matchStays(
  List<TripStaySlot> staySlots,
  List<BookingView> bookings, {
  Map<String, String> links = const {},
  Set<String> unlinked = const {},
}) {
  final pool =
      bookings.where((b) => !b.cancelled && b.kind == BookingKind.stay).toList()
        ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final byId = {for (final b in pool) b.id: b};
  final used = <String>{};
  final out = <String, BookingView>{};

  // Pass 1: honor explicit manual links.
  for (final slot in staySlots) {
    final targetId = links[slot.key];
    final linked = targetId == null ? null : byId[targetId];
    if (linked != null && used.add(linked.id)) {
      out[slot.key] = linked;
    }
  }

  // Pass 2: smart auto-match (city, address, title, airport/station code).
  for (final slot in staySlots) {
    if (out.containsKey(slot.key) || unlinked.contains(slot.key)) continue;
    final hit = pool
        .where(
          (b) =>
              !used.contains(b.id) &&
              (placeMatchesCity(b.row.toPlace, slot.city) ||
                  placeMatchesCity(b.row.address, slot.city) ||
                  placeMatchesCity(b.row.title, slot.city)),
        )
        .firstOrNull;
    if (hit != null) {
      used.add(hit.id);
      out[slot.key] = hit;
    }
  }
  return out;
}

/// Finds the offline document booking holding attached PDF/photo files for [docKey].
BookingView? matchDocBooking(String docKey, List<BookingView> bookings) {
  final tag = docNoteTag(docKey);
  return bookings.where((b) => !b.cancelled && b.row.note == tag).firstOrNull;
}

/// Stores and notifies updates to [TripItinerary] records per trip.
class TripItineraryStore {
  TripItineraryStore(this._prefs);
  final SharedPreferences _prefs;

  TripItinerary read(String tripId) {
    final raw = _prefs.getString('$_itineraryPrefix$tripId');
    if (raw == null || raw.isEmpty) return TripItinerary(tripId: tripId);
    try {
      return TripItinerary.fromJson(
        tripId,
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return TripItinerary(tripId: tripId);
    }
  }

  Future<void> save(TripItinerary it) => _prefs.setString(
    '$_itineraryPrefix${it.tripId}',
    jsonEncode(it.toJson()),
  );

  Future<void> delete(String tripId) =>
      _prefs.remove('$_itineraryPrefix$tripId');
}

final tripItineraryStoreProvider = Provider<TripItineraryStore>(
  (ref) => TripItineraryStore(ref.watch(sharedPreferencesProvider)),
);

/// Reactive notifier for a single trip's structured itinerary & prep state.
class TripItineraryNotifier extends Notifier<TripItinerary> {
  TripItineraryNotifier(this.tripId);
  final String tripId;

  @override
  TripItinerary build() => ref.watch(tripItineraryStoreProvider).read(tripId);

  Future<void> _commit(TripItinerary next) async {
    state = next;
    await ref.read(tripItineraryStoreProvider).save(next);
  }

  Future<void> setScope(TripScope scope) =>
      _commit(state.copyWith(scope: scope));

  Future<void> saveStructure({
    required TripScope scope,
    required String startCity,
    required List<String> stops,
    required bool roundTrip,
  }) {
    final cleanStops = [
      for (final s in stops)
        if (s.trim().isNotEmpty) s.trim(),
    ];
    final next = state.copyWith(
      scope: scope,
      startCity: startCity.trim(),
      stops: cleanStops,
      roundTrip: roundTrip,
    );

    // Migrate links/skips/unlinked markers by matching old route/stay semantics
    // onto the new slot keys so reordering/inserting stops doesn't orphan state.
    final oldLegs = state.expectedLegs;
    final newLegs = next.expectedLegs;
    final usedOldLegs = <String>{};
    final legLinks = <String, String>{};
    final skippedLegs = <String>{};
    final unlinkedLegs = <String>{};
    for (final nl in newLegs) {
      TripLegSlot? match;
      for (final ol in oldLegs) {
        if (usedOldLegs.contains(ol.key)) continue;
        if (ol.key == nl.key ||
            (placeMatchesCity(ol.from, nl.from) &&
                placeMatchesCity(ol.to, nl.to))) {
          match = ol;
          break;
        }
      }
      if (match != null) {
        usedOldLegs.add(match.key);
        final linked = state.legLinks[match.key];
        if (linked != null) legLinks[nl.key] = linked;
        if (state.skippedLegs.contains(match.key)) skippedLegs.add(nl.key);
        if (state.unlinkedLegs.contains(match.key)) unlinkedLegs.add(nl.key);
      }
    }

    final oldStays = state.staySlots;
    final newStays = next.staySlots;
    final usedOldStays = <String>{};
    final stayLinks = <String, String>{};
    final skippedStays = <String>{};
    final unlinkedStays = <String>{};
    for (final ns in newStays) {
      TripStaySlot? match;
      for (final os in oldStays) {
        if (usedOldStays.contains(os.key)) continue;
        if (os.key == ns.key || placeMatchesCity(os.city, ns.city)) {
          match = os;
          break;
        }
      }
      if (match != null) {
        usedOldStays.add(match.key);
        final linked = state.stayLinks[match.key];
        if (linked != null) stayLinks[ns.key] = linked;
        if (state.skippedStays.contains(match.key)) skippedStays.add(ns.key);
        if (state.unlinkedStays.contains(match.key)) unlinkedStays.add(ns.key);
      }
    }

    return _commit(
      next.copyWith(
        legLinks: legLinks,
        skippedLegs: skippedLegs,
        unlinkedLegs: unlinkedLegs,
        stayLinks: stayLinks,
        skippedStays: skippedStays,
        unlinkedStays: unlinkedStays,
      ),
    );
  }

  Future<void> setVisaState(VisaState visa) {
    final checked = {...state.checkedDocs};
    final skipped = {...state.skippedDocs};
    if (visa.isReady) {
      checked.add('visa');
      skipped.remove('visa');
    } else if (visa == VisaState.needToApply) {
      checked.remove('visa');
      skipped.remove('visa');
    }
    return _commit(
      state.copyWith(
        visaState: visa,
        checkedDocs: checked,
        skippedDocs: skipped,
      ),
    );
  }

  Future<void> setPassportExpiry(DateTime? date) => _commit(
    date == null
        ? state.copyWith(clearPassportExpiry: true)
        : state.copyWith(
            passportExpiry: DateTime(date.year, date.month, date.day),
          ),
  );

  Future<void> setEmergencyNumber(String? number) =>
      _commit(state.copyWith(emergencyNumber: number?.trim()));

  Future<void> linkLeg(String legKey, String bookingId) {
    final next = Map<String, String>.from(state.legLinks)
      ..removeWhere((_, v) => v == bookingId);
    next[legKey] = bookingId;
    final skipped = {...state.skippedLegs}..remove(legKey);
    final unlinked = {...state.unlinkedLegs}..remove(legKey);
    return _commit(
      state.copyWith(
        legLinks: next,
        skippedLegs: skipped,
        unlinkedLegs: unlinked,
      ),
    );
  }

  Future<void> unlinkLeg(String legKey) {
    final next = Map<String, String>.from(state.legLinks)..remove(legKey);
    final unlinked = {...state.unlinkedLegs}..add(legKey);
    return _commit(state.copyWith(legLinks: next, unlinkedLegs: unlinked));
  }

  Future<void> linkStay(String stayKey, String bookingId) {
    final next = Map<String, String>.from(state.stayLinks)
      ..removeWhere((_, v) => v == bookingId);
    next[stayKey] = bookingId;
    final skipped = {...state.skippedStays}..remove(stayKey);
    final unlinked = {...state.unlinkedStays}..remove(stayKey);
    return _commit(
      state.copyWith(
        stayLinks: next,
        skippedStays: skipped,
        unlinkedStays: unlinked,
      ),
    );
  }

  Future<void> unlinkStay(String stayKey) {
    final next = Map<String, String>.from(state.stayLinks)..remove(stayKey);
    final unlinked = {...state.unlinkedStays}..add(stayKey);
    return _commit(state.copyWith(stayLinks: next, unlinkedStays: unlinked));
  }

  Future<void> linkVaultDoc(String docKey, int vaultItemId) {
    final next = Map<String, int>.from(state.vaultDocLinks)
      ..[docKey] = vaultItemId;
    final checked = {...state.checkedDocs}..add(docKey);
    final skipped = {...state.skippedDocs}..remove(docKey);
    return _commit(
      state.copyWith(
        vaultDocLinks: next,
        checkedDocs: checked,
        skippedDocs: skipped,
      ),
    );
  }

  Future<void> unlinkVaultDoc(String docKey) {
    final next = Map<String, int>.from(state.vaultDocLinks)..remove(docKey);
    final checked = {...state.checkedDocs}..remove(docKey);
    return _commit(state.copyWith(vaultDocLinks: next, checkedDocs: checked));
  }

  Future<void> setDocStatus(String docKey, {bool? checked, bool? skipped}) {
    final nextChecked = {...state.checkedDocs};
    final nextSkipped = {...state.skippedDocs};
    if (checked == true) {
      nextChecked.add(docKey);
      nextSkipped.remove(docKey);
    } else if (checked == false) {
      nextChecked.remove(docKey);
    }
    if (skipped == true) {
      nextSkipped.add(docKey);
      nextChecked.remove(docKey);
    } else if (skipped == false) {
      nextSkipped.remove(docKey);
    }
    return _commit(
      state.copyWith(checkedDocs: nextChecked, skippedDocs: nextSkipped),
    );
  }

  Future<void> toggleLegSkip(String legKey) {
    final next = {...state.skippedLegs};
    if (!next.add(legKey)) next.remove(legKey);
    return _commit(state.copyWith(skippedLegs: next));
  }

  Future<void> toggleStaySkip(String stayKey) {
    final next = {...state.skippedStays};
    if (!next.add(stayKey)) next.remove(stayKey);
    return _commit(state.copyWith(skippedStays: next));
  }

  Future<void> toggleDocChecked(String docKey) {
    final checked = {...state.checkedDocs};
    final skipped = {...state.skippedDocs}..remove(docKey);
    if (!checked.add(docKey)) checked.remove(docKey);
    return _commit(state.copyWith(checkedDocs: checked, skippedDocs: skipped));
  }

  Future<void> toggleDocSkipped(String docKey) {
    final skipped = {...state.skippedDocs};
    final checked = {...state.checkedDocs}..remove(docKey);
    if (!skipped.add(docKey)) skipped.remove(docKey);
    return _commit(state.copyWith(checkedDocs: checked, skippedDocs: skipped));
  }

  Future<void> addCustomDoc(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return Future.value();
    if (state.customDocs.any((d) => d.toLowerCase() == clean.toLowerCase())) {
      return Future.value();
    }
    return _commit(state.copyWith(customDocs: [...state.customDocs, clean]));
  }

  Future<void> removeCustomDoc(String name) {
    final next = state.customDocs.where((d) => d != name).toList();
    final key = 'custom:${name.trim().toLowerCase()}';
    final checked = {...state.checkedDocs}..remove(key);
    final skipped = {...state.skippedDocs}..remove(key);
    final vault = Map<String, int>.from(state.vaultDocLinks)..remove(key);
    return _commit(
      state.copyWith(
        customDocs: next,
        checkedDocs: checked,
        skippedDocs: skipped,
        vaultDocLinks: vault,
      ),
    );
  }

  // ── Travel 3.0 CRUD helpers ────────────────────────────────────────────

  Future<void> setPurpose(TripPurpose purpose) =>
      _commit(state.copyWith(purpose: purpose));

  Future<void> startTrip({DateTime? at, bool watchEnabled = true}) => _commit(
    state.copyWith(startedAt: at ?? DateTime.now(), watchEnabled: watchEnabled),
  );

  Future<void> resetTripStart() =>
      _commit(state.copyWith(clearStartedAt: true, watchEnabled: false));

  Future<void> setWatchEnabled(bool enabled) =>
      _commit(state.copyWith(watchEnabled: enabled));

  Future<void> toggleDocSectionLock(String sectionName) {
    final next = {...state.lockedDocSections};
    if (!next.add(sectionName)) next.remove(sectionName);
    return _commit(state.copyWith(lockedDocSections: next));
  }

  Future<void> toggleDocKeyLock(String docKey) {
    final locked = {...state.lockedDocKeys};
    final unlocked = {...state.unlockedDocOverrides};
    final isGov = isGovernmentIdSlot(docKey);
    final currentlyLocked =
        !unlocked.contains(docKey) && (locked.contains(docKey) || isGov);
    if (currentlyLocked) {
      locked.remove(docKey);
      if (isGov) unlocked.add(docKey);
    } else {
      unlocked.remove(docKey);
      locked.add(docKey);
    }
    return _commit(
      state.copyWith(lockedDocKeys: locked, unlockedDocOverrides: unlocked),
    );
  }

  Future<void> setStepSkipped(String stepKey, {required bool skipped}) {
    final next = {...state.skippedSteps};
    if (skipped) {
      next.add(stepKey);
    } else {
      next.remove(stepKey);
    }
    return _commit(state.copyWith(skippedSteps: next));
  }

  Future<void> setOnwardCity(String city) => _commit(
    state.copyWith(
      onwardCity: city.trim(),
      roundTrip: city.trim().isEmpty ? state.roundTrip : false,
    ),
  );

  Future<void> setLocalTransit({String? note, bool? remindOnArrival}) =>
      _commit(
        state.copyWith(
          localPlanNote: note ?? state.localPlanNote,
          remindOnArrival: remindOnArrival ?? state.remindOnArrival,
        ),
      );

  Future<void> setCarryPhysicalIdReminder(bool enabled) =>
      _commit(state.copyWith(carryPhysicalIdReminder: enabled));

  Future<void> setDocMeta(String docKey, TripDocMeta meta) {
    final next = Map<String, TripDocMeta>.from(state.docMeta)..[docKey] = meta;
    return _commit(state.copyWith(docMeta: next));
  }

  Future<void> addPrepItem(TripPrepItem item) =>
      _commit(state.copyWith(prepItems: [item, ...state.prepItems]));

  Future<void> updatePrepItem(TripPrepItem updated) => _commit(
    state.copyWith(
      prepItems: [
        for (final p in state.prepItems) p.id == updated.id ? updated : p,
      ],
    ),
  );

  Future<void> togglePrepDone(String id) => _commit(
    state.copyWith(
      prepItems: [
        for (final p in state.prepItems)
          p.id == id ? p.copyWith(done: !p.done) : p,
      ],
    ),
  );

  Future<void> removePrepItem(String id) => _commit(
    state.copyWith(
      prepItems: [
        for (final p in state.prepItems)
          if (p.id != id) p,
      ],
    ),
  );

  Future<void> restorePrepItem(TripPrepItem item) {
    if (state.prepItems.any((p) => p.id == item.id)) return Future.value();
    return _commit(state.copyWith(prepItems: [item, ...state.prepItems]));
  }

  Future<void> addCustomList(TripCustomList list) =>
      _commit(state.copyWith(customLists: [...state.customLists, list]));

  Future<void> renameCustomList(String id, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return Future.value();
    return _commit(
      state.copyWith(
        customLists: [
          for (final l in state.customLists)
            l.id == id ? l.copyWith(name: trimmed) : l,
        ],
      ),
    );
  }

  /// Removes a custom list and cascades deletion of its items (use Undo to restore).
  Future<List<TripPrepItem>> removeCustomList(String id) async {
    final removedItems = [
      for (final p in state.prepItems)
        if (p.listId == id) p,
    ];
    await _commit(
      state.copyWith(
        customLists: [
          for (final l in state.customLists)
            if (l.id != id) l,
        ],
        prepItems: [
          for (final p in state.prepItems)
            if (p.listId != id) p,
        ],
      ),
    );
    return removedItems;
  }

  Future<void> restoreCustomList(
    TripCustomList list,
    List<TripPrepItem> items,
  ) {
    final exists = state.customLists.any((l) => l.id == list.id);
    final existingIds = {for (final p in state.prepItems) p.id};
    return _commit(
      state.copyWith(
        customLists: exists ? state.customLists : [...state.customLists, list],
        prepItems: [
          for (final p in items)
            if (!existingIds.contains(p.id)) p,
          ...state.prepItems,
        ],
      ),
    );
  }

  Future<void> addCityChapter(TripCityChapter chapter) {
    final nextStops = {
      ...state.stops,
      if (chapter.city.trim().isNotEmpty) chapter.city.trim(),
    }.toList();
    return _commit(
      state.copyWith(
        cityChapters: [...state.cityChapters, chapter],
        stops: nextStops,
      ),
    );
  }

  Future<void> updateCityChapter(TripCityChapter updated) => _commit(
    state.copyWith(
      cityChapters: [
        for (final c in state.cityChapters) c.id == updated.id ? updated : c,
      ],
    ),
  );

  Future<void> removeCityChapter(String id) => _commit(
    state.copyWith(
      cityChapters: [
        for (final c in state.cityChapters)
          if (c.id != id) c,
      ],
    ),
  );

  Future<void> setActiveCity(String cityId) => _commit(
    state.copyWith(
      cityChapters: [
        for (final c in state.cityChapters)
          c.id == cityId
              ? c.copyWith(status: TripCityStatus.active, locked: false)
              : c.isActive
              ? c.copyWith(status: TripCityStatus.upcoming)
              : c,
      ],
    ),
  );

  /// Marks [cityId] done & locked as a fixed snapshot, activates the next
  /// upcoming city chapter (if any), and optionally carries open checklist
  /// items forward to that next city.
  Future<TripCityChapter?> completeCityAndAdvance(
    String cityId, {
    bool carryOpenItems = true,
  }) async {
    final list = state.cityChapters;
    final idx = list.indexWhere((c) => c.id == cityId);
    if (idx < 0) return null;
    TripCityChapter? nextCity;
    for (var i = idx + 1; i < list.length; i++) {
      if (!list[i].isDone) {
        nextCity = list[i];
        break;
      }
    }
    final now = DateTime.now();
    final updatedChapters = [
      for (final c in list)
        if (c.id == cityId)
          c.copyWith(
            status: TripCityStatus.done,
            locked: true,
            completedAt: () => now,
          )
        else if (nextCity != null && c.id == nextCity.id)
          c.copyWith(status: TripCityStatus.active, locked: false)
        else
          c,
    ];
    final updatedPrep = (carryOpenItems && nextCity != null)
        ? [
            for (final p in state.prepItems)
              if (p.cityId == cityId && !p.done)
                p.copyWith(cityId: () => nextCity!.id)
              else
                p,
          ]
        : state.prepItems;
    await _commit(
      state.copyWith(cityChapters: updatedChapters, prepItems: updatedPrep),
    );
    return nextCity;
  }

  /// Deliberately unlocks a previously completed/locked city snapshot so the
  /// user can make corrections without risking accidental edits.
  Future<void> unlockCityChapter(String cityId) => _commit(
    state.copyWith(
      cityChapters: [
        for (final c in state.cityChapters)
          c.id == cityId
              ? c.copyWith(status: TripCityStatus.active, locked: false)
              : c,
      ],
    ),
  );

  Future<void> setCurrency(String code, {double? fxRateToInr}) => _commit(
    state.copyWith(
      currencyCode: code.trim().toUpperCase().isEmpty
          ? 'INR'
          : code.trim().toUpperCase(),
      fxRateToInr: () => fxRateToInr,
    ),
  );

  Future<void> markFinalized() => _commit(state.copyWith(isDraft: false));

  Future<void> dismissSuggestion(String key) => _commit(
    state.copyWith(dismissedSuggestions: {...state.dismissedSuggestions, key}),
  );

  Future<void> resetDismissedSuggestions() =>
      _commit(state.copyWith(dismissedSuggestions: const {}));

  Future<void> addEvent(TripEventItem event) =>
      _commit(state.copyWith(events: [...state.events, event]));

  Future<void> updateEvent(TripEventItem updated) => _commit(
    state.copyWith(
      events: [for (final e in state.events) e.id == updated.id ? updated : e],
    ),
  );

  Future<void> toggleEventDone(String id) => _commit(
    state.copyWith(
      events: [
        for (final e in state.events)
          e.id == id ? e.copyWith(done: !e.done) : e,
      ],
    ),
  );

  Future<void> removeEvent(String id) => _commit(
    state.copyWith(
      events: [
        for (final e in state.events)
          if (e.id != id) e,
      ],
    ),
  );

  Future<void> restoreEvent(TripEventItem event) {
    if (state.events.any((e) => e.id == event.id)) return Future.value();
    return _commit(state.copyWith(events: [...state.events, event]));
  }

  Future<void> upsertTransitPrompt(TripTransitPrompt prompt) {
    final idx = state.transitPrompts.indexWhere((p) => p.id == prompt.id);
    if (idx >= 0) return Future.value();
    return _commit(
      state.copyWith(transitPrompts: [prompt, ...state.transitPrompts]),
    );
  }

  Future<void> setTransitPromptStatus(
    String id,
    TripTransitPromptStatus status,
  ) => _commit(
    state.copyWith(
      transitPrompts: [
        for (final p in state.transitPrompts)
          p.id == id ? p.copyWith(status: status) : p,
      ],
    ),
  );

  Future<void> removeTransitPrompt(String id) => _commit(
    state.copyWith(
      transitPrompts: [
        for (final p in state.transitPrompts)
          if (p.id != id) p,
      ],
    ),
  );

  Future<void> setAttachmentMeta({
    required String bookingId,
    String? category,
    bool? locked,
    String? note,
  }) {
    final cats = Map<String, String>.from(state.attachmentCategories);
    if (category != null) cats[bookingId] = category;
    final locks = {...state.attachmentLocks};
    if (locked == true) {
      locks.add(bookingId);
    } else if (locked == false) {
      locks.remove(bookingId);
    }
    final notes = Map<String, String>.from(state.attachmentNotes);
    if (note != null) {
      if (note.trim().isEmpty) {
        notes.remove(bookingId);
      } else {
        notes[bookingId] = note.trim();
      }
    }
    return _commit(
      state.copyWith(
        attachmentCategories: cats,
        attachmentLocks: locks,
        attachmentNotes: notes,
      ),
    );
  }
}

final tripItineraryProvider =
    NotifierProvider.family<TripItineraryNotifier, TripItinerary, String>(
      TripItineraryNotifier.new,
    );
