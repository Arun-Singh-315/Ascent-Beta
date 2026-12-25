import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';
import 'booking_service.dart';
import 'ticket_parser.dart';

/// Domestic vs International trip scope. Drives smart document checklists,
/// immigration hints, and readiness counts without blocking anything.
enum TripScope {
  domestic,
  international;

  static TripScope from(String? v) =>
      v == 'international' ? TripScope.international : TripScope.domestic;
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

/// One city stay slot implied by [TripItinerary.routeCities]. Uses [index] so
/// revisiting the same city (e.g. Delhi → Rishikesh → Delhi) tracks each stay
/// independently!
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

/// Persistent multi-city & international itinerary metadata for a trip.
/// Stored in SharedPreferences per tripId so zero Drift migration is needed.
@immutable
class TripItinerary {
  const TripItinerary({
    required this.tripId,
    this.scope = TripScope.domestic,
    this.routeCities = const [],
    this.skippedLegs = const {},
    this.skippedStays = const {},
    this.checkedDocs = const {},
    this.skippedDocs = const {},
    this.customDocs = const [],
  });

  final String tripId;
  final TripScope scope;

  /// Ordered cities visited, e.g. `['Bhopal', 'Delhi', 'Rishikesh', 'Delhi', 'Bhopal']`.
  final List<String> routeCities;
  final Set<String> skippedLegs;
  final Set<String> skippedStays;
  final Set<String> checkedDocs;
  final Set<String> skippedDocs;
  final List<String> customDocs;

  bool get isInternational => scope == TripScope.international;
  bool get isMultiCity => expectedLegs.length > 2 || staySlots.length > 1;

  /// Legs formed by pairing adjacent cities in [routeCities].
  List<TripLegSlot> get expectedLegs => [
    for (var i = 0; i + 1 < routeCities.length; i++)
      TripLegSlot(
        index: i,
        from: routeCities[i].trim(),
        to: routeCities[i + 1].trim(),
      ),
  ];

  /// Stay stops along the route. If the trip is a round-trip (`first == last`
  /// and length >= 3), home start/end are excluded; every intermediate city
  /// (including a second pass through Delhi!) gets its own independent slot.
  List<TripStaySlot> get staySlots {
    if (routeCities.isEmpty) return const [];
    if (routeCities.length == 1) {
      return [TripStaySlot(index: 0, city: routeCities.first)];
    }
    final roundTrip =
        routeCities.length >= 3 &&
        routeCities.first.trim().toLowerCase() ==
            routeCities.last.trim().toLowerCase();
    final startIdx = roundTrip ? 1 : 0;
    final endIdx = roundTrip ? routeCities.length - 1 : routeCities.length;
    final seen = <String, int>{};
    final out = <TripStaySlot>[];
    for (var i = startIdx; i < endIdx; i++) {
      final city = routeCities[i].trim();
      if (city.isEmpty) continue;
      final norm = city.toLowerCase();
      final count = (seen[norm] ?? 0) + 1;
      seen[norm] = count;
      out.add(TripStaySlot(index: out.length, city: city, isReturnStop: count > 1));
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
      return hasFile ||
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
      if (r.legsTotal > 0) 'Legs ${r.legsDone}/${r.legsTotal}',
      if (r.staysTotal > 0) 'Stays ${r.staysDone}/${r.staysTotal}',
      'Docs ${r.docsDone}/${r.docsTotal}',
    ];
    return parts.join(' · ');
  }

  TripItinerary copyWith({
    TripScope? scope,
    List<String>? routeCities,
    Set<String>? skippedLegs,
    Set<String>? skippedStays,
    Set<String>? checkedDocs,
    Set<String>? skippedDocs,
    List<String>? customDocs,
  }) => TripItinerary(
    tripId: tripId,
    scope: scope ?? this.scope,
    routeCities: routeCities ?? this.routeCities,
    skippedLegs: skippedLegs ?? this.skippedLegs,
    skippedStays: skippedStays ?? this.skippedStays,
    checkedDocs: checkedDocs ?? this.checkedDocs,
    skippedDocs: skippedDocs ?? this.skippedDocs,
    customDocs: customDocs ?? this.customDocs,
  );

  Map<String, dynamic> toJson() => {
    'scope': scope.name,
    'route': routeCities,
    'skipLegs': skippedLegs.toList(),
    'skipStays': skippedStays.toList(),
    'checkedDocs': checkedDocs.toList(),
    'skipDocs': skippedDocs.toList(),
    'customDocs': customDocs,
  };

  factory TripItinerary.fromJson(String tripId, Map<String, dynamic> j) =>
      TripItinerary(
        tripId: tripId,
        scope: TripScope.from(j['scope'] as String?),
        routeCities: [for (final x in (j['route'] as List? ?? const [])) '$x'],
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

const _itineraryPrefix = 'trip_itinerary_v1_';

/// Prefix stored in `BookingTable.note` to link an offline uploaded PDF/photo
/// directly to a trip document slot (zero Drift migrations required!).
String docNoteTag(String docKey) => 'ascent_doc:$docKey';

bool isDocBooking(BookingView b) =>
    b.kind == BookingKind.other && (b.row.note ?? '').startsWith('ascent_doc:');

/// Parses a single city or a pasted route chain such as
/// `"Bhopal → Delhi → Rishikesh → Delhi → Bhopal"`, `"Bhopal -> Delhi"`,
/// `"Bhopal, Delhi, Rishikesh"`, or `"Bhopal - Delhi - Rishikesh"`.
/// Preserves intentional return visits (e.g. Delhi #1 and Delhi #2) and keeps
/// hyphenated city names intact.
List<String> parseRouteInput(String raw) {
  final parts = raw
      .split(RegExp(r'\s*(?:→|-->|->|,|;|\s-\s)\s*'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final out = <String>[];
  for (final city in parts) {
    if (out.isNotEmpty && out.last.toLowerCase() == city.toLowerCase()) {
      continue;
    }
    out.add(city);
  }
  return out;
}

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
/// Delhi night 1 + Delhi night 4) binds chronologically to two separate hotels!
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
}

final tripItineraryStoreProvider = Provider<TripItineraryStore>(
  (ref) => TripItineraryStore(ref.watch(sharedPreferencesProvider)),
);

/// Reactive notifier for a single trip's multi-city & international itinerary.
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

  Future<void> setRoute(List<String> cities) =>
      _commit(state.copyWith(routeCities: [for (final c in cities) if (c.trim().isNotEmpty) c.trim()]));

  Future<void> addCity(String city) {
    final clean = city.trim();
    if (clean.isEmpty) return Future.value();
    if (state.routeCities.isNotEmpty &&
        state.routeCities.last.trim().toLowerCase() == clean.toLowerCase()) {
      return Future.value();
    }
    return setRoute([...state.routeCities, clean]);
  }

  /// Appends one city or an entire pasted route chain (`Bhopal → Delhi → Rishikesh`).
  Future<void> addRouteText(String raw) {
    final parsed = parseRouteInput(raw);
    if (parsed.isEmpty) return Future.value();
    final next = [...state.routeCities];
    for (final city in parsed) {
      if (next.isNotEmpty &&
          next.last.trim().toLowerCase() == city.toLowerCase()) {
        continue;
      }
      next.add(city);
    }
    return setRoute(next);
  }

  Future<void> removeCityAt(int index) {
    if (index < 0 || index >= state.routeCities.length) return Future.value();
    final next = [...state.routeCities]..removeAt(index);
    return setRoute(next);
  }

  Future<void> makeRoundTrip() {
    if (state.routeCities.length < 2) return Future.value();
    final first = state.routeCities.first.trim();
    final last = state.routeCities.last.trim();
    if (first.toLowerCase() == last.toLowerCase()) return Future.value();
    return setRoute([...state.routeCities, first]);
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
