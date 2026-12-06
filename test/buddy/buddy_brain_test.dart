import 'dart:convert';

import 'package:ascent/core/buddy/buddy_agent.dart';
import 'package:ascent/core/buddy/buddy_follow_ups.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/buddy/buddy_tools.dart';
import 'package:ascent/core/buddy/claude_client.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAi implements AiTransport {
  _FakeAi(this.replies);
  final List<Map<String, dynamic>> replies;
  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> body) async =>
      replies.removeAt(0);
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  // Wednesday 9 Dec 2026, 3 pm.
  final now = DateTime(2026, 12, 9, 15);
  DateTime at(int h, [int m = 0, int day = 9]) => DateTime(2026, 12, day, h, m);

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<int> todo(
    String title,
    DateTime? when, {
    int? minutes,
    bool done = false,
  }) => db.taskDao.insertTask(
    TaskTableCompanion.insert(
      title: title,
      plannedDate: Value(when),
      estimatedMinutes: Value(minutes),
      actualCompletedDate: Value(done ? when : null),
    ),
  );

  group('replanSlots', () {
    test('earliest free gaps, never on top of plans, overflow to tomorrow', () {
      final slots = replanSlots(
        const [
          PulseTask(id: 1, title: 'Study', minutes: 60),
          PulseTask(id: 2, title: 'Call', minutes: 30),
          PulseTask(id: 3, title: 'Read', minutes: 120),
        ],
        [(at(15, 30), at(17))], // already busy 3:30–5
        DateTime(2026, 12, 9, 15, 5),
        dayEnd: 20,
      );
      // 3:15 + 60 would hit 3:30 → after the busy block (+10 min gap).
      expect(slots[1], at(17, 10));
      // 3:15–3:45 overlaps the busy block too, so the call goes after Study.
      expect(slots[2], at(18, 20));
      // Two more hours don't fit before 8 pm: tomorrow morning.
      expect(slots[3], at(9, 0, 10));
    });
  });

  group('nudges', () {
    test('kind first: follow-up, slipped with a way back, then water', () {
      final p = BuddyPulse(
        now: now,
        tasks: [
          PulseTask(id: 1, title: 'Study DSA', at: at(11)),
          PulseTask(id: 2, title: 'Gym', at: at(18)),
        ],
        waterMl: 250,
        followUps: [
          BuddyFollowUpRow(
            id: 'f1',
            what: 'Call the bank',
            dueAt: at(14),
            status: 'open',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );
      final n = nudgesFor(p);
      expect(n.map((x) => x.kind), [
        NudgeKind.followUp,
        NudgeKind.slipped,
        NudgeKind.water,
      ]);
      expect(n[0].title, 'You said you’d: Call the bank');
      expect(n[1].title, '“Study DSA” slipped by');
      expect(n[1].taskIds, [1]);
    });

    test('an empty day invites a plan; a finished one says well done', () {
      expect(
        nudgesFor(BuddyPulse(now: now, waterMl: 1500)).single.kind,
        NudgeKind.empty,
      );
      final done = nudgesFor(
        BuddyPulse(
          now: at(9),
          tasks: [PulseTask(id: 1, title: 'A', at: at(8), done: true)],
        ),
      ).single;
      expect(done.kind, NudgeKind.allDone);
      expect(done.title, 'All 1 thing done today');
    });
  });

  test(
    'pulse reads the day; dose to-dos and anytime stay out of slipped',
    () async {
      final brain = BuddyBrain(db, clock: () => now);
      await todo('Study DSA', at(11), minutes: 60);
      await todo('Groceries', DateTime(2026, 12, 9)); // any time
      await todo('Old', DateTime(2026, 12, 6, 10));
      await todo('Done', at(9), done: true);
      final p = await brain.pulse();
      expect(p.slipped.map((t) => t.title), ['Study DSA']);
      expect(p.late.map((t) => t.title), ['Old']);
      expect((p.done, p.open), (1, 2));
    },
  );

  test(
    'moving slipped to-dos shifts their reminders, and Undo puts back',
    () async {
      final brain = BuddyBrain(db, clock: () => now);
      final id = await todo('Study DSA', at(11), minutes: 60);
      final rid = await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Study DSA',
          scheduledAt: at(10, 50),
          linkedTaskId: Value(id),
        ),
      );
      final times = await brain.proposeTimes([id]);
      expect(times[id], at(15, 15));
      final old = await brain.applyTimes(times);
      expect((await db.taskDao.getTaskById(id))!.plannedDate, at(15, 15));
      expect(
        (await db.reminderDao.getReminderById(rid))!.scheduledAt,
        at(15, 5),
      );
      await brain.undoTimes(old);
      expect((await db.taskDao.getTaskById(id))!.plannedDate, at(11));
      expect(
        (await db.reminderDao.getReminderById(rid))!.scheduledAt,
        at(10, 50),
      );
    },
  );

  test(
    'follow-ups: ask, not yet, done; deleting the to-do removes them',
    () async {
      final f = BuddyFollowUps(db, clock: () => now);
      final id = await todo('Call bank', at(12));
      final row = await f.add('Call the bank', at(14), taskId: id);
      expect(await f.open(dueBy: now), hasLength(1));
      await f.answer(row.id, FollowUpStatus.notYet, askAgainAt: at(19));
      expect(await f.open(dueBy: now), isEmpty, reason: 'asks again at 7');
      await f.answer(row.id, FollowUpStatus.done, note: 'Done, card blocked');
      expect(await f.open(), isEmpty);
      await f.add('Again', at(16), taskId: id);
      await db.taskDao.deleteTask(id);
      expect(await f.open(), isEmpty);
    },
  );

  test(
    'tools: pulse, follow-up and a re-plan card that applies with Undo',
    () async {
      final id = await todo('Study DSA', at(11), minutes: 60);
      final run = BuddyToolRunner(db, BuddyMemory(prefs), clock: () => now);
      final pulse = jsonDecode(await run.run('get_pulse', {})) as Map;
      expect((pulse['slipped'] as List).single['id'], id);
      final saved = jsonDecode(
        await run.run('follow_up_later', {
          'what': 'Study DSA',
          'ask_at': '2026-12-09T16:30',
          'task_id': id,
        }),
      );
      expect(saved['ask_at'], '2026-12-09T16:30');

      final c = BuddyConversation(
        prefs: prefs,
        db: db,
        transport: _FakeAi([
          {
            'stop_reason': 'tool_use',
            'content': [
              {
                'type': 'tool_use',
                'id': 'r1',
                'name': 'propose_replan',
                'input': {
                  'task_ids': [id],
                },
              },
            ],
          },
          {
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'text', 'text': 'Ready, tap Move them.'},
            ],
          },
        ]),
        assistantName: 'Buddy',
        userName: 'Sam',
        clock: () => now,
      );
      await c.send('missed my study, replan');
      final card = c.turns.firstWhere((t) => t.role == 'plan');
      expect(card.plan!['replan'], isTrue);
      expect((card.plan!['items'] as List).single['time'], '15:15');
      expect(await c.apply(card.planId!, card.plan!), 1);
      expect((await db.taskDao.getTaskById(id))!.plannedDate, at(15, 15));
      await c.undo(card.planId!);
      expect((await db.taskDao.getTaskById(id))!.plannedDate, at(11));
    },
  );
}
