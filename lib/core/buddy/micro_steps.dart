/// Micro steps: the small parts inside one plan step ("Gym" → warm-up,
/// squats, stretch), each with an optional length. They live in the step's
/// to-do notes as tick lines (`☐ Warm-up · 5 min`), the same lines Things
/// already counts as a to-do's steps, so they need no table of their own.
/// Pure, so it is cheap and easy to check.
library;

class MicroStep {
  const MicroStep(this.text, {this.minutes, this.done = false});
  final String text;
  final int? minutes;
  final bool done;

  MicroStep copyWith({
    String? text,
    int? minutes,
    bool? done,
    bool noMinutes = false,
  }) => MicroStep(
    text ?? this.text,
    minutes: noMinutes ? null : (minutes ?? this.minutes),
    done: done ?? this.done,
  );

  /// The note line it is stored as.
  String get line =>
      '${done ? '☑' : '☐'} $text${minutes == null ? '' : ' · $minutes min'}';

  @override
  bool operator ==(Object other) =>
      other is MicroStep &&
      other.text == text &&
      other.minutes == minutes &&
      other.done == done;

  @override
  int get hashCode => Object.hash(text, minutes, done);

  @override
  String toString() => line;
}

final _tick = RegExp(r'^\s*(☐|☑|\[ \]|\[x\])\s+(.*)$', caseSensitive: false);
final _length = RegExp(
  r'\s*[·•-]\s*(\d{1,3})\s*(?:min|mins|m)\s*$',
  caseSensitive: false,
);

/// The micro steps in a to-do's [notes], in order.
List<MicroStep> microSteps(String? notes) => [
  for (final raw in (notes ?? '').split('\n'))
    if (_tick.firstMatch(raw) case final m?)
      if (m.group(2)!.trim().isNotEmpty) _parse(m),
];

MicroStep _parse(RegExpMatch m) {
  final done = m.group(1) == '☑' || m.group(1)!.toLowerCase() == '[x]';
  var text = m.group(2)!.trim();
  int? minutes;
  final len = _length.firstMatch(text);
  if (len != null) {
    minutes = int.parse(len.group(1)!);
    text = text.substring(0, len.start).trim();
  }
  return MicroStep(text, minutes: minutes == 0 ? null : minutes, done: done);
}

/// [notes] with its tick lines replaced by [steps]; any other text stays,
/// and the steps go where the first tick line was (or at the end).
String withMicroSteps(String? notes, List<MicroStep> steps) {
  final lines = (notes ?? '').split('\n');
  final kept = <String>[];
  int? at;
  for (final l in lines) {
    if (_tick.hasMatch(l)) {
      at ??= kept.length;
    } else {
      kept.add(l);
    }
  }
  while (kept.isNotEmpty && kept.last.trim().isEmpty) {
    kept.removeLast();
  }
  final block = [for (final s in steps) s.line];
  final i = at == null || at > kept.length ? kept.length : at;
  return [...kept.take(i), ...block, ...kept.skip(i)].join('\n').trim();
}

/// The sum of the micro steps' lengths, or null when none has one.
int? microTotal(List<MicroStep> steps) {
  final timed = steps.where((s) => s.minutes != null);
  if (timed.isEmpty) return null;
  return timed.fold<int>(0, (n, s) => n + s.minutes!);
}

/// The micro step to do now: the first not done, or null when all are.
int? currentMicro(List<MicroStep> steps) {
  final i = steps.indexWhere((s) => !s.done);
  return i < 0 ? null : i;
}

/// Ready-made micro steps for everyday things, as (part, share of the time).
const _kits = <(List<String>, List<(String, int)>)>[
  (
    ['gym', 'workout', 'exercise', 'weights', 'yoga', 'training'],
    [
      ('Warm-up', 10),
      ('Main sets', 55),
      ('Core', 15),
      ('Stretch and cool down', 15),
      ('Water and log it', 5),
    ],
  ),
  (
    ['run', 'jog', 'cycle', 'cycling', 'swim'],
    [('Warm-up', 15), ('Steady pace', 65), ('Cool down', 15), ('Stretch', 5)],
  ),
  (
    ['dsa', 'leetcode', 'coding practice', 'problems'],
    [
      ('Revise yesterday’s problem', 15),
      ('Solve one easy', 25),
      ('Solve one medium', 45),
      ('Write down the pattern', 15),
    ],
  ),
  (
    [
      'study',
      'revise',
      'revision',
      'learn',
      'lecture',
      'course',
      'chapter',
      'exam',
      'prepare for',
    ],
    [
      ('Skim what it covers', 10),
      ('Deep study', 40),
      ('Short break', 10),
      ('Practice questions', 30),
      ('Recap in your own words', 10),
    ],
  ),
  (
    [
      'deep work',
      'focus',
      'project',
      'code',
      'build',
      'write',
      'report',
      'thesis',
      'assignment',
      'homework',
    ],
    [
      ('Set the goal for this block', 5),
      ('Focus', 40),
      ('Break', 10),
      ('Focus', 35),
      ('Wrap up and note the next step', 10),
    ],
  ),
  (
    ['clean', 'tidy', 'declutter', 'organise', 'organize'],
    [
      ('Clear surfaces', 20),
      ('Put clothes away', 20),
      ('Dust', 20),
      ('Sweep or vacuum', 30),
      ('Take the trash out', 10),
    ],
  ),
  (
    ['cook', 'dinner', 'lunch', 'breakfast', 'meal', 'bake'],
    [('Prep ingredients', 30), ('Cook', 45), ('Eat', 15), ('Clean up', 10)],
  ),
  (
    ['grocer', 'shopping', 'shop', 'market'],
    [
      ('Check what’s missing and list it', 20),
      ('Shop', 60),
      ('Put it away', 20),
    ],
  ),
  (
    ['laundry', 'washing', 'clothes'],
    [
      ('Sort', 10),
      ('Wash', 50),
      ('Hang or dry', 20),
      ('Fold and put away', 20),
    ],
  ),
  (
    ['pack', 'trip', 'travel', 'flight', 'train'],
    [
      ('Clothes', 35),
      ('Toiletries and medicine', 20),
      ('Chargers, ID and documents', 20),
      ('Check tickets and timings', 15),
      ('Last look around', 10),
    ],
  ),
  (
    ['morning routine', 'morning'],
    [
      ('Glass of water', 5),
      ('Brush and wash up', 20),
      ('Stretch', 20),
      ('Breakfast', 35),
      ('Look at today’s plan', 20),
    ],
  ),
  (
    ['wind down', 'night routine', 'bedtime', 'sleep'],
    [
      ('Screens off', 10),
      ('Tidy up', 25),
      ('Pick tomorrow’s top 3', 20),
      ('Read or relax', 45),
    ],
  ),
  (
    ['meeting', 'interview', 'call with', 'presentation', 'pitch', 'demo'],
    [
      ('Read the agenda and notes', 25),
      ('Write your points', 30),
      ('Prepare questions', 20),
      ('Set up and join early', 25),
    ],
  ),
  (['read', 'book'], [('Read', 80), ('Note what stood out', 20)]),
];

/// Suggested micro steps for a step called [title] lasting [minutes] (30
/// when unknown): a kit for everyday things, or get ready / do it / wrap
/// up. Lengths are rounded to 5 minutes and add up to [minutes].
List<MicroStep> breakDown(String title, {int? minutes}) {
  final t = ' ${title.toLowerCase()} ';
  var parts = const [('Get ready', 15), ('Do it', 70), ('Wrap up', 15)];
  for (final (words, kit) in _kits) {
    if (words.any((w) => RegExp('[^a-z]${RegExp.escape(w)}').hasMatch(t))) {
      parts = kit;
      break;
    }
  }
  final total = (minutes == null || minutes <= 0) ? 30 : minutes;
  // Too short to split this finely: keep the biggest parts.
  final fit = (total / 5).floor().clamp(1, parts.length);
  if (fit < parts.length) {
    final keep = ([
      ...parts,
    ]..sort((a, b) => b.$2.compareTo(a.$2))).take(fit).toSet();
    parts = [
      for (final p in parts)
        if (keep.contains(p)) p,
    ];
  }
  // Share whole 5-minute units by weight (each part gets one), largest
  // remainders first; leftover minutes go to the biggest part.
  final weight = parts.fold<int>(0, (n, p) => n + p.$2);
  final units = total ~/ 5;
  final lengths = List<int>.filled(parts.length, 0);
  if (units >= parts.length) {
    final spare = units - parts.length;
    final exact = [for (final p in parts) spare * p.$2 / weight];
    final whole = [for (final e in exact) e.floor()];
    var left = spare - whole.fold<int>(0, (n, w) => n + w);
    final order = [for (var i = 0; i < parts.length; i++) i]
      ..sort((a, b) => (exact[b] - whole[b]).compareTo(exact[a] - whole[a]));
    for (final i in order) {
      if (left == 0) break;
      whole[i]++;
      left--;
    }
    for (var i = 0; i < parts.length; i++) {
      lengths[i] = (whole[i] + 1) * 5;
    }
  }
  var big = 0;
  for (var i = 1; i < parts.length; i++) {
    if (parts[i].$2 > parts[big].$2) big = i;
  }
  lengths[big] += total - lengths.fold<int>(0, (n, m) => n + m);
  return [
    for (final (i, p) in parts.indexed) MicroStep(p.$1, minutes: lengths[i]),
  ];
}
