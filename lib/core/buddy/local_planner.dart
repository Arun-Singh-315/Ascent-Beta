import 'package:intl/intl.dart';

import '../services/quick_add_parser.dart';
import 'buddy_agent.dart' show BuddyTurn;
import 'buddy_plan.dart';
import 'buddy_pulse.dart';

/// Buddy's planner that runs on the phone: no key, no internet. It asks a
/// few tap-to-answer questions (what has to happen, how long, when you
/// think best), then fits everything into the free gaps of the day. Same
/// plan shape as the AI's, so the same draft and Plan ready card show it.
///
/// Pure: give it the time, what's already booked and a few suggestions.
class LocalPlanner {
  LocalPlanner({
    required this.now,
    required String request,
    List<String> suggestions = const [],
    List<(DateTime, DateTime)> busy = const [],
  }) : _suggestions = suggestions,
       _busy = busy {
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
    _say(
      'Let’s plan $_label. What has to happen? Tap below or type a few '
      'things, like “gym 45m, call mom at 7”.',
      _pickReplies(),
    );
  }

  final DateTime now;
  final List<String> _suggestions;
  final List<(DateTime, DateTime)> _busy;
  late final DateTime _start;
  late final String _label;

  /// The conversation as the screen shows it; the plan joins it when ready.
  final List<BuddyTurn> turns = [];

  final _items = <_Item>[];
  _Step _step = _Step.pick;
  final _lengthQueue = <_Item>[];
  _Energy _energy = _Energy.any;
  Map<String, dynamic>? _plan;
  int _version = 0;

  static const done = 'That’s all';
  static const _lengths = ['15 min', '30 min', '1 h', '2 h'];
  static const _early = 'Early on', _late = 'Later on', _any = 'Doesn’t matter';

  /// The plan so far (a draft until [ready]), or null before anything.
  Map<String, dynamic>? get plan => _plan;
  bool get ready => _step == _Step.ready;

  /// Id of the current plan, new each time it changes (for adding/Undo).
  String get planId => 'local-$_version';

  void answer(String text) {
    final said = text.trim();
    if (said.isEmpty) return;
    turns.add(BuddyTurn.user(said));
    switch (_step) {
      case _Step.pick:
        if (_isDone(said)) {
          if (_items.isEmpty) {
            _say('Tell me at least one thing to plan.', _pickReplies());
          } else {
            _afterPick();
          }
          return;
        }
        final added = _add(said);
        _draft();
        _say(
          added.isEmpty
              ? 'Didn’t catch that. What has to happen?'
              : 'Got it: ${added.map((i) => i.title).join(', ')}. Anything '
                    'else?',
          _pickReplies(),
        );
      case _Step.lengths:
        final item = _lengthQueue.removeAt(0);
        item.minutes = _minutesFrom(said) ?? 30;
        _draft();
        _askLength();
      case _Step.energy:
        _energy = switch (said) {
          _early => _Energy.early,
          _late => _Energy.late,
          _ => _Energy.any,
        };
        _finish();
      case _Step.ready:
        final added = _add(said);
        if (added.isEmpty) {
          _say('Tap a row to change it, or type something to add.', const []);
          return;
        }
        _build();
        _say(
          'Added ${added.map((i) => i.title).join(', ')}. Here’s the new '
          'plan.',
          const [],
        );
        _showPlan();
    }
  }

  /// Keeps the person's own changes to the plan (from the card).
  void edit(Map<String, dynamic> plan) {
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
    _plan = {...plan};
    _version++;
    _showPlan();
  }

  // -- Steps ------------------------------------------------------------------

  void _afterPick() {
    _step = _Step.lengths;
    _lengthQueue
      ..clear()
      ..addAll(_items.where((i) => i.minutes == null && !i.fixed).take(3));
    _askLength();
  }

  void _askLength() {
    if (_lengthQueue.isNotEmpty) {
      _say('How long for ${_lengthQueue.first.title}?', _lengths);
      return;
    }
    if (_items.where((i) => !i.fixed).length >= 2) {
      _step = _Step.energy;
      _say('When do you think best?', const [_early, _late, _any]);
      return;
    }
    _finish();
  }

  void _finish() {
    _build();
    _say(
      'Here’s your plan. Tap any row to change it, then add it to your day.',
      const [],
    );
    _showPlan();
  }

  // -- Building ---------------------------------------------------------------

  /// Fixed things keep their time; the rest go into the earliest free gaps
  /// from the start of the window, the longest first or last by energy.
  void _build() {
    _step = _Step.ready;
    final flexible = [
      for (final i in _items)
        if (!i.fixed) i,
    ];
    for (final i in flexible) {
      i.minutes ??= 30;
    }
    if (_energy != _Energy.any) {
      flexible.sort(
        (a, b) => _energy == _Energy.early
            ? b.minutes!.compareTo(a.minutes!)
            : a.minutes!.compareTo(b.minutes!),
      );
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
    _plan = _toPlan(ready: true);
  }

  void _draft() {
    _version++;
    _plan = _toPlan(ready: false);
  }

  Map<String, dynamic> _toPlan({required bool ready}) {
    final day = DateTime(_start.year, _start.month, _start.day);
    return {
      'title': switch (_label) {
        'tomorrow' => 'Tomorrow',
        'your evening' => 'Your evening',
        _ => 'Today',
      },
      'ready': ready,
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
  }

  /// The plan card sits right after the message that made it ready; when
  /// the plan changes, the card moves to the newest message.
  void _showPlan() {
    turns.removeWhere((t) => t.role == 'plan');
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
      if (title.isEmpty) continue;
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

  static int? _minutesFrom(String text) {
    final m = RegExp(
      r'(\d+(?:\.\d+)?)\s*(h|hr|hrs|hour|hours|m|min|mins|minutes)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return int.tryParse(text.trim());
    final n = double.parse(m.group(1)!);
    return (m.group(2)!.toLowerCase().startsWith('h') ? n * 60 : n).round();
  }

  static bool _isDone(String said) {
    final s = said.toLowerCase().replaceAll('’', "'");
    return s == "that's all" ||
        s == 'thats all' ||
        s == 'done' ||
        s == 'no' ||
        s == 'nothing else' ||
        s == "that's it";
  }

  List<String> _pickReplies() {
    final taken = {for (final i in _items) i.title.toLowerCase()};
    final picks = <String>[];
    for (final s in _suggestions) {
      final title = _tidy(parseQuickAdd(s, now).title);
      if (title.isEmpty || !taken.add(title.toLowerCase())) continue;
      picks.add(s);
      if (picks.length == 3) break;
    }
    return [...picks, if (_items.isNotEmpty) done];
  }

  void _say(String text, List<String> replies) =>
      turns.add(BuddyTurn.assistant(text, replies: replies));
}

enum _Step { pick, lengths, energy, ready }

enum _Energy { early, late, any }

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
  final bool fixed;
  final List<int> repeat;

  DateTime? get at {
    final hm = parseHm(time);
    if (hm == null || day == null) return null;
    return DateTime(day!.year, day!.month, day!.day, hm.$1, hm.$2);
  }
}
