import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';
import 'booking_service.dart';
import 'ticket_parser.dart';

export 'booking_service.dart' show ascentDocNotePrefix, isDocBooking;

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

/// Persistent structured multi-city & international itinerary metadata per trip.
/// Stored in SharedPreferences per tripId (zero Drift migration needed).
@immutable
class TripItinerary {
  const TripItinerary({
    required this.tripId,
    this.scope = TripScope.domestic,
    this.startCity = '',
    this.stops = const [],
    this.roundTrip = true,
    this.visaState = VisaState.unknown,
    this.skippedLegs = const {},
    this.skippedStays = const {},
    this.checkedDocs = const {},
    this.skippedDocs = const {},
    this.customDocs = const [],
  });

  final String tripId;
  final TripScope scope;

  /// Starting city selected in Step 2 (e.g. `Bhopal`).
  final String startCity;

  /// Ordered destination stops added one by one in Step 2 (e.g. `['Delhi', 'Rishikesh', 'Delhi']`).
  final List<String> stops;

  /// Whether the traveller returns to [startCity] after the final stop.
  final bool roundTrip;

  /// Visa readiness captured during the International Prep cycle.
  final VisaState visaState;

  final Set<String> skippedLegs;
  final Set<String> skippedStays;
  final Set<String> checkedDocs;
  final Set<String> skippedDocs;
  final List<String> customDocs;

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
      TripLegSlot(
        index: i,
        from: routeCities[i],
        to: routeCities[i + 1],
      ),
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
  }) readiness(List<BookingView> bookings) {
    final legs = expectedLegs;
    final matchedLegs = matchLegs(legs, bookings);
    final legsDone = legs
        .where(
          (l) => matchedLegs.containsKey(l.key) || skippedLegs.contains(l.key),
        )
        .length;

    final stays = staySlots;
    final matchedStays = matchStays(stays, bookings);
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
      final visaReady = d.key == 'visa' && visaState.isReady;
      return hasFile ||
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
    String? startCity,
    List<String>? stops,
    bool? roundTrip,
    VisaState? visaState,
    Set<String>? skippedLegs,
    Set<String>? skippedStays,
    Set<String>? checkedDocs,
    Set<String>? skippedDocs,
    List<String>? customDocs,
  }) => TripItinerary(
    tripId: tripId,
    scope: scope ?? this.scope,
    startCity: startCity ?? this.startCity,
    stops: stops ?? this.stops,
    roundTrip: roundTrip ?? this.roundTrip,
    visaState: visaState ?? this.visaState,
    skippedLegs: skippedLegs ?? this.skippedLegs,
    skippedStays: skippedStays ?? this.skippedStays,
    checkedDocs: checkedDocs ?? this.checkedDocs,
    skippedDocs: skippedDocs ?? this.skippedDocs,
    customDocs: customDocs ?? this.customDocs,
  );

  Map<String, dynamic> toJson() => {
    'scope': scope.name,
    'startCity': startCity,
    'stops': stops,
    'roundTrip': roundTrip,
    'visaState': visaState.name,
    'skipLegs': skippedLegs.toList(),
    'skipStays': skippedStays.toList(),
    'checkedDocs': checkedDocs.toList(),
    'skipDocs': skippedDocs.toList(),
    'customDocs': customDocs,
  };

  factory TripItinerary.fromJson(String tripId, Map<String, dynamic> j) {
    var startCity = '${j['startCity'] ?? ''}';
    var stops = [for (final x in (j['stops'] as List? ?? const [])) '$x'];
    var roundTrip = j['roundTrip'] as bool? ?? true;

    // Back-compat migration for early v1 records that stored a flat `route` list.
    if (startCity.isEmpty && stops.isEmpty && j['route'] is List) {
      final legacy = [for (final x in (j['route'] as List)) '$x'.trim()]
          .where((s) => s.isNotEmpty)
          .toList();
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
      startCity: startCity,
      stops: stops,
      roundTrip: roundTrip,
      visaState: VisaState.from(j['visaState'] as String?),
      skippedLegs: {
        for (final x in (j['skipLegs'] as List? ?? const [])) '$x',
      },
      skippedStays: {
        for (final x in (j['skipStays'] as List? ?? const [])) '$x',
      },
      checkedDocs: {
        for (final x in (j['checkedDocs'] as List? ?? const [])) '$x',
      },
      skippedDocs: {
        for (final x in (j['skipDocs'] as List? ?? const [])) '$x',
      },
      customDocs: [
        for (final x in (j['customDocs'] as List? ?? const [])) '$x',
      ],
    );
  }
}

const _itineraryPrefix = 'trip_itinerary_v1_';

/// Prefix stored in `BookingTable.note` to link an offline uploaded PDF/photo
/// directly to a trip document slot (zero Drift migrations required!).
String docNoteTag(String docKey) => '$ascentDocNotePrefix$docKey';

/// Matches each [TripLegSlot] to the best available transport booking without
/// reusing the same booking twice. Exact city matches win; remaining legs stay
/// cleanly `pending` (or `skipped`).
Map<String, BookingView> matchLegs(
  List<TripLegSlot> legs,
  List<BookingView> bookings,
) {
  final pool = bookings
      .where(
        (b) =>
            !b.cancelled &&
            (b.kind == BookingKind.train ||
                b.kind == BookingKind.flight ||
                b.kind == BookingKind.bus),
      )
      .toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final used = <String>{};
  final out = <String, BookingView>{};
  bool cityMatch(String? place, String city) {
    if (place == null || place.trim().isEmpty) return false;
    final p = place.toLowerCase();
    final c = city.toLowerCase();
    return p.contains(c) || c.contains(p);
  }

  for (final leg in legs) {
    final hit = pool
        .where(
          (b) =>
              !used.contains(b.id) &&
              cityMatch(b.row.fromPlace, leg.from) &&
              cityMatch(b.row.toPlace, leg.to),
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
Map<String, BookingView> matchStays(
  List<TripStaySlot> staySlots,
  List<BookingView> bookings,
) {
  final pool = bookings
      .where((b) => !b.cancelled && b.kind == BookingKind.stay)
      .toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final used = <String>{};
  final out = <String, BookingView>{};
  bool stayInCity(BookingView b, String city) {
    final c = city.toLowerCase();
    final hay = [b.row.toPlace ?? '', b.row.title, b.row.address ?? '']
        .join(' ')
        .toLowerCase();
    return hay.contains(c);
  }

  for (final slot in staySlots) {
    final hit = pool
        .where((b) => !used.contains(b.id) && stayInCity(b, slot.city))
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
  return bookings
      .where((b) => !b.cancelled && b.row.note == tag)
      .firstOrNull;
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

  Future<void> save(TripItinerary it) =>
      _prefs.setString('$_itineraryPrefix${it.tripId}', jsonEncode(it.toJson()));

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

  Future<void> setScope(TripScope scope) => _commit(state.copyWith(scope: scope));

  Future<void> saveStructure({
    required TripScope scope,
    required String startCity,
    required List<String> stops,
    required bool roundTrip,
  }) => _commit(
    state.copyWith(
      scope: scope,
      startCity: startCity.trim(),
      stops: [
        for (final s in stops)
          if (s.trim().isNotEmpty) s.trim(),
      ],
      roundTrip: roundTrip,
    ),
  );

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
    return _commit(state.copyWith(customDocs: next));
  }
}

final tripItineraryProvider =
    NotifierProvider.family<TripItineraryNotifier, TripItinerary, String>(
      TripItineraryNotifier.new,
    );
