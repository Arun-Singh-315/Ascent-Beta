import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../promises/promise_service.dart';
import '../travel/booking_service.dart';
import '../travel/travel_service.dart';
import 'buddy_follow_ups.dart';
import 'buddy_pulse.dart';

/// What the buddy can do. Read tools answer from the phone's own data;
/// memory tools keep facts the user shared; propose_plan only *shows* a
/// plan; nothing is added until the user taps Apply.
const buddyTools = <Map<String, dynamic>>[
  {
    'name': 'get_day',
    'description':
        "One day's full picture: things (to-dos and timed activities) with "
        'time, length and done state; reminders; medicine doses and whether '
        'taken; water; focus minutes; money spent. Use for questions about a '
        'specific day and before planning a day.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'date': {'type': 'string', 'description': 'YYYY-MM-DD'},
      },
      'required': ['date'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'list_things',
    'description':
        'Things planned between two dates (inclusive), and optionally the '
        'undated "anytime" to-dos. Use for the week ahead, overdue work, or '
        'checking free time before planning.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'from': {'type': 'string', 'description': 'YYYY-MM-DD'},
        'to': {'type': 'string', 'description': 'YYYY-MM-DD'},
        'include_anytime': {'type': 'boolean'},
      },
      'required': ['from', 'to'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'get_progress',
    'description':
        'Progress over the last N days (1-30): per day things done of '
        'planned, water ml, focus minutes and money spent, plus promises '
        'and their streaks. Use for "how am I doing" and reviews.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'days': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      },
      'required': ['days'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'list_medicines',
    'description':
        'Active medicines with dose, purpose, times of day and instructions.',
    'input_schema': {
      'type': 'object',
      'properties': {},
      'additionalProperties': false,
    },
  },
  {
    'name': 'list_trips',
    'description':
        'Trips: name, dates, budget, people, places visited, and what is '
        'booked (trains, flights, buses, rooms: times, coach and seats, '
        'status) plus anything still missing. Booking numbers and tickets '
        'stay on the phone; the user sees them under Travel.',
    'input_schema': {
      'type': 'object',
      'properties': {},
      'additionalProperties': false,
    },
  },
  {
    'name': 'remember',
    'description':
        'Save a lasting fact the user shared about themselves (routine, '
        'goal, preference, health note, work hours). One short sentence. '
        'Do not save one-off requests.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'fact': {'type': 'string'},
      },
      'required': ['fact'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'forget',
    'description':
        'Remove a remembered fact by its id when it is no longer '
        'true or the user asks.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'id': {'type': 'string'},
      },
      'required': ['id'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'propose_plan',
    'description':
        'Show the plan you are building together: to-dos (optionally timed, '
        'with a length, optionally repeating) and reminders. While you are '
        'still asking questions, send it with ready: false and it updates '
        'the draft at the top of the chat. When nothing is left to ask, send '
        'the whole plan with ready: true; it shows with Add to my day. Each '
        'call replaces the previous plan. Nothing is added until the user '
        'taps; never say it was added.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'title': {'type': 'string', 'description': 'Short plan name'},
        'change': {
          'type': 'string',
          'description':
              'What changed from the previous plan, in a few words '
              '("Moved gym to 7 pm"); leave out for the first plan',
        },
        'ready': {
          'type': 'boolean',
          'description':
              'false while still asking questions (a draft); true when '
              'complete',
        },
        'items': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 40,
          'items': {
            'type': 'object',
            'properties': {
              'kind': {
                'type': 'string',
                'enum': ['todo', 'reminder'],
              },
              'title': {'type': 'string'},
              'date': {'type': 'string', 'description': 'YYYY-MM-DD'},
              'time': {
                'type': 'string',
                'description': 'HH:MM, 24-hour; required for reminders',
              },
              'minutes': {
                'type': 'integer',
                'description': 'Length for timed activities',
              },
              'repeat': {
                'type': 'array',
                'description':
                    'Weekdays it repeats on (1 = Monday … 7 = Sunday), for '
                    'routines; leave out for one-offs',
                'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
              },
            },
            'required': ['kind', 'title', 'date'],
            'additionalProperties': false,
          },
        },
      },
      'required': ['title', 'items'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'get_pulse',
    'description':
        'Right now at a glance: what slipped by today (timed to-dos past '
        'their time), to-dos left over from earlier days, doses waiting, '
        'water so far against the goal, what is next, how many are done, '
        'and follow-ups that are due. Call it first whenever they open a '
        'chat, check in, or ask how they are doing.',
    'input_schema': {
      'type': 'object',
      'properties': {},
      'additionalProperties': false,
    },
  },
  {
    'name': 'follow_up_later',
    'description':
        'Remember to ask how something went. Use it whenever they say they '
        'will do something ("I\'ll study at 7", "kal bank call karunga"). '
        'ask_at is a little after it should be done. Link task_id when it '
        'is one of their to-dos.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'what': {
          'type': 'string',
          'description': 'Short, in their words: "Call the bank"',
        },
        'ask_at': {'type': 'string', 'description': 'YYYY-MM-DDTHH:MM'},
        'task_id': {'type': 'integer'},
      },
      'required': ['what', 'ask_at'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'list_follow_ups',
    'description': 'Everything you said you would ask them about, still open.',
    'input_schema': {
      'type': 'object',
      'properties': {},
      'additionalProperties': false,
    },
  },
  {
    'name': 'answer_follow_up',
    'description':
        'Record how a follow-up went once they tell you: done, not_yet '
        '(give ask_again_at to ask again later) or dropped.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'id': {'type': 'string'},
        'status': {
          'type': 'string',
          'enum': ['done', 'not_yet', 'dropped'],
        },
        'note': {'type': 'string'},
        'ask_again_at': {'type': 'string', 'description': 'YYYY-MM-DDTHH:MM'},
      },
      'required': ['id', 'status'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'propose_replan',
    'description':
        'Find new times for to-dos that slipped or are left over (task ids '
        'from get_pulse). Ascent picks the earliest free gaps, never on top '
        'of other plans, and shows a card with an Apply button. Nothing '
        'moves until they tap Apply; never say it was moved.',
    'input_schema': {
      'type': 'object',
      'properties': {
        'task_ids': {
          'type': 'array',
          'items': {'type': 'integer'},
          'minItems': 1,
          'maxItems': 20,
        },
      },
      'required': ['task_ids'],
      'additionalProperties': false,
    },
  },
];

/// One remembered fact.
class BuddyFact {
  const BuddyFact(this.id, this.text, this.at);
  final String id, text;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'at': at.toIso8601String(),
  };

  static BuddyFact fromJson(Map<String, dynamic> j) => BuddyFact(
    j['id'] as String,
    j['text'] as String,
    DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
  );
}

/// What the buddy remembers about the user: small, visible and editable.
class BuddyMemory {
  BuddyMemory(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'buddy_memory_v1';
  static const cap = 60;

  List<BuddyFact> get facts {
    final raw = _prefs.getString(_key);
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          BuddyFact.fromJson(Map<String, dynamic>.from(j as Map)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<BuddyFact> add(String text) async {
    final list = [...facts];
    final fact = BuddyFact(
      DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      text.trim(),
      DateTime.now(),
    );
    list.add(fact);
    while (list.length > cap) {
      list.removeAt(0);
    }
    await _save(list);
    return fact;
  }

  Future<bool> remove(String id) async {
    final list = [...facts];
    final before = list.length;
    list.removeWhere((f) => f.id == id);
    await _save(list);
    return list.length < before;
  }

  Future<void> _save(List<BuddyFact> list) =>
      _prefs.setString(_key, jsonEncode([for (final f in list) f.toJson()]));
}

final _ymd = DateFormat('yyyy-MM-dd');
final _hm = DateFormat('HH:mm');

DateTime? _date(Object? v) => v is String
    ? DateTime.tryParse(v.length >= 10 ? v.substring(0, 10) : v)
    : null;

/// Runs the read and memory tools against the phone's database.
/// propose_plan is handled by the screen (it shows a card).
class BuddyToolRunner {
  BuddyToolRunner(this.db, this.memory, {DateTime Function()? clock})
    : brain = BuddyBrain(db, clock: clock);
  final AppDatabase db;
  final BuddyMemory memory;
  final BuddyBrain brain;

  static DateTime? _at(Object? v) =>
      v is String ? DateTime.tryParse(v.trim().replaceFirst(' ', 'T')) : null;

  Future<String> run(String name, Map<String, dynamic> input) async {
    switch (name) {
      case 'get_day':
        final d = _date(input['date']);
        if (d == null) return _error('date must be YYYY-MM-DD');
        return jsonEncode(await _day(d));
      case 'list_things':
        final from = _date(input['from']), to = _date(input['to']);
        if (from == null || to == null) {
          return _error('from and to must be YYYY-MM-DD');
        }
        return jsonEncode(
          await _things(from, to, input['include_anytime'] == true),
        );
      case 'get_progress':
        final days = ((input['days'] as num?) ?? 7).toInt().clamp(1, 30);
        return jsonEncode(await _progress(days));
      case 'list_medicines':
        final meds = await (db.select(
          db.medicineTable,
        )..where((m) => m.isActive.equals(true))).get();
        return jsonEncode([
          for (final m in meds)
            {
              'name': m.name,
              'dose': m.dosage,
              'purpose': m.purpose,
              'times': m.scheduledTimes,
              'instructions': m.instructions,
              'stock': m.stockCount,
            },
        ]);
      case 'list_trips':
        final trips = await TravelService(db).trips();
        final booked = <String, List<BookingView>>{};
        for (final b in await BookingService(db).bookings()) {
          (booked[b.row.tripId] ??= []).add(b);
        }
        return jsonEncode([
          for (final t in trips)
            {
              'name': t.trip.name,
              'start': t.trip.startDay == null
                  ? null
                  : _ymd.format(t.trip.startDay!),
              'end': t.trip.endDay == null ? null : _ymd.format(t.trip.endDay!),
              'budget': t.trip.budget,
              'ended': t.trip.endedAt != null,
              'people': t.people.length,
              'places': [for (final v in t.visits) v.name],
              'spent': t.expenses.fold<double>(0, (a, e) => a + e.amount),
              if (booked[t.id] case final list?) ...{
                'bookings': [
                  for (final b in list)
                    {
                      'kind': b.kind.label,
                      'what': b.headline,
                      'start': b.row.startTimed
                          ? _stamp(b.row.startAt)
                          : _ymd.format(b.row.startAt),
                      if (b.row.endAt case final end?)
                        'end': b.row.endTimed ? _stamp(end) : _ymd.format(end),
                      'status': b.status.name,
                      'seats': ?b.seatLine,
                      'address': ?b.row.address,
                    },
                ],
                'still_to_book': [for (final g in tripGaps(list)) g.title],
              },
            },
        ]);
      case 'get_pulse':
        return jsonEncode(pulseJson(await brain.pulse()));
      case 'follow_up_later':
        final what = (input['what'] as String? ?? '').trim();
        final at = _at(input['ask_at']);
        if (what.isEmpty || at == null) {
          return _error('what and ask_at (YYYY-MM-DDTHH:MM) are needed');
        }
        final row = await brain.followUps.add(
          what.length > 200 ? what.substring(0, 200) : what,
          at,
          taskId: (input['task_id'] as num?)?.toInt(),
        );
        return jsonEncode({'saved': row.id, 'ask_at': _stamp(at)});
      case 'list_follow_ups':
        return jsonEncode([
          for (final f in await brain.followUps.open())
            {'id': f.id, 'what': f.what, 'ask_at': _stamp(f.dueAt)},
        ]);
      case 'answer_follow_up':
        final status = switch (input['status']) {
          'done' => FollowUpStatus.done,
          'not_yet' => FollowUpStatus.notYet,
          'dropped' => FollowUpStatus.dropped,
          _ => null,
        };
        if (status == null) {
          return _error('status must be done, not_yet or dropped');
        }
        final before = await brain.followUps.answer(
          input['id'] as String? ?? '',
          status,
          note: input['note'] as String?,
          askAgainAt: _at(input['ask_again_at']),
        );
        return jsonEncode({'updated': before != null});
      case 'remember':
        final fact = (input['fact'] as String? ?? '').trim();
        if (fact.isEmpty) return _error('fact is empty');
        final saved = await memory.add(
          fact.length > 300 ? fact.substring(0, 300) : fact,
        );
        return jsonEncode({'saved': saved.id});
      case 'forget':
        final ok = await memory.remove(input['id'] as String? ?? '');
        return jsonEncode({'removed': ok});
      default:
        return _error('Unknown tool $name');
    }
  }

  static String _error(String m) => jsonEncode({'error': m});
  static String _stamp(DateTime d) =>
      DateFormat("yyyy-MM-dd'T'HH:mm").format(d);

  /// The pulse in the shape the model reads.
  static Map<String, dynamic> pulseJson(BuddyPulse p) {
    Map<String, dynamic> task(PulseTask t) => {
      'id': t.id,
      'title': t.title,
      if (t.at != null) 'time': _hm.format(t.at!),
      if (t.minutes != null) 'minutes': t.minutes,
      if (t.daysLate > 0) 'days_late': t.daysLate,
    };
    final next = p.nextUp;
    return {
      'now': _stamp(p.now),
      'done_today': p.done,
      'left_today': p.open,
      'slipped': [for (final t in p.slipped) task(t)],
      'left_from_earlier_days': [for (final t in p.late.take(15)) task(t)],
      'next': next == null ? null : task(next),
      'doses_waiting': [
        for (final d in p.dosesWaiting)
          {'name': d.name, 'time': _hm.format(d.at)},
      ],
      'water_ml': p.waterMl,
      'water_goal_ml': p.waterGoal,
      'follow_ups_due': [
        for (final f in p.followUps)
          {'id': f.id, 'what': f.what, 'ask_at': _stamp(f.dueAt)},
      ],
    };
  }

  Future<Map<String, dynamic>> _day(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final tasks =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.plannedDate.isBiggerOrEqualValue(start) &
                  t.plannedDate.isSmallerThanValue(end),
            ))
            .get();
    final reminders =
        await (db.select(db.reminderTable)..where(
              (r) =>
                  r.scheduledAt.isBiggerOrEqualValue(start) &
                  r.scheduledAt.isSmallerThanValue(end),
            ))
            .get();
    final key = _ymd.format(start);
    final doses = await (db.select(
      db.medicineLogTable,
    )..where((m) => m.dateStr.equals(key))).get();
    final meds = {
      for (final m in await db.select(db.medicineTable).get()) m.id: m.name,
    };
    final water = await (db.select(
      db.waterLogTable,
    )..where((w) => w.date.equals(start))).get();
    final sessions = await TimeSessionDao(db).getSessionsBetween(start, end);
    final spent =
        await (db.select(db.financeTransactionTable)..where(
              (f) =>
                  f.type.equals('expense') &
                  f.date.isBiggerOrEqualValue(start) &
                  f.date.isSmallerThanValue(end),
            ))
            .get();
    final doseTasks = {for (final d in doses) ?d.linkedTaskId};
    return {
      'date': key,
      'weekday': DateFormat('EEEE').format(start),
      'things': [
        for (final t in tasks)
          if (!doseTasks.contains(t.id)) _thing(t),
      ],
      'reminders': [
        for (final r in reminders)
          {
            'title': r.title,
            'time': _hm.format(r.scheduledAt),
            'active': r.isActive,
          },
      ],
      'medicine_doses': [
        for (final d in doses)
          {
            'medicine': meds[d.medicineId] ?? 'Medicine',
            'slot': d.timeSlot,
            'taken': d.isTaken,
          },
      ],
      'water_ml': water.fold<int>(0, (a, w) => a + w.amountMl),
      'focus_minutes': _focus(sessions),
      'spent': spent.fold<double>(0, (a, f) => a + f.amount),
    };
  }

  Map<String, dynamic> _thing(Task t) {
    final at = t.plannedDate;
    final timed = at != null && (at.hour != 0 || at.minute != 0);
    return {
      'title': t.title,
      if (at != null) 'date': _ymd.format(at),
      if (timed) 'time': _hm.format(at),
      if ((t.estimatedMinutes ?? 0) > 0) 'minutes': t.estimatedMinutes,
      'done': t.actualCompletedDate != null,
      if (t.priority == 'high') 'starred': true,
      if (t.isDailyStanding) 'daily': true,
    };
  }

  int _focus(List<TimeSession> sessions) {
    var secs = 0;
    for (final s in sessions) {
      secs += TimeSessionDao.computeActiveDurationSeconds(
        s.startedAt,
        s.endedAt ?? (s.status == 'running' ? DateTime.now() : s.startedAt),
        s.pausedIntervals,
      );
    }
    return secs ~/ 60;
  }

  Future<Map<String, dynamic>> _things(
    DateTime from,
    DateTime to,
    bool anytime,
  ) async {
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day + 1);
    final tasks =
        await (db.select(db.taskTable)
              ..where(
                (t) =>
                    t.isArchived.equals(false) &
                    t.plannedDate.isBiggerOrEqualValue(start) &
                    t.plannedDate.isSmallerThanValue(end),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.plannedDate)])
              ..limit(150))
            .get();
    final loose = anytime
        ? await (db.select(db.taskTable)
                ..where(
                  (t) =>
                      t.isArchived.equals(false) &
                      t.plannedDate.isNull() &
                      t.actualCompletedDate.isNull(),
                )
                ..limit(60))
              .get()
        : const <Task>[];
    return {
      'things': [for (final t in tasks) _thing(t)],
      if (anytime) 'anytime': [for (final t in loose) t.title],
    };
  }

  Future<Map<String, dynamic>> _progress(int days) async {
    final today = DateTime.now();
    final out = <Map<String, dynamic>>[];
    for (var i = days - 1; i >= 0; i--) {
      final d = DateTime(today.year, today.month, today.day - i);
      final day = await _day(d);
      final things = (day['things'] as List).cast<Map<String, dynamic>>();
      out.add({
        'date': day['date'],
        'done': things.where((t) => t['done'] == true).length,
        'planned': things.length,
        'water_ml': day['water_ml'],
        'focus_minutes': day['focus_minutes'],
        'spent': day['spent'],
      });
    }
    final promises = await PromiseService(db).loadAll();
    return {
      'days': out,
      'promises': [
        for (final p in promises.where((p) => p.isActive))
          {'title': p.title, 'kind': p.kind.name, 'streak': p.progress.streak},
      ],
    };
  }
}
