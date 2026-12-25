import 'package:drift/drift.dart' show OrderingTerm;

import '../database/app_database.dart';
import 'riya_capabilities.dart';
import 'riya_intents.dart';

const _knownDestinations = <String>{
  'delhi',
  'new delhi',
  'mumbai',
  'bombay',
  'bhopal',
  'rishikesh',
  'goa',
  'jaipur',
  'bengaluru',
  'bangalore',
  'hyderabad',
  'chennai',
  'kolkata',
  'pune',
  'manali',
  'shimla',
  'udaipur',
  'varanasi',
  'banaras',
  'agra',
  'kochi',
  'mysore',
  'haridwar',
  'amritsar',
  'darjeeling',
  'ladakh',
  'leh',
  'kashmir',
  'srinagar',
  'kerala',
  'ooty',
  'lonavala',
  'nainital',
  'mussoorie',
  'indore',
  'ahmedabad',
  'lucknow',
  'chandigarh',
  'dubai',
  'abu dhabi',
  'bangkok',
  'thailand',
  'phuket',
  'singapore',
  'bali',
  'indonesia',
  'malaysia',
  'kuala lumpur',
  'vietnam',
  'nepal',
  'kathmandu',
  'sri lanka',
  'london',
  'paris',
  'tokyo',
  'japan',
  'europe',
  'switzerland',
  'italy',
  'rome',
  'usa',
  'new york',
};

final _travelWordsRe = RegExp(
  r'\b(trip|travel|flight|train|hotel|stay|ticket|boarding|pnr|itinerary|vacation|holiday|tour|getaway|visa|passport)\b',
  caseSensitive: false,
);

/// Smart hub intent resolver connecting Riya to EVERY major Ascent feature:
/// **Travel** (checking real saved trips!), **Promises**, **Money**,
/// **Medicine**, **Vault**, and **Mindspace**.
///
/// Golden rule: **NEVER silently force an ambiguous or travel prompt into a
/// Todo!** Always ask confirmation first with crisp 1-tap action options.
class RiyaHubIntents {
  RiyaHubIntents(this.db);
  final AppDatabase db;

  String? _lastTopic;
  String? _lastQuery;
  String? _matchedTripId;
  String? _matchedTripName;

  void cancel() {
    _lastTopic = null;
    _lastQuery = null;
    _matchedTripId = null;
    _matchedTripName = null;
  }

  Future<RiyaResolution?> resolve(String prompt) async {
    final text = prompt.trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();

    // 1. Handle 1-tap replies to our previous clarification menu first!
    if (_lastTopic != null) {
      final handled = _resolveFollowUp(lower);
      if (handled != null) return handled;
    }

    // Don't hijack explicit read/create commands handled by specialized resolvers.
    if (RegExp(
      r'^(?:add|create|make|new|delete|remove|edit|rename|change|reschedule|complete|pause|resume|mark|remind me|open |show |list |find |search |start |spent )',
      caseSensitive: false,
    ).hasMatch(lower)) {
      // Exception: explicit "plan a trip ..." or "book flight ..." should ALWAYS go to Travel!
      if (!RegExp(
        r'^(?:plan|book|create|add|start)\s+(?:a\s+)?(?:trip|travel|flight|train|hotel|ticket)\b',
        caseSensitive: false,
      ).hasMatch(lower)) {
        return null;
      }
    }

    // 2. Travel — check REAL saved trips in SQLite first!
    final trips =
        await (db.select(db.tripTable)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();

    TripRow? matchedTrip;
    for (final tr in trips) {
      final name = tr.name.trim().toLowerCase();
      if (name.isEmpty) continue;
      if (lower == name ||
          (name.length >= 3 && lower.contains(name)) ||
          (lower.length >= 3 && name.contains(lower))) {
        matchedTrip = tr;
        break;
      }
    }

    final dest = _extractDestination(lower);
    final isTravelPhrase =
        matchedTrip != null ||
        dest != null ||
        _travelWordsRe.hasMatch(lower) ||
        RegExp(
          r'^(?:going to|go to|heading to|flying to|visiting|plan for)\s+\w+',
          caseSensitive: false,
        ).hasMatch(lower);

    if (isTravelPhrase) {
      _lastTopic = 'travel';
      _lastQuery = text;
      _matchedTripId = matchedTrip?.id;
      _matchedTripName = matchedTrip?.name;

      if (matchedTrip != null) {
        return RiyaResolution(
          message:
              'You already have a “${matchedTrip.name}” trip. I haven’t changed anything — what would you like to do?',
          options: [
            'Open ${matchedTrip.name} trip',
            'Upload ticket PDF',
            'Plan a new trip',
            'Add as a Todo instead',
          ],
        );
      }

      final placeLabel = dest != null
          ? _titleCase(dest)
          : _guessPlaceFromPhrase(text);
      if (placeLabel != null) {
        _lastQuery = placeLabel;
        return RiyaResolution(
          message:
              'Sounds like travel to $placeLabel! I haven’t saved anything yet — choose what you want to do:',
          options: [
            'Plan trip to $placeLabel',
            'Upload ticket PDF',
            'Open Travel',
            'Add as a Todo instead',
          ],
        );
      }

      return const RiyaResolution(
        message:
            'Want to work on Travel? I haven’t created a Todo — pick an option:',
        options: [
          'Plan a new trip',
          'Upload ticket PDF',
          'Open Travel',
          'Add as a Todo instead',
        ],
      );
    }

    // 3. Promises / Vows
    if (RegExp(
      r'\b(promise|vow|pledge|quit|stop scrolling|commit to)\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      _lastTopic = 'promises';
      _lastQuery = text;
      return const RiyaResolution(
        message:
            'Looks personal — want to open Promises instead of making a Todo?',
        options: [
          'Open Promises',
          'Make a promise',
          'Add as a Todo instead',
        ],
      );
    }

    // 4. Medicine / Doses
    if (RegExp(
      r'\b(medicine|medicines|tablet|tablets|pill|pills|dose|doses|meds)\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      _lastTopic = 'medicine';
      _lastQuery = text;
      return const RiyaResolution(
        message: 'Checking on your medicines? Pick what you want to open:',
        options: [
          'Open Medicine',
          'Add as a Todo instead',
        ],
      );
    }

    // 5. Vault / Documents
    if (RegExp(
      r'\b(vault|aadhaar|aadhar|pan card|driving license|document|documents|id proof)\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      _lastTopic = 'vault';
      _lastQuery = text;
      return const RiyaResolution(
        message: 'Need a stored document? Vault keeps them locked offline.',
        options: [
          'Open Vault',
          'Open Travel',
        ],
      );
    }

    // 6. Money / Expenses
    if (RegExp(
      r'\b(money|budget|statement|upi|bank|sip|bill|bills|salary|expense)\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      _lastTopic = 'money';
      _lastQuery = text;
      return const RiyaResolution(
        message: 'Want to check your Money screen?',
        options: [
          'Open Money',
          'Add as a Todo instead',
        ],
      );
    }

    // 7. Short ambiguous 1–2 word input (e.g. a city not in list or random noun):
    // ask cleanly BEFORE turning anything into a Todo!
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length <= 2 &&
        !RegExp(
          r'^(hi|hey|hello|help|ok|yes|no|thanks|thank you|cancel|done|water|sleep|gym|walk)$',
          caseSensitive: false,
        ).hasMatch(lower) &&
        !lower.endsWith('?')) {
      _lastTopic = 'ambiguous';
      _lastQuery = text;
      return RiyaResolution(
        message:
            'What should I do with “$text”? I haven’t created anything yet.',
        options: [
          'Plan trip to ${_titleCase(text)}',
          'Add as a Todo instead',
          'Open Promises',
          'Open Mindspace',
        ],
      );
    }

    return null;
  }

  RiyaResolution? _resolveFollowUp(String lower) {
    final query = _lastQuery ?? '';
    final tripId = _matchedTripId;
    final tripName = _matchedTripName;

    if (tripId != null &&
        (lower == 'open ${tripName?.toLowerCase()} trip' ||
            lower == 'open trip')) {
      cancel();
      return RiyaResolution(
        command: RiyaCommand('navigation.open', {
          'route': '/travel/v2/bookings?id=$tripId',
        }),
      );
    }
    if (lower.startsWith('plan trip to ')) {
      final place = query.trim().isNotEmpty
          ? query.trim()
          : lower.substring('plan trip to '.length).trim();
      cancel();
      return RiyaResolution(
        command: RiyaCommand('navigation.open', {
          'route':
              '/travel/v2/basics?name=${Uri.encodeComponent(_titleCase(place))}',
        }),
      );
    }
    if (lower == 'plan a new trip') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/travel/v2/basics'}),
      );
    }
    if (lower == 'upload ticket pdf') {
      cancel();
      return RiyaResolution(
        command: RiyaCommand('navigation.open', {
          'route': tripId != null
              ? '/travel/add-booking?trip=$tripId'
              : '/travel/add-booking',
        }),
      );
    }
    if (lower == 'open travel') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/travel'}),
      );
    }
    if (lower == 'open promises' || lower == 'make a promise') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/promises'}),
      );
    }
    if (lower == 'open medicine') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/medicine'}),
      );
    }
    if (lower == 'open money') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/money'}),
      );
    }
    if (lower == 'open vault') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/vault'}),
      );
    }
    if (lower == 'open mindspace') {
      cancel();
      return const RiyaResolution(
        command: RiyaCommand('navigation.open', {'route': '/thought-wall'}),
      );
    }
    if (lower == 'add as a todo instead' && query.isNotEmpty) {
      cancel();
      return RiyaResolution(
        command: RiyaCommand('tasks.create', {'title': query}),
      );
    }
    // User moved on to a fresh prompt.
    cancel();
    return null;
  }

  String? _extractDestination(String lower) {
    for (final d in _knownDestinations) {
      if (RegExp(r'\b' + RegExp.escape(d) + r'\b').hasMatch(lower)) {
        return d;
      }
    }
    return null;
  }

  String? _guessPlaceFromPhrase(String raw) {
    final m = RegExp(
      r'(?:trip\s+to|travel\s+to|going\s+to|go\s+to|heading\s+to|flying\s+to|visiting|plan\s+for)\s+([a-zA-Z][a-zA-Z\s]{1,24})',
      caseSensitive: false,
    ).firstMatch(raw);
    if (m == null) return null;
    final clean = m.group(1)!.trim();
    return clean.isEmpty ? null : _titleCase(clean);
  }

  String _titleCase(String s) => s
      .trim()
      .split(RegExp(r'\s+'))
      .map(
        (w) => w.isEmpty
            ? ''
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
      )
      .join(' ');
}
