import 'dart:convert';

import 'package:intl/intl.dart';

import '../buddy/claude_client.dart';
import '../database/app_database.dart';
import 'booking_service.dart' show NearbyPlace;
import 'day_planner.dart';
import 'nearby_finder.dart' show metersBetween;
import 'trip_ask.dart';
import 'trip_checks.dart';
import 'trip_facts.dart';
import 'trip_plan_service.dart';
import 'trip_scout.dart';

/// One thing that changed, shown as a small card in the chat.
class TalkChange {
  const TalkChange(this.title, {this.before, this.after, this.sub, this.photo});
  final String title;
  final String? before, after, sub, photo;
}

class TalkLine {
  const TalkLine.me(this.text)
    : mine = true,
      changes = const [],
      failed = false;
  const TalkLine.buddy(
    this.text, {
    this.changes = const [],
    this.failed = false,
  }) : mine = false;
  final bool mine, failed;
  final String text;
  final List<TalkChange> changes;
}

/// What the chat still wants to know; null once the trip is shaped.
enum TalkStep { who, pace, must, free }

/// Reads what was said about a trip and changes the plan. Works on the
/// phone; only a sentence it can't read goes to the AI, and only when the
/// person has set one up.
class TripTalk {
  TripTalk(this.plans, this.scout, {this.ai, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final TripPlanService plans;
  final TripScout scout;
  final AiTransport? ai;
  final DateTime Function() clock;

  static final _day = DateFormat('EEE d MMM');

  static RegExp _r(String p) => RegExp(p, caseSensitive: false);

  static final _ask = _r(
    r'\?|^(what|when|where|how|is|are|will|can|do|does|which|should|kitna|kaise|kab)\b',
  );

  /// "add a day and skip the fort": each wish is done, and any that isn't
  /// understood says so itself.
  static final _next = _r(
    r'(?:\s*[,;.]\s*(?:and |then )?|\s+(?:and|then|also)\s+)(?=(?:add|skip|remove|drop|leave out|make (?:it|the)|move|start|cancel|include|take the|fly|go by)\b)',
  );

  Future<List<TalkLine>> say(String id, String said, TalkStep step) async {
    final wishes = _ask.hasMatch(said.trim())
        ? [said]
        : said.split(_next).where((w) => w.trim().isNotEmpty).toList();
    return [
      for (final (i, w) in wishes.indexed)
        ...await _one(id, w, i == 0 ? step : TalkStep.free),
    ];
  }

  /// "one more day", "2 days less": how many days to add.
  static int? _daysMore(String t) {
    final m = _r(
      r'\b(?:(an?|one|two|three|\d) )?(?:(more|extra|less|fewer) days?|days? (more|extra|longer|less|fewer|shorter))\b|\b(an) extra day\b',
    ).firstMatch(t);
    if (m == null) return null;
    final n = switch (m[1]?.toLowerCase()) {
      null || 'a' || 'an' || 'one' => 1,
      'two' => 2,
      'three' => 3,
      final d => int.parse(d),
    };
    final less = _r(r'less|fewer|shorter').hasMatch(m[2] ?? m[3] ?? '');
    return less ? -n : n;
  }

  Future<List<TalkLine>> _one(String id, String said, TalkStep step) async {
    final p = await plans.plan(id);
    if (p == null) {
      return const [TalkLine.buddy('This trip was deleted.', failed: true)];
    }
    final t = said.trim();
    final question = _ask.hasMatch(t);

    if (question) {
      final a = _answer(p, t);
      if (a != null) return [TalkLine.buddy(a)];
    }

    // "move kapildhara to saturday" moves the place, not the trip.
    if (!question) {
      final moved = await _shift(p, t);
      if (moved != null) return [moved];
    }

    // Days first: "make it 4 days", "start on 26 dec".
    final ask = parseTripAsk(t, clock());
    final changed = <TalkLine>[];
    final more = _daysMore(t);
    if (!question && (ask.start != null || ask.days != null || more != null)) {
      final start = ask.start ?? p.start;
      final days = more == null
          ? ask.days ?? p.dayCount
          : (p.dayCount + more).clamp(1, 30);
      if (start != p.start || days != p.dayCount) {
        await plans.setDates(id, start, days);
        final end = DateTime(start.year, start.month, start.day + days - 1);
        changed.add(
          TalkLine.buddy(
            'Moved. The days are planned again around it.',
            changes: [
              TalkChange(
                'Dates',
                before:
                    '${_day.format(p.start)}, ${p.dayCount} ${p.dayCount == 1 ? 'day' : 'days'}',
                after: '${_day.format(start)} to ${_day.format(end)}',
              ),
            ],
          ),
        );
      }
    }

    final people = _people(t, ask, step);
    if (people != null) {
      final have = {for (final x in p.trip.people) x.name.toLowerCase()};
      final fresh = people
          .where((n) => !have.contains(n.toLowerCase()))
          .toList();
      for (final n in fresh) {
        await plans.travel.addPerson(id, n);
      }
      changed.add(
        TalkLine.buddy(
          people.isEmpty
              ? 'Just you, then. The days can be exactly as you like.'
              : fresh.isEmpty
              ? '${_and(people)} already ${people.length == 1 ? 'is' : 'are'} on this trip.'
              : '${_and(fresh)} ${fresh.length == 1 ? 'is' : 'are'} in. Bills will split between ${p.trip.people.length + fresh.length} of you.',
        ),
      );
    }

    final pace = _pace(t);
    if (pace != null && !question) {
      int busiest(TripPlan x) =>
          x.days.map((d) => x.on(d).length).fold(0, (a, b) => a > b ? a : b);
      await plans.setPace(id, pace);
      final after = (await plans.plan(id))!;
      changed.add(
        TalkLine.buddy(
          pace == TripPace.slow
              ? 'Slow days it is, with the afternoons left free.'
              : 'Full days, then. I kept lunch and stopped before dark.',
          changes: [
            if (p.stops.isNotEmpty || after.stops.isNotEmpty)
              TalkChange(
                'Places in all',
                before: after.stops.length == p.stops.length
                    ? null
                    : '${p.stops.length}',
                after: '${after.stops.length}',
                sub: 'Up to ${busiest(after)} in a day',
              ),
          ],
        ),
      );
    }

    final way = _way(t);
    if (way != null && !question) {
      final ways = waysFor(p.facts, india: p.india);
      if (!ways.contains(way)) {
        changed.add(
          TalkLine.buddy(
            '${way.label} doesn’t work well for ${p.row.place}. '
            '${ways.isEmpty ? 'Tell me where you start from and I’ll look.' : 'You can ${ways.map((w) => _verb(w)).join(' or ')}.'}',
          ),
        );
      } else {
        await TripCheckService(plans.db, clock: clock).goBy(id, way);
        changed.add(
          TalkLine.buddy('You’ll ${_verb(way)}. Days are set for it.'),
        );
      }
    }

    final from = _r(
      r"\b(?:start(?:ing)?|leav(?:e|ing)|com(?:e|ing)|we(?:'|’)?re|i(?:'|’)?m)? ?from ([a-z][a-z ]{2,24}?)(?= (?:on|by|to|and|with)\b|[.,!]|$)",
    ).firstMatch(t);
    if (from != null && !question && changed.isEmpty) {
      try {
        final place = await scout.locate(from[1]!);
        if (place != null) {
          await plans.setFrom(id, place);
          TripFacts? got;
          await for (final f in scout.scout(
            _pick(p),
            from: place,
            start: p.start,
            days: p.dayCount,
            known: p.facts,
          )) {
            got = f;
          }
          if (got != null) await plans.setFacts(id, got);
          changed.add(
            TalkLine.buddy(
              'Starting from ${place.name}.'
              '${got?.drive == null ? '' : ' It’s ${got!.drive!.km} km by road.'}',
            ),
          );
        }
      } catch (_) {
        changed.add(
          const TalkLine.buddy(
            'I need a connection to look that city up.',
            failed: true,
          ),
        );
      }
    }
    if (changed.isNotEmpty) {
      // "A slow trip with more temples" asks for both.
      if (pace != null && !question && _kindOf(t) != null) {
        changed.addAll(
          await _places((await plans.plan(id))!, t, step) ?? const [],
        );
      }
      return changed;
    }

    final places = question ? null : await _places(p, t, step);
    if (places != null) return places;

    return [await _askAi(p, t, step)];
  }

  static PlacePick _pick(TripPlan p) => PlacePick(
    name: p.row.place,
    lat: p.row.lat,
    lon: p.row.lon,
    india: p.india,
    about: p.row.region,
  );

  static String _verb(TripWay w) => switch (w) {
    TripWay.train => 'take the train',
    TripWay.fly => 'fly',
    TripWay.bus => 'take a bus',
    TripWay.drive => 'drive',
  };

  static String _and(List<String> n) => n.length < 2
      ? n.join()
      : '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';

  /// Names said; empty for "just me"; null when it isn't about people.
  static List<String>? _people(String t, TripAsk ask, TalkStep step) {
    if (ask.people.isNotEmpty) return ask.people;
    if (ask.alone || _r(r'\b(just me|only me|no ?one|nobody)\b').hasMatch(t)) {
      return const [];
    }
    final added = _r(
      r'^(?:add|also|and) ((?:[a-z]+)(?:(?:,| and|&) *[a-z]+)*) (?:is |are )?(?:too|also|is coming|are coming|to the trip|coming)$',
    ).firstMatch(t);
    if (step != TalkStep.who && added == null) return null;
    final body = added?[1] ?? t;
    final parts = body
        .replaceAll(
          _r(r'\b(is|are|me|i|we|my|coming|going|too|will|come)\b'),
          ' ',
        )
        .split(_r(r',|&|\band\b|\baur\b'))
        .map((w) => w.trim().replaceAll(RegExp(r'[.!]+$'), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    // Names are short; a sentence isn't a list of people.
    if (parts.isEmpty ||
        parts.any(
          (w) => w.split(' ').length > 2 || !_r(r'^[a-zऀ-ॿ. ]+$').hasMatch(w),
        ) ||
        _pace(t) != null ||
        _kindOf(t) != null) {
      return null;
    }
    return [
      for (final w in parts)
        w
            .split(RegExp(' +'))
            .map((x) => '${x[0].toUpperCase()}${x.substring(1)}')
            .join(' '),
    ];
  }

  static TripPace? _pace(String t) =>
      _r(
        r'\b(slow|relax\w*|easy|chill|free afternoons?|less (?:places|stops)|fewer|lazy|aaram)\b',
      ).hasMatch(t)
      ? TripPace.slow
      : _r(
          r'\b(full|everything|packed|more (?:places|stops)|busy|see all|maximum)\b',
        ).hasMatch(t)
      ? TripPace.full
      : null;

  static TripWay? _way(String t) {
    final m = _r(
      r'\b(?:by|take (?:a |the )?|prefer (?:a |the )?|go by)\s*(train|flight|air|plane|bus|car|road|taxi|bike)\b|\b(fly|drive|driving|flying)\b',
    ).firstMatch(t);
    return switch ((m?[1] ?? m?[2])?.toLowerCase()) {
      'train' => TripWay.train,
      'flight' || 'air' || 'plane' || 'fly' || 'flying' => TripWay.fly,
      'bus' => TripWay.bus,
      'car' ||
      'road' ||
      'taxi' ||
      'bike' ||
      'drive' ||
      'driving' => TripWay.drive,
      _ => null,
    };
  }

  static const _kinds = {
    r'temples?|mandirs?': r'temple|mandir|math\b|shrine',
    r'water ?falls?|falls': r'falls|waterfall',
    r'beach(?:es)?': 'beach',
    r'forts?|palaces?|mahals?': 'fort|palace|mahal|castle',
    r'lakes?|rivers?': 'lake|river|ghat|kund',
    r'museums?': 'museum',
    r'view ?points?|sunset|sunrise|views?':
        'view|point|peak|ghat|lake|beach|hill|pass',
    r'monaster(?:y|ies)|gompas?': 'monastery|gompa|gumpa',
    r'church(?:es)?': 'church|cathedral|basilica',
    r'markets?|bazaars?|shopping': 'market|bazaar|bazar',
    r'parks?|gardens?|wildlife|animals|safari':
        'park|garden|sanctuary|zoo|safari',
  };
  static String? _kindOf(String t) {
    for (final MapEntry(:key, :value) in _kinds.entries) {
      if (_r('\\b(?:$key)\\b').hasMatch(t)) return value;
    }
    return null;
  }

  /// A place and a day of the trip in one line; null when it isn't that.
  Future<TalkLine?> _shift(TripPlan p, String t) async {
    final day = _r(
      r'\b(?:day (\d{1,2})|(first|last) day|(mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?|today|tomorrow|(\d{1,2})(?:st|nd|rd|th)?)\b',
    ).allMatches(t).lastOrNull;
    if (day == null) return null;
    final stop = p.stops.where((s) => _named(p, t, s.name)).firstOrNull;
    final fresh = stop != null
        ? null
        : p.facts.places.where((x) => _named(p, t, x.name)).firstOrNull;
    if (stop == null && fresh == null) return null;
    const week = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
    final now = clock();
    final to = p.days.indexed.where((d) {
      final (i, at) = d;
      if (day[1] != null) return i + 1 == int.parse(day[1]!);
      if (day[2] != null) {
        return day[2]!.toLowerCase() == 'first' ? i == 0 : i == p.dayCount - 1;
      }
      if (day[3] != null) {
        return week[at.weekday - 1] == day[3]!.toLowerCase().substring(0, 3);
      }
      if (day[4] != null) return at.day == int.parse(day[4]!);
      final n = day[0]!.toLowerCase() == 'today' ? 0 : 1;
      return at == DateTime(now.year, now.month, now.day + n);
    }).firstOrNull;
    if (to == null) {
      return TalkLine.buddy(
        'The trip is ${_day.format(p.days.first)} to ${_day.format(p.days.last)}. '
        'Which of those days?',
      );
    }
    final name = stop?.name ?? fresh!.name;
    if (fresh != null) await plans.addMust(p.id, fresh);
    final id =
        stop?.id ??
        (await plans.plan(
          p.id,
        ))!.stops.where((s) => s.name == name).firstOrNull?.id;
    if (id == null) return null;
    await plans.move(p.id, id, day: to.$2);
    final after = (await plans.plan(p.id))!;
    final s = after.stops.where((x) => x.id == id).first;
    final late = TripPlanService.timesFor(
      after,
      to.$2,
    ).any((x) => x.late && x.place.name == name);
    return TalkLine.buddy(
      late
          ? 'Moved, but it runs late there. Leave something else out of that day, or put it earlier.'
          : 'Moved. The times around it shifted too.',
      changes: [
        TalkChange(
          name,
          before: stop?.day == null || stop!.day == to.$2
              ? null
              : _day.format(stop.day!),
          after: [
            _day.format(to.$2),
            if (s.startMin != null) _time(s.startMin!),
          ].join(', '),
          photo: s.photo,
        ),
      ],
    );
  }

  /// Whether [t] names this place: "kapildhara" for "Kapildhara Falls".
  static bool _named(TripPlan p, String t, String name) {
    final said = plainName(t), n = plainName(name);
    if (said.contains(n)) return true;
    final words = n
        .split(' ')
        .where(
          (w) =>
              w.length > 4 &&
              !_r(
                r'^(temples?|mandirs?|falls|beach(es)?|palaces?|museums?|gardens?|monaster(y|ies)|valleys?|church(es)?|sanctuary|national|group|complex|water|waterfalls?|viewpoints?|forts?|lakes?|markets?|parks?|caves?)$',
              ).hasMatch(w) &&
              !plainName(p.row.place).contains(w),
        );
    return words.any((w) => RegExp('\\b$w\\b').hasMatch(said));
  }

  /// Places named or described: kept, added or left out.
  Future<List<TalkLine>?> _places(TripPlan p, String t, TalkStep step) async {
    bool named(String name) => _named(p, t, name);

    final out = _r(
      r"\b(skip|remove|drop|leave out|without|no|don(?:'|’)?t want|not interested in|cancel)\b",
    ).hasMatch(t);
    if (out) {
      final kind = _kindOf(t);
      var gone = p.stops.where((s) => named(s.name)).toList();
      if (gone.isEmpty && kind != null) {
        gone = p.stops
            .where((s) => _r(kind).hasMatch('${s.name} ${s.about ?? ''}'))
            .toList();
      }
      if (gone.isEmpty) return null;
      for (final s in gone) {
        await plans.bookings.removeStop(s.id);
      }
      await plans.replan(p.id);
      return [
        TalkLine.buddy(
          gone.length == 1
              ? 'Left out. The day closes up around it.'
              : 'Left out ${gone.length} places.',
          changes: [
            for (final s in gone)
              TalkChange(s.name, before: 'In the plan', after: 'Out'),
          ],
        ),
      ];
    }

    final on = {for (final s in p.stops) s.name};
    NearbyPlace? want = p.facts.places.where((x) => named(x.name)).firstOrNull;
    final kind = _kindOf(t);
    if (want == null && kind != null) {
      bool isKind(NearbyPlace x) =>
          _r(kind).hasMatch('${x.name} ${x.about ?? ''}');
      // One already planned counts: it just becomes a sure thing.
      final match = p.facts.places.where(isKind);
      want =
          match.where((x) => on.contains(x.name)).firstOrNull ??
          match.firstOrNull;
      if (want == null) {
        return [
          TalkLine.buddy(
            'I don’t know of any near ${p.row.place}. Name one and I’ll look for it.',
          ),
        ];
      }
    }
    if (want == null) {
      // A name Ascent hasn't met: look it up, if it's close enough to visit.
      final cue = _r(
        r"^(?:please )?(?:add|include|visit|see|also|want to (?:see|visit)|can(?:'|’)?t miss|must see|i want|take me to|go to)\s+(?:the )?(.{3,40})$",
      ).firstMatch(t);
      final name = cue?[1] ?? (step == TalkStep.must ? t : null);
      if (name == null || name.split(' ').length > 6) return null;
      try {
        for (final x in await scout.suggest(name)) {
          final m = _away(p, x);
          if (m < 90000) {
            want = NearbyPlace(
              name: x.name,
              about: x.about,
              photo: x.photo,
              lat: x.lat,
              lon: x.lon,
              meters: m,
            );
            break;
          }
        }
      } catch (_) {
        return const [
          TalkLine.buddy(
            'I need a connection to find that place.',
            failed: true,
          ),
        ];
      }
      if (want == null) {
        return [
          TalkLine.buddy(
            'I can’t find “${name.trim()}” near ${p.row.place}. Is it spelled another way?',
          ),
        ];
      }
    }
    await plans.addMust(p.id, want);
    final after = (await plans.plan(p.id))!;
    final s = after.stops.where((x) => x.name == want!.name).firstOrNull;
    final sunrise = _r(r'\bsunrise\b').hasMatch(t)
        ? after.facts.weather.firstOrNull?.sunrise
        : null;
    return [
      TalkLine.buddy(
        s?.day == null
            ? 'Saved, but the days are full. Add a day or leave something out to fit it.'
            : sunrise != null
            ? 'The sun comes up at ${_time(sunrise)}. This is a good spot for it: hold and drag it to the top of a day.'
            : 'It’s in, and it stays whatever else changes.',
        changes: [
          TalkChange(
            want.name,
            sub: s?.day == null
                ? 'No time yet'
                : '${_day.format(s!.day!)}, ${_time(s.startMin!)}',
            photo: want.photo,
          ),
        ],
      ),
    ];
  }

  static int _away(TripPlan p, PlacePick x) =>
      metersBetween(p.row.lat, p.row.lon, x.lat, x.lon);

  static String _time(int m) => DateFormat(
    'h:mm a',
  ).format(DateTime(2000, 1, 1, m ~/ 60, m % 60)).toLowerCase();

  /// Questions the trip's own facts can answer.
  static String? _answer(TripPlan p, String t) {
    final f = p.facts;
    if (_r(
      r'\b(weather|rain|cold|hot|temperature|jacket|umbrella|snow|thand|garmi)\b',
    ).hasMatch(t)) {
      if (f.weather.isEmpty) {
        return 'I couldn’t get the weather yet. It comes once you’re online.';
      }
      final lo = f.weather.map((w) => w.low).reduce((a, b) => a < b ? a : b);
      final hi = f.weather.map((w) => w.high).reduce((a, b) => a > b ? a : b);
      final wet = f.weather.where((w) => w.rain >= 1).length;
      return '${f.lastYear ? 'This time last year it was' : 'Expect'} $hi° at most and $lo° at night. '
          '${wet == 0 ? 'No rain' : 'Rain on $wet of ${f.weather.length} days'}'
          '${lo < 12 ? '. Take something warm.' : '.'}';
    }
    if (_r(r'\b(sunset|sunrise|dark)\b').hasMatch(t)) {
      final w = f.weather.where((w) => w.sunset != null).firstOrNull;
      return w == null || w.sunrise == null
          ? null
          : 'Sunrise is ${_time(w.sunrise!)} and sunset ${_time(w.sunset!)}.';
    }
    if (_r(
      r'\b(how far|distance|how (?:do|can|to)\b.*\b(?:reach|get|go)|nearest|station|airport|kaise)\b',
    ).hasMatch(t)) {
      final s = f.station, a = f.airport;
      final parts = [
        if (f.drive != null && p.row.fromPlace != null)
          '${f.drive!.km} km by road from ${p.row.fromPlace}',
        if (s != null)
          'nearest station ${s.name}, ${s.road?.km ?? s.km} km away',
        if (a != null)
          'nearest airport ${a.name}, ${a.road?.km ?? a.km} km away',
      ];
      if (parts.isEmpty) return null;
      final j = parts.join('; ');
      return '${j[0].toUpperCase()}${j.substring(1)}.';
    }
    if (_r(r'\b(plan|itinerary|what.*(?:do|see)|which places)\b').hasMatch(t) &&
        p.stops.isNotEmpty) {
      return [
        for (final d in p.days)
          if (p.on(d).isNotEmpty)
            '${_day.format(d)}: ${p.on(d).map((s) => s.name).join(', ')}',
      ].join('\n');
    }
    return null;
  }

  static const _help =
      'I can change the days, who’s coming, the pace, how you travel, and what you see. '
      'Try “make it 4 days”, “skip the museum” or “add a waterfall”.';

  /// Last resort. Only the plan goes out: no names of people.
  Future<TalkLine> _askAi(TripPlan p, String t, TalkStep step) async {
    final client = ai;
    if (client == null) return const TalkLine.buddy(_help);
    try {
      final res = await client.send({
        'max_tokens': 2000,
        'output_config': {'effort': 'low'},
        'system':
            'You help shape one trip inside a planner app. Answer the traveller in '
            'one or two short plain sentences, in their language. Never invent '
            'times, prices, train numbers or opening hours; say you don\'t know. '
            'Use change_plan only for places in "known" or "planned".',
        'tools': [
          {
            'name': 'change_plan',
            'description':
                'Changes the trip. Use exact names from known or planned.',
            'input_schema': {
              'type': 'object',
              'properties': {
                'add': {
                  'type': 'array',
                  'items': {'type': 'string'},
                },
                'remove': {
                  'type': 'array',
                  'items': {'type': 'string'},
                },
                'pace': {
                  'type': 'string',
                  'enum': ['slow', 'full'],
                },
                'days': {'type': 'integer'},
                'reply': {
                  'type': 'string',
                  'description': 'What to tell the traveller.',
                },
              },
              'required': ['reply'],
            },
          },
        ],
        'messages': [
          {
            'role': 'user',
            'content':
                '${jsonEncode({
                  'place': p.row.place,
                  'region': p.row.region,
                  'from': p.row.fromPlace,
                  'start': p.start.toIso8601String().substring(0, 10),
                  'days': p.dayCount,
                  'people': p.trip.people.length,
                  'pace': p.pace.name,
                  'planned': [
                    for (final s in p.stops) {'name': s.name, 'day': s.day?.toIso8601String().substring(0, 10)},
                  ],
                  'known': [
                    for (final x in p.facts.places) {'name': x.name, 'about': x.about},
                  ],
                  'weather': [for (final w in p.facts.weather) w.toJson()],
                })}\n\nTraveller says: $t',
          },
        ],
      });
      final content = (res['content'] as List? ?? const []).cast<Map>();
      final tool = content.where((b) => b['type'] == 'tool_use').firstOrNull;
      final words = content
          .where((b) => b['type'] == 'text')
          .map((b) => b['text'])
          .join('\n')
          .trim();
      if (tool == null) {
        return TalkLine.buddy(words.isEmpty ? _help : words);
      }
      final input = (tool['input'] as Map).cast<String, dynamic>();
      final changes = <TalkChange>[];
      List<String> list(String k) =>
          (input[k] as List? ?? const []).whereType<String>().toList();
      for (final n in list('remove')) {
        for (final s in p.stops.where((s) => s.name == n)) {
          await plans.bookings.removeStop(s.id);
          changes.add(TalkChange(n, before: 'In the plan', after: 'Out'));
        }
      }
      if ((input['days'] as num?)?.toInt() case final d?
          when d > 0 && d <= 45 && d != p.dayCount) {
        await plans.setDates(p.id, p.start, d);
        changes.add(TalkChange('Days', before: '${p.dayCount}', after: '$d'));
      }
      if (input['pace'] case final String pace when pace != p.pace.name) {
        await plans.setPace(p.id, TripPace.from(pace));
        changes.add(
          TalkChange('Pace', after: pace == 'full' ? 'Full' : 'Slow'),
        );
      }
      for (final n in list('add')) {
        final x = p.facts.places.where((x) => x.name == n).firstOrNull;
        if (x == null) continue;
        await plans.addMust(p.id, x);
        changes.add(TalkChange(n, after: 'Added', photo: x.photo));
      }
      if (list('remove').isNotEmpty) await plans.replan(p.id);
      return TalkLine.buddy(
        (input['reply'] as String?)?.trim().isNotEmpty ?? false
            ? (input['reply'] as String).trim()
            : 'Done.',
        changes: changes,
      );
    } on BuddyError catch (e) {
      return TalkLine.buddy('${e.message}\n\n$_help', failed: true);
    } catch (_) {
      return const TalkLine.buddy(_help);
    }
  }
}

/// Names of people on a trip besides the person themself.
List<String> othersOn(List<TripPersonRow> people) => [
  for (final p in people)
    if (!p.isMe) p.name,
];
