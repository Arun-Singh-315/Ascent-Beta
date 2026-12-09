import 'package:intl/intl.dart';

import '../services/quick_add_parser.dart';
import 'buddy_agent.dart' show BuddyTurn;
import 'buddy_plan.dart';
import 'buddy_pulse.dart';

/// Buddy's planner that runs on the phone: no key, no internet.
///
/// Plan first, then refine, like chatting: as soon as it knows one thing to
/// do it shows a plan, fitted into the free gaps of the day. Every message
/// after that changes it ("move gym to 7", "drop dsa", "gym 1h", "add read
/// 20m", "lighter", "start 30 min later") and a new version appears, with a
/// short note of what changed. Same plan shape as the AI's, so the same
/// living card shows it.
///
/// Pure: give it the time, what's already booked and a few suggestions.
class LocalPlanner {
  LocalPlanner({
    required this.now,
    required String request,
    List<String> suggestions = const [],
    List<(DateTime, DateTime)> busy = const [],
    Map<String, int> lengths = const {},
  }) : _suggestions = suggestions,
       _busy = busy,
       _lengths = lengths {
    final r = request.toLowerCase();
    final today = DateTime(now.year, now.month, now.day);
    if (r.contains('tomorrow') || now.hour >= 21) {
      _start = today.add(const Duration(days: 1, hours: 9));
      _label = 'tomorrow';
    } else if (r.contains('evening') || r.contains('tonight')) {
      final five = today.add(const Duration(hours: 17));
      _start = now.isAfter(five) ? now : five;
      _label = 'your evening';
    } else {
      final seven = today.add(const Duration(hours: 7));
      _start = now.isAfter(seven) ? now : seven;
      _label = 'today';
    }
    turns.add(BuddyTurn.user(request));
    // "Plan my evening: gym, dsa 1h" plans straight away.
    final rest = request
        .replaceFirst(_planWords, '')
        .replaceAll(_filler, '')
        .trim();
    if (_planWords.hasMatch(request) &&
        rest.isNotEmpty &&
        _add(rest).isNotEmpty) {
      _build('First go');
      _say('Here’s $_label. Tell me what to change.', _tweaks());
    } else {
      _say(
        'What has to happen $_label? Type a few things, like “gym 45m, '
        'call mom at 7”.',
        _pickReplies(),
      );
    }
  }

  final DateTime now;
  final List<String> _suggestions;
  final List<(DateTime, DateTime)> _busy;

  /// How long they usually make things (lowercase title → minutes),
  /// learned from plans they added.
  final Map<String, int> _lengths;
  late DateTime _start;
  late final String _label;

  /// The conversation as the screen shows it; each plan version joins it.
  final List<BuddyTurn> turns = [];

  final _items = <_Item>[];
  Map<String, dynamic>? _plan;
  int _version = 0;

  static final _planWords = RegExp(
    r'^\s*(help me\s+)?plan\s+(my\s+|the\s+)?(day|evening|tonight|tomorrow|morning)?\s*[:,-]?\s*',
    caseSensitive: false,
  );

  /// Words around a plan request that aren't things to do.
  static final _filler = RegExp(
    r'^(with me|together|for me|please)\b\s*|\s*\b(with me|together|for me|please)$',
    caseSensitive: false,
  );

  static const later = planTweakLater;
  static const addBreak = planTweakBreak;
  static const lighter = planTweakLighter;

  /// The newest plan, or null before there is one.
  Map<String, dynamic>? get plan => _plan;
  bool get ready => _plan != null;

  /// Id of the newest version (for adding and Undo).
  String get planId => 'local-$_version';

  void answer(String text) {
    final said = text.trim();
    if (said.isEmpty) return;
    turns.add(BuddyTurn.user(said));
    final change = _apply(said);
    if (change == null) {
      _say(
        _items.isEmpty
            ? 'Didn’t catch that. What has to happen?'
            : 'Didn’t catch that. Try “move gym to 7”, “drop gym” or '
                  '“add read 20m”.',
        _items.isEmpty ? _pickReplies() : _tweaks(),
      );
      return;
    }
    final first = _plan == null;
    _build(change);
    _say(first ? 'Here’s $_label. Tell me what to change.' : '$change.', [
      ..._tweaks(),
    ]);
  }

  /// The person changed the plan on its card: keep it as the newest
  /// version, in place (no new message).
  void edit(Map<String, dynamic> plan) {
    _load(plan);
    _plan = {...plan};
    final at = turns.lastIndexWhere((t) => t.role == 'plan');
    // Same id: the card morphs from what it showed a moment ago.
    if (at < 0) _version++;
    final turn = BuddyTurn.plan(_plan!, planId);
    if (at < 0) {
      turns.add(turn);
    } else {
      turns[at] = turn;
    }
  }

  /// Takes [plan]'s rows as they are: every row keeps its time.
  void _load(Map<String, dynamic> plan) {
    _items
      ..clear()
      ..addAll([
        for (final i in planItems(plan))
          _Item(
            title: i['title'] as String? ?? '',
            day: DateTime.tryParse(i['date'] as String? ?? ''),
            time: i['time'] as String?,
            minutes: (i['minutes'] as num?)?.toInt(),
            fixed: true,
            repeat: repeatDays(i),
          ),
      ]);
  }

  // -- Understanding a change -------------------------------------------------

  /// Applies what they said to the items; returns the change note, or null
  /// when nothing was understood.
  String? _apply(String said) {
    final lower = said.toLowerCase().replaceAll('’', "'");
    if (_items.isNotEmpty) {
      // Tap answers change the times on the card itself, fixed rows too.
      if (_plan != null) {
        if (planTweaked(_plan!, said) case final tweaked?) {
          final later = RegExp(r'(\d+)').firstMatch(lower);
          if (later != null && !lower.contains('break')) {
            _start = _start.add(Duration(minutes: int.parse(later.group(1)!)));
          }
          _load(tweaked);
          return tweaked['change'] as String;
        }
      }
      if (lower == 'break') {
        _items.add(_Item(title: 'Break', minutes: 15));
        return 'Added a 15 min break';
      }
      if (lower.contains('tired') && _plan != null) {
        if (planTweaked(_plan!, planTweakLighter) case final tweaked?) {
          _load(tweaked);
          return tweaked['change'] as String;
        }
      }
      final remove = RegExp(
        r'^(remove|delete|drop|skip|cancel|no)\s+(.+)$',
      ).firstMatch(lower);
      if (remove != null) {
        final hit = _find(remove.group(2)!);
        if (hit != null) {
          _items.remove(hit);
          return 'Removed ${hit.title}';
        }
      }
      final move = RegExp(r'^move\s+(.+?)\s+to\s+(.+)$').firstMatch(lower);
      if (move != null) {
        final hit = _find(move.group(1)!);
        final r = parseQuickAdd('x at ${move.group(2)}', now);
        if (hit != null && r.hour != null) {
          _setTime(hit, r.day, r.hour!, r.minute ?? 0);
          return 'Moved ${hit.title} to ${planTimeLabel(hit.time)}';
        }
      }
      // "gym 1h" or "gym at 7" changes a thing that's already there.
      final r = parseQuickAdd(said, now);
      final hit = _find(r.title, exact: true);
      if (hit != null && (r.hour != null || r.durationMinutes != null)) {
        if (r.durationMinutes != null) hit.minutes = r.durationMinutes;
        if (r.hour != null) _setTime(hit, r.day, r.hour!, r.minute ?? 0);
        return r.hour != null
            ? 'Moved ${hit.title} to ${planTimeLabel(hit.time)}'
            : '${hit.title} is now ${_lengthLabel(hit.minutes!)}';
      }
    }
    final text = said.replaceFirst(
      RegExp(r'^(add|also|plus)\s+', caseSensitive: false),
      '',
    );
    final added = _add(text);
    if (added.isEmpty) return null;
    return 'Added ${added.map((i) => i.title).join(', ')}';
  }

  _Item? _find(String words, {bool exact = false}) {
    final w = words.trim().toLowerCase();
    if (w.isEmpty) return null;
    for (final i in _items) {
      if (i.title.toLowerCase() == w) return i;
    }
    if (exact) return null;
    for (final i in _items) {
      if (i.title.toLowerCase().contains(w) ||
          w.contains(i.title.toLowerCase())) {
        return i;
      }
    }
    return null;
  }

  void _setTime(_Item i, DateTime? day, int h, int m) {
    i
      ..fixed = true
      ..day = day ?? i.day ?? DateTime(_start.year, _start.month, _start.day)
      ..time = formatHm(h, m);
  }

  static String _lengthLabel(int m) =>
      m >= 60 && m % 60 == 0 ? '${m ~/ 60} h' : '$m min';

  // -- Building ---------------------------------------------------------------

  /// Fixed things keep their time; the rest go, in order, into the earliest
  /// free gaps from the start of the window.
  void _build(String change) {
    final flexible = [
      for (final i in _items)
        if (!i.fixed) i,
    ];
    for (final i in flexible) {
      i.minutes ??= _lengths[i.title.toLowerCase()] ?? 30;
    }
    final busy = [
      ..._busy,
      for (final i in _items)
        if (i.fixed && i.at != null)
          (i.at!, i.at!.add(Duration(minutes: i.minutes ?? 30))),
    ];
    final slots = replanSlots(
      [
        for (final (n, i) in flexible.indexed)
          PulseTask(id: n, title: i.title, minutes: i.minutes),
      ],
      busy,
      // replanSlots starts at the next quarter after this.
      _start.subtract(const Duration(minutes: 1)),
    );
    for (final (n, i) in flexible.indexed) {
      final at = slots[n];
      if (at == null) continue;
      i.day = DateTime(at.year, at.month, at.day);
      i.time = formatHm(at.hour, at.minute);
    }
    _version++;
    final day = DateTime(_start.year, _start.month, _start.day);
    _plan = {
      'title': switch (_label) {
        'tomorrow' => 'Tomorrow',
        'your evening' => 'Your evening',
        _ => 'Today',
      },
      'ready': true,
      'change': change,
      'items': [
        for (final i in _items)
          {
            'kind': 'todo',
            'title': i.title,
            'date': DateFormat('yyyy-MM-dd').format(i.day ?? day),
            'time': ?i.time,
            'minutes': ?i.minutes,
            if (i.repeat.isNotEmpty) 'repeat': i.repeat,
          },
      ],
    };
    turns.add(BuddyTurn.plan(_plan!, planId));
  }

  // -- Reading what they said -------------------------------------------------

  List<_Item> _add(String text) {
    final added = <_Item>[];
    final day = DateTime(_start.year, _start.month, _start.day);
    for (final part in text.split(RegExp(r',|\n|;|\s+and\s+|\s+\+\s+'))) {
      if (part.trim().isEmpty) continue;
      final r = parseQuickAdd(part.trim(), now);
      final title = _tidy(r.title);
      // Something to do has at least one letter or digit.
      if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(title)) continue;
      final item = _Item(
        title: title,
        day: r.day ?? day,
        time: r.hour == null ? null : formatHm(r.hour!, r.minute ?? 0),
        minutes: r.durationMinutes,
        fixed: r.hour != null,
      );
      _items.add(item);
      added.add(item);
    }
    return added;
  }

  static String _tidy(String s) {
    final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  /// Your usual things not in the plan yet (up to [max]).
  List<String> _pickReplies({int max = 3}) {
    final taken = {for (final i in _items) i.title.toLowerCase()};
    final picks = <String>[];
    for (final s in _suggestions) {
      final title = _tidy(parseQuickAdd(s, now).title);
      if (title.isEmpty || !taken.add(title.toLowerCase())) continue;
      picks.add(s);
      if (picks.length == max) break;
    }
    return picks;
  }

  /// Quick changes after a plan, then one of your usual things.
  List<String> _tweaks() => [
    later,
    if (!_items.any((i) => i.title == 'Break')) addBreak,
    lighter,
    ..._pickReplies(max: 1),
  ].take(4).toList();

  void _say(String text, List<String> replies) =>
      turns.add(BuddyTurn.assistant(text, replies: replies));
}

class _Item {
  _Item({
    required this.title,
    this.day,
    this.time,
    this.minutes,
    this.fixed = false,
    this.repeat = const [],
  });
  final String title;
  DateTime? day;
  String? time;
  int? minutes;
  bool fixed;
  final List<int> repeat;

  DateTime? get at {
    final hm = parseHm(time);
    if (hm == null || day == null) return null;
    return DateTime(day!.year, day!.month, day!.day, hm.$1, hm.$2);
  }
}
