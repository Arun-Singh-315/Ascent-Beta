import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../medicine/medicine_service.dart';

/// What a suggestion tidies.
enum TidyKind { lateTodos, oldReminders, lookAlikeMedicines, lookAlikePlaces }

/// One thing Ascent could tidy. It only suggests: nothing changes until the
/// user taps the action, and every action has an Undo.
class TidySuggestion {
  const TidySuggestion({
    required this.kind,
    required this.key,
    required this.title,
    required this.detail,
    required this.action,
    this.ids = const [],
    this.names = const [],
    this.route,
  });

  final TidyKind kind;

  /// Stable id, used to remember "Not now".
  final String key;
  final String title, detail;

  /// The button label ("Move to Someday").
  final String action;

  /// The rows it touches (task, reminder or medicine ids).
  final List<int> ids;

  /// For look-alike places: [keep, replace].
  final List<String> names;

  /// When the action is "go and look", where to go.
  final String? route;
}

/// To-dos this many days late count as a pile worth moving.
const tidyLateDays = 7;

/// Finished or switched-off reminders older than this are clutter.
const tidyOldReminderDays = 30;

String _plural(int n, String one, String many) => n == 1 ? one : many;

/// "Homœopathy!" → "homoeopathy". Folds case, common accents and
/// punctuation so look-alikes compare equal.
String tidyNormalize(String s) {
  const folds = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ä': 'a',
    'ã': 'a',
    'å': 'a',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'ö': 'o',
    'õ': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ñ': 'n',
    'ç': 'c',
    'œ': 'oe',
    'æ': 'ae',
  };
  final out = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final f = folds[ch] ?? ch;
    if (RegExp(r'[a-z0-9]').hasMatch(f) || f.length > 1) out.write(f);
  }
  return out.toString();
}

/// Edit distance, stopping early once it passes [max].
int _distance(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var best = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (cur[j] < best) best = cur[j];
    }
    if (best > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

/// Whether two names are probably the same thing typed twice: equal once
/// normalised, or one letter apart when long enough for that to be a typo.
bool tidyLookAlike(String a, String b) {
  final x = tidyNormalize(a), y = tidyNormalize(b);
  if (x.isEmpty || y.isEmpty) return false;
  if (x == y) return true;
  final short = x.length < y.length ? x.length : y.length;
  return short >= 5 && _distance(x, y, 1) <= 1;
}

/// To-dos still open more than [tidyLateDays] days after their day.
List<Task> lateTodos(Iterable<Task> tasks, DateTime now) {
  final cutoff = DateTime(now.year, now.month, now.day - tidyLateDays);
  return [
    for (final t in tasks)
      if (t.actualCompletedDate == null &&
          !t.isArchived &&
          !t.isDailyStanding &&
          t.plannedDate != null &&
          t.plannedDate!.isBefore(cutoff) &&
          !MedicineService.isDoseTask(t.title, t.notes))
        t,
  ];
}

/// Reminders that will never ring again and are only clutter: switched off
/// a month ago or more, or the old per-dose mirrors (doses ring from their
/// logs now).
List<Reminder> oldReminders(Iterable<Reminder> reminders, DateTime now) {
  final cutoff = now.subtract(const Duration(days: tidyOldReminderDays));
  return [
    for (final r in reminders)
      if (!r.isActive &&
          (r.scheduledAt.isBefore(cutoff) ||
              MedicineService.isDoseReminder(r.title, r.linkedTaskId)))
        r,
  ];
}

/// Pairs of active medicines of the same form whose names look alike
/// ("Homeopathy" and "Homoeopathy"). Different forms ("Tablet" and
/// "Drops") are different medicines, so they never pair.
List<List<Medicine>> lookAlikeMedicines(Iterable<Medicine> medicines) {
  final active = [
    for (final m in medicines)
      if (m.isActive) m,
  ];
  // Medicines that look alike, directly or through another, share a group,
  // so three "Homeopathy"s are one suggestion rather than three pairs.
  final group = List<int>.generate(active.length, (i) => i);
  int root(int i) => group[i] == i ? i : group[i] = root(group[i]);
  for (var i = 0; i < active.length; i++) {
    for (var j = i + 1; j < active.length; j++) {
      if (active[i].type == active[j].type &&
          tidyLookAlike(active[i].name, active[j].name)) {
        group[root(j)] = root(i);
      }
    }
  }
  final byRoot = <int, List<Medicine>>{};
  for (var i = 0; i < active.length; i++) {
    byRoot.putIfAbsent(root(i), () => []).add(active[i]);
  }
  return [
    for (final g in byRoot.values)
      if (g.length > 1) g,
  ];
}

/// Place names typed two ways, most-used first: [(keep, replace)].
List<(String, String)> lookAlikePlaces(Iterable<VisitRow> visits) {
  final uses = <String, int>{};
  for (final v in visits) {
    if (v.deletedAt != null || !v.named) continue;
    final name = v.name.trim();
    if (name.isEmpty) continue;
    uses[name] = (uses[name] ?? 0) + 1;
  }
  final names = uses.keys.toList()
    ..sort((a, b) {
      final c = uses[b]!.compareTo(uses[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  final out = <(String, String)>[];
  final taken = <String>{};
  for (var i = 0; i < names.length; i++) {
    if (taken.contains(names[i])) continue;
    for (var j = i + 1; j < names.length; j++) {
      if (taken.contains(names[j])) continue;
      if (tidyLookAlike(names[i], names[j])) {
        out.add((names[i], names[j]));
        taken.add(names[j]);
      }
    }
  }
  return out;
}

/// Reads the data, builds suggestions, and applies them with Undo.
class TidyService {
  TidyService(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() clock;

  /// "Not now" hides a suggestion for this long; it comes back only if the
  /// clutter is still there.
  static const notNowFor = Duration(days: 30);
  static String _dismissKey(String key) => 'tidy:$key';

  Future<List<TidySuggestion>> suggestions() async {
    final now = clock();
    final out = <TidySuggestion>[];

    final late = lateTodos(await db.select(db.taskTable).get(), now);
    if (late.isNotEmpty) {
      final n = late.length;
      out.add(
        TidySuggestion(
          kind: TidyKind.lateTodos,
          key: 'late_todos',
          title: '$n ${_plural(n, 'to-do is', 'to-dos are')} over a week late',
          detail:
              'Move ${_plural(n, 'it', 'them')} to Someday, without a date, '
              'until you pick a day.',
          action: 'Move to Someday',
          ids: [for (final t in late) t.id],
        ),
      );
    }

    final reminders = <Reminder>[];
    for (final r in oldReminders(
      await db.select(db.reminderTable).get(),
      now,
    )) {
      // Reminders that belong to a plan stay with their plan.
      if (await db.reminderDao.getReminderProtection(r.id) == null) {
        reminders.add(r);
      }
    }
    if (reminders.isNotEmpty) {
      final n = reminders.length;
      out.add(
        TidySuggestion(
          kind: TidyKind.oldReminders,
          key: 'old_reminders',
          title: '$n old ${_plural(n, 'reminder', 'reminders')}',
          detail: 'Finished or switched off, and they will not ring again.',
          action: 'Clear',
          ids: [for (final r in reminders) r.id],
        ),
      );
    }

    for (final g in lookAlikeMedicines(
      await db.select(db.medicineTable).get(),
    )) {
      final names = [for (final m in g) m.name.trim()];
      final same = names.toSet().length == 1;
      out.add(
        TidySuggestion(
          kind: TidyKind.lookAlikeMedicines,
          key: 'medicine:${[for (final m in g) m.id].join('-')}',
          title: same
              ? '${g.length} medicines named “${names.first}”'
              : g.length == 2
              ? '“${names[0]}” and “${names[1]}”'
              : '${g.length} medicines look alike',
          detail: [
            if (!same && g.length > 2) '${names.join(', ')}.',
            'If one is a duplicate, stop or delete it.',
          ].join(' '),
          action: 'Review',
          ids: [for (final m in g) m.id],
          route: '/medicine',
        ),
      );
    }

    for (final (keep, replace) in lookAlikePlaces(
      await db.select(db.visitTable).get(),
    )) {
      out.add(
        TidySuggestion(
          kind: TidyKind.lookAlikePlaces,
          key: 'place:${tidyNormalize(keep)}|${tidyNormalize(replace)}',
          title: '“$replace” looks like “$keep”',
          detail: 'Use one name so visits to this place add up.',
          action: 'Use “$keep”',
          names: [keep, replace],
        ),
      );
    }

    final shown = <TidySuggestion>[];
    for (final s in out) {
      if (!await db.insightDismissalDao.isDismissedOrSnoozed(
        _dismissKey(s.key),
      )) {
        shown.add(s);
      }
    }
    return shown;
  }

  Future<void> notNow(TidySuggestion s) =>
      db.insightDismissalDao.recordDismissal(
        _dismissKey(s.key),
        snoozedUntil: clock().add(notNowFor),
      );

  /// Applies [s] and returns its undo. "Go and look" suggestions change
  /// nothing, so their undo does nothing.
  Future<Future<void> Function()> apply(TidySuggestion s) async {
    switch (s.kind) {
      case TidyKind.lateTodos:
        return _toSomeday(s.ids);
      case TidyKind.oldReminders:
        return _clearReminders(s.ids);
      case TidyKind.lookAlikePlaces:
        return _renamePlace(s.names[1], s.names[0]);
      case TidyKind.lookAlikeMedicines:
        return () async {};
    }
  }

  Future<Future<void> Function()> _toSomeday(List<int> ids) async {
    final moved = await db.taskDao.letGoMany(ids);
    return () => db.taskDao.restoreExactDates(moved);
  }

  Future<Future<void> Function()> _clearReminders(List<int> ids) async {
    late List<Reminder> rows;
    late List<ThoughtReminderLink> links;
    await db.transaction(() async {
      rows = await (db.select(
        db.reminderTable,
      )..where((r) => r.id.isIn(ids) & r.isActive.equals(false))).get();
      final gone = [for (final r in rows) r.id];
      links = await (db.select(
        db.thoughtReminderLinkTable,
      )..where((l) => l.reminderId.isIn(gone))).get();
      await (db.delete(
        db.thoughtReminderLinkTable,
      )..where((l) => l.reminderId.isIn(gone))).go();
      await (db.delete(db.reminderTable)..where((r) => r.id.isIn(gone))).go();
    });
    return () => db.transaction(() async {
      for (final r in rows) {
        await db
            .into(db.reminderTable)
            .insert(r.toCompanion(true), mode: InsertMode.insertOrIgnore);
      }
      for (final l in links) {
        await db
            .into(db.thoughtReminderLinkTable)
            .insert(l.toCompanion(true), mode: InsertMode.insertOrIgnore);
      }
    });
  }

  Future<Future<void> Function()> _renamePlace(String from, String to) async {
    final changed = <String>[];
    await db.transaction(() async {
      final rows = await (db.select(
        db.visitTable,
      )..where((v) => v.name.equals(from) & v.deletedAt.isNull())).get();
      final at = clock();
      for (final v in rows) {
        changed.add(v.id);
        await (db.update(db.visitTable)..where((x) => x.id.equals(v.id))).write(
          VisitTableCompanion(name: Value(to), updatedAt: Value(at)),
        );
      }
    });
    return () => db.transaction(() async {
      await (db.update(db.visitTable)..where((x) => x.id.isIn(changed))).write(
        VisitTableCompanion(name: Value(from), updatedAt: Value(clock())),
      );
    });
  }
}
