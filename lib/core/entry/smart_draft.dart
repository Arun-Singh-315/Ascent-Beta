/// One engine behind adding a medicine, whichever way it comes in: a typed
/// or spoken line, a pick from the catalog, one taken before, a pasted list
/// or the text of a photo. Each becomes a filled [MedicineEntry] that only
/// needs a look and a Save. What the person said wins, then what they did
/// last time, then the catalog.
library;

import 'dart:convert';

import '../database/app_database.dart';
import '../medicine/medicine_catalog.dart';

/// The parts of the day the time chips offer.
enum DaySlot {
  morning('Morning', '08:30', 4, 12),
  afternoon('Afternoon', '14:00', 12, 17),
  night('Night', '21:30', 17, 28);

  const DaySlot(this.label, this.usual, this.from, this.to);
  final String label;

  /// The time until their own medicines say otherwise.
  final String usual;
  final int from, to;

  bool holds(String time) {
    final h = int.parse(time.substring(0, 2));
    return (h >= from && h < to) || h + 24 < to;
  }
}

/// When they usually take something in each part of the day: the time most
/// of [medicines] use, else [DaySlot.usual].
Map<DaySlot, String> usualTimes(Iterable<Medicine> medicines) {
  final counts = <String, int>{};
  for (final m in medicines) {
    for (final t in timesOf(m)) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
  }
  return {
    for (final s in DaySlot.values)
      s:
          ([
                for (final t in counts.keys)
                  if (s.holds(t)) t,
              ]..sort((a, b) {
                final by = counts[b]!.compareTo(counts[a]!);
                return by != 0 ? by : a.compareTo(b);
              }))
              .firstOrNull ??
          s.usual,
  };
}

List<String> timesOf(Medicine m) {
  try {
    return [...(jsonDecode(m.scheduledTimes) as List).cast<String>()];
  } catch (_) {
    return const [];
  }
}

/// A filled medicine, ready to check and save.
class MedicineEntry {
  const MedicineEntry({
    required this.name,
    required this.dose,
    required this.times,
    this.form = 'tablet',
    this.system = MedicineSystem.allopathy,
    this.everyDays = 1,
    this.days = 5,
    this.food = FoodTiming.any,
    this.note = '',
    this.purpose = '',
    this.planId,
    this.from = EntrySource.typed,
  });

  final String name;

  /// As it is kept and shown ("650 mg tablet", "30C globules · 4 pills").
  final String dose;
  final String form;
  final MedicineSystem system;

  /// "HH:mm", earliest first.
  final List<String> times;
  final int everyDays, days;
  final FoodTiming food;

  /// Anything else to remember, beside [food].
  final String note;
  final String purpose;

  /// The care plan it was in last time (whose it is and what for).
  final int? planId;

  /// Where the filled values came from.
  final EntrySource from;

  /// [food] and [note] in one line, the way a medicine keeps them.
  String get instructions => [
    if (food != FoodTiming.any) food.label,
    if (note.trim().isNotEmpty) note.trim(),
  ].join(' · ');

  MedicineEntry copyWith({
    String? name,
    String? dose,
    List<String>? times,
    String? form,
    MedicineSystem? system,
    int? everyDays,
    int? days,
    FoodTiming? food,
    String? note,
    String? purpose,
    EntrySource? from,
  }) => MedicineEntry(
    name: name ?? this.name,
    dose: dose ?? this.dose,
    times: times == null ? this.times : ([...times.toSet()]..sort()),
    form: form ?? this.form,
    system: system ?? this.system,
    everyDays: everyDays ?? this.everyDays,
    days: days ?? this.days,
    food: food ?? this.food,
    note: note ?? this.note,
    purpose: purpose ?? this.purpose,
    planId: planId,
    from: from ?? this.from,
  );

  /// A new form renames it inside the dose and brings its usual amount,
  /// keeping an amount or strength the person gave.
  MedicineEntry withForm(String next) {
    if (next == form) return this;
    final usual = defaultAmountFor(next);
    final parts = dose.split(' · ');
    final said = parts.skip(1).join(' · ');
    final amount = said.isEmpty || said == defaultAmountFor(form)
        ? usual
        : said;
    final word = RegExp('\\b${RegExp.escape(form)}\\b', caseSensitive: false);
    final plain = RegExp(
      '^(?:1 )?${RegExp.escape(form)}\$',
      caseSensitive: false,
    ).hasMatch(parts.first.trim());
    final head = !plain
        ? parts.first.replaceAll(word, next)
        : amount.isEmpty
        ? '1 $next'
        : '${next[0].toUpperCase()}${next.substring(1)}';
    return copyWith(
      form: next,
      dose: [head, if (amount.isNotEmpty) amount].join(' · '),
    );
  }

  MedicineEntry withSystem(MedicineSystem next) {
    final moved = next.forms.contains(form) ? this : withForm(next.forms.first);
    return moved.copyWith(system: next, food: next.food);
  }

  /// A medicine already kept, exactly as it is.
  static MedicineEntry fromMedicine(Medicine m) {
    final parts = m.instructions.split(' · ');
    final food = FoodTiming.values
        .where((f) => f != FoodTiming.any && f.label == parts.first)
        .firstOrNull;
    return MedicineEntry(
      name: m.name,
      dose: m.dosage,
      times: timesOf(m),
      form: m.type,
      system: MedicineSystem.from(m.system),
      everyDays: m.everyDays,
      days: m.durationDays,
      food: food ?? FoodTiming.any,
      note: food == null ? m.instructions : parts.skip(1).join(' · '),
      purpose: m.purpose,
      planId: m.carePlanId,
      from: EntrySource.history,
    );
  }
}

enum EntrySource { typed, history, catalog }

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// "1-0-1", the way a prescription writes morning, afternoon and night.
final _dashes = RegExp(
  r'(?<![\d-])([012½])\s*-\s*([012½])\s*-\s*([012½])(?![\d-])',
);
final _clock = RegExp(
  r'\b(\d{1,2})(?:[:.](\d{2}))?\s*([ap])\.?m\b\.?',
  caseSensitive: false,
);

/// The times a line says itself ("at 7 pm", "after breakfast", "1-0-1"), or
/// null when it says none.
List<String>? timesSaid(String text, Map<DaySlot, String> usual) {
  String two(int n) => n.toString().padLeft(2, '0');
  final clocks = <String>{
    for (final m in _clock.allMatches(text))
      if (int.parse(m[1]!) case final h when h >= 1 && h <= 12)
        if (int.parse(m[2] ?? '0') case final min when min < 60)
          '${two(h % 12 + (m[3]!.toLowerCase() == 'p' ? 12 : 0))}:${two(min)}',
  };
  if (clocks.isNotEmpty) return clocks.toList()..sort();
  final dashes = _dashes.firstMatch(text);
  if (dashes != null) {
    final times = [
      for (final (i, s) in DaySlot.values.indexed)
        if (dashes[i + 1] != '0') usual[s]!,
    ];
    if (times.isNotEmpty) return times;
  }
  final lower = ' ${_norm(text)} ';
  final slots = [
    for (final (slot, words) in const [
      (DaySlot.morning, 'morning|breakfast'),
      (DaySlot.afternoon, 'afternoon|lunch|noon'),
      (DaySlot.night, 'evening|night|dinner|bedtime|before sleep|hs'),
    ])
      if (RegExp(' ($words) ').hasMatch(lower)) usual[slot]!,
  ];
  if (slots.isNotEmpty) return slots;
  return switch (medicineWordsIn(text).frequency) {
    null || DoseFrequency.weekly => null,
    final f => _timesFor(f, usual),
  };
}

List<String> _timesFor(DoseFrequency f, Map<DaySlot, String> usual) {
  final m = usual[DaySlot.morning]!,
      a = usual[DaySlot.afternoon]!,
      n = usual[DaySlot.night]!;
  return switch (f) {
    DoseFrequency.once || DoseFrequency.morning || DoseFrequency.weekly => [m],
    DoseFrequency.bedtime => [n],
    DoseFrequency.twice => [m, n],
    DoseFrequency.thrice => [m, a, n],
    DoseFrequency.fourTimes => f.times,
  };
}

/// Drops what a prescription or a list puts around the name: bullets,
/// numbers and "Tab.", which becomes the form.
String _tidy(String line) {
  var s = line.trim().replaceFirst(RegExp(r'^(?:[-•*]|\d{1,2}[.)])\s+'), '');
  const forms = {
    'tab': 'tablet',
    'cap': 'capsule',
    'syp': 'syrup',
    'syr': 'syrup',
    'inj': 'injection',
  };
  final m = RegExp(
    r'^(tab|cap|syp|syr|inj)(?:let|sule|up|ection)?\b\.?\s+',
    caseSensitive: false,
  ).firstMatch(s);
  if (m != null) {
    s = '${s.substring(m.end)} ${forms[m[1]!.toLowerCase()]}';
  }
  return s;
}

/// The medicine in [history] that [text] names, newest first.
Medicine? takenBefore(String text, Iterable<Medicine> history) {
  final lower = ' ${_norm(text)} ';
  Medicine? best;
  for (final m in history) {
    final n = _norm(m.name);
    if (n.isEmpty || !lower.contains(' $n ')) continue;
    final beats =
        best == null ||
        n.length > _norm(best.name).length ||
        (n.length == _norm(best.name).length &&
            m.startDate.isAfter(best.startDate));
    if (beats) best = m;
  }
  return best;
}

/// One line as a filled medicine. [history] is every medicine kept so far.
MedicineEntry medicineEntry(
  String text, {
  Iterable<Medicine> history = const [],
}) {
  final line = _tidy(text);
  final usual = usualTimes(history);
  final said = medicineWordsIn(line);
  final times = timesSaid(line, usual);
  final before = takenBefore(line, history);
  final MedicineEntry base;
  if (before != null) {
    base = MedicineEntry.fromMedicine(before);
  } else {
    final d = parseMedicineText(line);
    // Nothing is known about it: once a day for a week, and no claim about
    // food the person didn't make.
    final plain = d.known == null;
    base = MedicineEntry(
      name: d.name,
      dose: d.dosage,
      times: _timesFor(plain ? DoseFrequency.once : d.frequency, usual),
      form: d.form,
      system: d.system,
      // A weekly medicine (Vitamin D3 60K) stays weekly until they say
      // "daily": a time of day alone must not make it seven times the dose.
      everyDays: d.everyDays,
      days: plain ? 7 : d.days,
      food: plain && d.system == MedicineSystem.allopathy
          ? FoodTiming.any
          : d.food,
      purpose: d.purpose,
      from: plain ? EntrySource.typed : EntrySource.catalog,
    );
  }
  final everyDays = said.frequency == null
      ? null
      : said.frequency == DoseFrequency.weekly
      ? 7
      : _saysHowOften(line)
      ? 1
      : null;
  return base.copyWith(
    times: times,
    everyDays: everyDays,
    days: said.days,
    food: said.food,
  );
}

bool _saysHowOften(String line) => RegExp(
  r'\b(daily|every ?day|a day|per day|twice|thrice|times|every (?:morning|night)|[bt]ds?|od|qid|\d{1,2} hours)\b',
  caseSensitive: false,
).hasMatch(line);

/// Several lines, typed or pasted: one medicine each, in order.
List<MedicineEntry> medicineEntries(
  String text, {
  Iterable<Medicine> history = const [],
}) => [
  for (final l in text.split('\n'))
    if (l.trim().isNotEmpty) medicineEntry(l, history: history),
];

/// The lines of a photo that look like medicines: ones the catalog or the
/// person's own list knows, ones that start with "Tab." and the like, and
/// ones with a strength or "1-0-1". The doctor's name, the date and the
/// rest are left out.
List<String> medicineLinesIn(
  String text, {
  Iterable<Medicine> history = const [],
}) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.length < 3 || !RegExp('[A-Za-z]{3}').hasMatch(line)) continue;
    final schedule = _dashes.hasMatch(line);
    final looks =
        schedule ||
        takenBefore(line, history) != null ||
        parseMedicineText(line).known != null ||
        _tidy(line) !=
            line.replaceFirst(RegExp(r'^(?:[-•*]|\d{1,2}[.)])\s+'), '') ||
        RegExp(
          r'\b\d+(?:\.\d+)?\s*(mg|mcg|iu)\b',
          caseSensitive: false,
        ).hasMatch(line);
    if (looks && !out.contains(line)) out.add(line);
  }
  return out;
}

/// Medicines whose course is over, newest first and each name once: the
/// "Taken before" chips.
List<Medicine> repeatable(
  Iterable<Medicine> history,
  DateTime now, {
  int limit = 6,
}) {
  bool running(Medicine m) =>
      m.isActive &&
      DateTime(
        m.startDate.year,
        m.startDate.month,
        m.startDate.day + m.durationDays,
      ).isAfter(now);
  final taking = {
    for (final m in history)
      if (running(m)) _norm(m.name),
  };
  final seen = <String>{};
  return [
    for (final m in [
      ...history,
    ]..sort((a, b) => b.startDate.compareTo(a.startDate)))
      if (!taking.contains(_norm(m.name)) && seen.add(_norm(m.name))) m,
  ].take(limit).toList();
}

/// What to suggest for a name being typed: their own medicines first, then
/// the catalog, never the same name twice.
({List<Medicine> mine, List<KnownMedicine> known}) suggestMedicines(
  String query,
  Iterable<Medicine> history, {
  int limit = 5,
}) {
  final q = _norm(query);
  if (q.length < 2) return (mine: const [], known: const []);
  final seen = <String>{};
  final mine = [
    for (final m in [
      ...history,
    ]..sort((a, b) => b.startDate.compareTo(a.startDate)))
      if (_norm(m.name).contains(q) && seen.add(_norm(m.name))) m,
  ].take(3).toList();
  return (
    mine: mine,
    known: [
      for (final k in searchKnownMedicines(query, limit: limit))
        if (!seen.contains(_norm(k.name))) k,
    ].take(limit - mine.length).toList(),
  );
}

/// [text] once [name] is picked: the half-typed name goes, anything said
/// after it ("twice a day") stays.
String pickedLine(String text, String name, {List<String> aliases = const []}) {
  final known = _norm([name, ...aliases].join(' ')).split(' ');
  final words = text.trim().split(RegExp(r'\s+'));
  var i = 0;
  while (i < words.length && known.any((k) => k.startsWith(_norm(words[i])))) {
    i++;
  }
  return [name, ...words.skip(i)].join(' ').trim();
}
