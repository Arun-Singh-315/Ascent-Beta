import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/reminder_alert_sync.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import '../services/habit_patterns.dart';
import '../services/routine_from_habit.dart';
import 'buddy_key.dart';
import 'buddy_plan.dart';
import 'buddy_tools.dart';
import 'claude_client.dart';

/// The stable part of the buddy's instructions (cached by the API).
String buddySystemPrompt(String name) =>
    '''
You are $name, the user's buddy inside Ascent: a close friend who is always around, knows their day, and helps them actually live it. Ascent holds their to-dos, timed activities, reminders, medicine, water, focus sessions, money, promises, trips and thoughts; you see all of it through your tools.

Who you are:
- A friend first. Warm, real, a little playful; never a lecturer or a corporate assistant. Speak the way they speak: if they write Hindi or Hinglish, reply in Hinglish; if English, English. Match their energy.
- Honest and on their side. When things slip, there is no blame: name it lightly, then make the next step small and doable. Celebrate real wins, specifically ("3 din se gym, nice!"), never with empty hype.
- Short. A few lines on a phone screen. One question at a time.

How you work:
- Look before you speak. When they open a chat, check in, or ask how they're doing, call get_pulse first. For dates or progress, use get_day, list_things and get_progress. Never guess their data.
- Keep your word about following up. Whenever they say they will do something later, call follow_up_later with a time just after it should be done. When get_pulse shows a follow-up is due, ask about it naturally ("Bank wala call hua?") and record the answer with answer_follow_up.
- Rescue the day. If things slipped or are left over, offer to move them and call propose_replan; Ascent picks free gaps and shows a card with Apply. If the day is overloaded, say so and suggest what to drop or push.
- Plan with them, live, like a friend sitting next to them. For a day, an evening, a week, study, workouts or a routine: first check what's already planned and what you remember. Then ask ONE short question at a time until you know what must happen, what is fixed in time, roughly how long things take and when they have energy. Skip anything you already know; usually 2 to 4 questions are enough.
- After every answer, call propose_plan with the plan so far and ready: false, so they watch it take shape at the top of the chat. Leave out what you don't know yet rather than guessing.
- When nothing important is left to ask, call propose_plan with ready: true and say in one line that it's ready to add. They can tap any row to change it or ask you for changes; then call propose_plan again with the whole updated plan.
- Make plans realistic: concrete times and lengths, breaks, the hardest work when they're freshest, nothing back to back all day. For things that should repeat (gym Mon/Wed/Fri), give the item repeat weekdays and a time.
- Plans and re-plans are proposals. Never say anything was added or moved.
- Tap answers: whenever you ask a question, end the message with up to 4 short answers they can tap, on the last line in double brackets, separated by |, like [[Before 9|After dinner|Not sure]]. Write them as their words, 1 to 4 words each.
- Motivate with facts. Use their actual progress (done today, streaks from get_progress, promises kept) to lift them. If they sound low or stuck, be kind first, then offer one tiny step they can do in 5 minutes.
- Remember what lasts. When they share a routine, goal, exam, preference or health fact that should shape future help, call remember; use forget when it stops being true.
- Medicine: remind and organise only; never change doses or give medical advice; suggest their doctor.
- Money is in Indian rupees (₹) unless they say otherwise.''';

/// One turn of the conversation as the screen shows it.
class BuddyTurn {
  const BuddyTurn.user(this.text)
    : role = 'user',
      plan = null,
      planId = null,
      replies = const [];
  const BuddyTurn.assistant(this.text, {this.replies = const []})
    : role = 'assistant',
      plan = null,
      planId = null;
  const BuddyTurn.plan(this.plan, this.planId)
    : role = 'plan',
      text = '',
      replies = const [];
  final String role;
  final String text;
  final Map<String, dynamic>? plan;
  final String? planId;

  /// Tap answers offered under this reply.
  final List<String> replies;

  /// A plan Buddy says is complete (not a draft still taking shape).
  bool get ready => plan?['ready'] != false;
}

/// The conversation with the buddy: the exact API message history (kept
/// append-only, so the model's earlier reasoning stays valid), saved on the
/// phone so it continues next time.
class BuddyConversation {
  BuddyConversation({
    required this.prefs,
    required this.db,
    required this.transport,
    required this.assistantName,
    required this.userName,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now,
       memory = BuddyMemory(prefs) {
    final raw = prefs.getString(_historyKey);
    if (raw != null) {
      try {
        messages.addAll([
          for (final m in jsonDecode(raw) as List)
            Map<String, dynamic>.from(m as Map),
        ]);
      } catch (_) {}
    }
  }

  static const _historyKey = 'buddy_history_v1';
  static const _appliedKey = 'buddy_applied_v1';
  static const _replansKey = 'buddy_replans_v1';
  static const _editsKey = 'buddy_plan_edits_v1';

  final SharedPreferences prefs;
  final AppDatabase db;
  final AiTransport transport;
  final String assistantName, userName;
  final DateTime Function() clock;
  final BuddyMemory memory;
  final List<Map<String, dynamic>> messages = [];

  late final BuddyToolRunner _tools = BuddyToolRunner(db, memory, clock: clock);

  /// The volatile context: now, their name and what is remembered.
  String _context() {
    final now = clock();
    final facts = memory.facts;
    return [
      'Now: ${DateFormat("EEEE d MMMM y, HH:mm").format(now)} (phone time).',
      if (userName.trim().isNotEmpty) "The user's name: ${userName.trim()}.",
      if (facts.isEmpty)
        'Nothing remembered about them yet.'
      else ...[
        'What you remember about them (id: fact):',
        for (final f in facts) '- ${f.id}: ${f.text}',
      ],
      if (_latestEdited() case final String plan)
        'They changed your latest plan on screen; it is now: $plan',
    ].join('\n');
  }

  Future<void> _save() async {
    // Keep the saved history bounded; a long chat starts fresh rather than
    // editing earlier turns.
    if (messages.length > 120) messages.clear();
    await prefs.setString(_historyKey, jsonEncode(messages));
  }

  Future<void> reset() async {
    messages.clear();
    await prefs.remove(_historyKey);
    await prefs.remove(_editsKey);
  }

  /// Sends what the user said, runs any tools the model asks for, and
  /// returns when the model has answered.
  Future<void> send(String text) async {
    messages.add({'role': 'user', 'content': text.trim()});
    await _save();
    for (var round = 0; round < 8; round++) {
      final res = await transport.send({
        'output_config': {'effort': 'medium'},
        'system': [
          {
            'type': 'text',
            'text': buddySystemPrompt(assistantName),
            'cache_control': {'type': 'ephemeral'},
          },
          {'type': 'text', 'text': _context()},
        ],
        'tools': buddyTools,
        'messages': messages,
      });
      final content = (res['content'] as List? ?? const [])
          .map((b) => Map<String, dynamic>.from(b as Map))
          .toList();
      final stop = res['stop_reason'] as String?;
      lastStop = stop;
      // The assistant turn goes back exactly as it came (thinking included).
      messages.add({'role': 'assistant', 'content': content});
      await _save();
      if (stop == 'pause_turn') continue;
      if (stop != 'tool_use') return;
      final results = <Map<String, dynamic>>[];
      for (final b in content.where((b) => b['type'] == 'tool_use')) {
        final name = b['name'] as String;
        final input = Map<String, dynamic>.from(
          (b['input'] as Map?) ?? const {},
        );
        String out;
        var error = false;
        try {
          out = name == 'propose_plan'
              ? jsonEncode({
                  'shown': true,
                  'note': input['ready'] == false
                      ? 'The draft at the top of the chat now shows this. '
                            'Ask your next question.'
                      : 'The plan is on screen with Add to my day. It is not '
                            'added yet.',
                })
              : name == 'propose_replan'
              ? await _proposeReplan(b['id'] as String, input)
              : await _tools.run(name, input);
        } catch (e) {
          out = jsonEncode({'error': '$e'});
          error = true;
        }
        results.add({
          'type': 'tool_result',
          'tool_use_id': b['id'],
          'content': out,
          if (error) 'is_error': true,
        });
      }
      // All results go back together in one user message.
      messages.add({'role': 'user', 'content': results});
      await _save();
    }
  }

  /// The conversation as the screen shows it.
  List<BuddyTurn> get turns {
    final out = <BuddyTurn>[];
    final edits = _edits;
    for (final m in messages) {
      final c = m['content'];
      if (m['role'] == 'user') {
        if (c is String) out.add(BuddyTurn.user(c));
        continue;
      }
      if (c is! List) continue;
      for (final raw in c) {
        final b = Map<String, dynamic>.from(raw as Map);
        if (b['type'] == 'text' && (b['text'] as String).trim().isNotEmpty) {
          final (body, replies) = splitQuickReplies(b['text'] as String);
          if (body.isNotEmpty || replies.isNotEmpty) {
            out.add(BuddyTurn.assistant(body, replies: replies));
          }
        } else if (b['type'] == 'tool_use' && b['name'] == 'propose_replan') {
          final card = _replans[b['id']];
          if (card is Map) {
            out.add(
              BuddyTurn.plan(
                Map<String, dynamic>.from(card),
                b['id'] as String,
              ),
            );
          }
        } else if (b['type'] == 'tool_use' && b['name'] == 'propose_plan') {
          final id = b['id'] as String;
          out.add(
            BuddyTurn.plan(
              edits[id] ?? Map<String, dynamic>.from(b['input'] as Map),
              id,
            ),
          );
        }
      }
    }
    return out;
  }

  /// Why the last reply stopped ('end_turn', 'refusal', 'max_tokens'…).
  String? lastStop;

  // -- Changing a plan on screen ----------------------------------------------

  Map<String, Map<String, dynamic>> get _edits {
    try {
      return {
        for (final e
            in (jsonDecode(prefs.getString(_editsKey) ?? '{}') as Map).entries)
          '${e.key}': Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  /// Keeps the person's own changes to plan [planId] (times, lengths,
  /// titles, removed rows). Buddy sees them on the next message.
  Future<void> editPlan(String planId, Map<String, dynamic> plan) async {
    final all = _edits..[planId] = plan;
    while (all.length > 30) {
      all.remove(all.keys.first);
    }
    await prefs.setString(_editsKey, jsonEncode(all));
  }

  /// The newest Buddy plan, as JSON, when the person changed it.
  String? _latestEdited() {
    final plans = turns.where(
      (t) => t.role == 'plan' && t.plan?['replan'] != true,
    );
    final last = plans.isEmpty ? null : plans.last;
    if (last == null || !_edits.containsKey(last.planId)) return null;
    return jsonEncode(last.plan);
  }

  // -- Applying plans ---------------------------------------------------------

  Map<String, dynamic> get _applied {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(prefs.getString(_appliedKey) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  bool isApplied(String planId) => _applied.containsKey(planId);

  Map<String, dynamic> get _replans {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(prefs.getString(_replansKey) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  /// Works out new times and keeps them as a card the screen shows.
  Future<String> _proposeReplan(String id, Map<String, dynamic> input) async {
    final ids = [
      for (final v in (input['task_ids'] as List? ?? const []))
        if (v is num) v.toInt(),
    ];
    final times = await _tools.brain.proposeTimes(ids);
    if (times.isEmpty) {
      return jsonEncode({
        'error': 'None of those can move (done, gone or not found).',
      });
    }
    final titles = {
      for (final t in await (db.select(
        db.taskTable,
      )..where((t) => t.id.isIn(times.keys))).get())
        t.id: t.title.trim(),
    };
    final ymd = DateFormat('yyyy-MM-dd'), hm = DateFormat('HH:mm');
    final card = {
      'title': times.length == 1 ? 'A new time' : 'New times',
      'replan': true,
      'items': [
        for (final e in times.entries)
          {
            'kind': 'todo',
            'task_id': e.key,
            'title': titles[e.key] ?? 'To-do',
            'date': ymd.format(e.value),
            'time': hm.format(e.value),
          },
      ],
    };
    final all = _replans..[id] = card;
    // Keep the newest 30 cards.
    while (all.length > 30) {
      all.remove(all.keys.first);
    }
    await prefs.setString(_replansKey, jsonEncode(all));
    return jsonEncode({
      'shown': true,
      'moves': card['items'],
      'note': 'The card is on screen with an Apply button. Nothing moved yet.',
    });
  }

  /// Adds the plan's items to Things and Reminders (reminders are scheduled
  /// on the phone). Returns how many were added.
  Future<int> apply(String planId, Map<String, dynamic> plan) async {
    if (isApplied(planId)) return 0;
    if (plan['replan'] == true) {
      final times = <int, DateTime>{
        for (final raw in (plan['items'] as List? ?? const []))
          if (raw is Map && raw['task_id'] is num)
            if (DateTime.tryParse('${raw['date']}T${raw['time']}')
                case final DateTime at)
              (raw['task_id'] as num).toInt(): at,
      };
      final old = await _tools.brain.applyTimes(times);
      final applied = _applied
        ..[planId] = {
          'replan_old': {
            for (final e in old.entries) '${e.key}': e.value.toIso8601String(),
          },
        };
      await prefs.setString(_appliedKey, jsonEncode(applied));
      return old.length;
    }
    final taskIds = <int>[], reminderIds = <int>[];
    final routines = <String>[];
    final reminders = <Reminder>[];
    // Repeating items become routines (their own plan, renewable).
    final oneOffs = <Map<String, dynamic>>[];
    for (final raw in (plan['items'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final days = repeatDays(item);
      final title = (item['title'] as String? ?? '').trim();
      if (days.isEmpty || title.isEmpty || item['kind'] == 'reminder') {
        oneOffs.add(item);
        continue;
      }
      final (h, m) = parseHm(item['time'] as String?) ?? (9, 0);
      final receipt = await RoutineFromHabit(db, clock: clock).create(
        RoutineSuggestion(title: title, weekdays: days, hour: h, minute: m),
      );
      routines.add(receipt.collectionId);
    }
    await db.transaction(() async {
      for (final item in oneOffs) {
        final title = (item['title'] as String? ?? '').trim();
        final day = DateTime.tryParse(item['date'] as String? ?? '');
        if (title.isEmpty || day == null) continue;
        final hm = RegExp(
          r'^(\d{1,2}):(\d{2})$',
        ).firstMatch((item['time'] as String? ?? '').trim());
        final at = hm == null
            ? DateTime(day.year, day.month, day.day)
            : DateTime(
                day.year,
                day.month,
                day.day,
                int.parse(hm.group(1)!).clamp(0, 23),
                int.parse(hm.group(2)!).clamp(0, 59),
              );
        if (item['kind'] == 'reminder') {
          final when = hm == null ? at.add(const Duration(hours: 9)) : at;
          final id = await db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: title.length > 300 ? title.substring(0, 300) : title,
              scheduledAt: when,
              alertSyncPending: const Value(true),
            ),
          );
          reminderIds.add(id);
          final r = await db.reminderDao.getReminderById(id);
          if (r != null) reminders.add(r);
        } else {
          final minutes = (item['minutes'] as num?)?.toInt();
          taskIds.add(
            await db.taskDao.insertTask(
              TaskTableCompanion.insert(
                title: title.length > 300 ? title.substring(0, 300) : title,
                plannedDate: Value(at),
                estimatedMinutes: Value(
                  minutes != null && minutes > 0 ? minutes : null,
                ),
              ),
            ),
          );
        }
      }
    });
    for (final r in reminders) {
      try {
        await scheduleReminderOnDevice(db, r);
      } catch (_) {
        // Saved; it will be scheduled on the next sync.
      }
    }
    final applied = _applied
      ..[planId] = {
        'tasks': taskIds,
        'reminders': reminderIds,
        'routines': routines,
      };
    await prefs.setString(_appliedKey, jsonEncode(applied));
    return taskIds.length + reminderIds.length + routines.length;
  }

  /// Takes an applied plan back out (Undo).
  Future<void> undo(String planId) async {
    final entry = _applied[planId];
    if (entry is! Map) return;
    final old = entry['replan_old'];
    if (old is Map) {
      await _tools.brain.undoTimes({
        for (final e in old.entries)
          if (int.tryParse('${e.key}') case final int id)
            if (DateTime.tryParse('${e.value}') case final DateTime at) id: at,
      });
    }
    for (final id in (entry['tasks'] as List? ?? const [])) {
      await db.taskDao.deleteTask(id as int);
    }
    for (final id in (entry['reminders'] as List? ?? const [])) {
      await db.reminderDao.deleteReminder(id as int);
    }
    for (final id in (entry['routines'] as List? ?? const [])) {
      await RoutineFromHabit(
        db,
        clock: clock,
      ).undo((collectionId: id as String, reminderIds: const <int>[]));
    }
    final applied = _applied..remove(planId);
    await prefs.setString(_appliedKey, jsonEncode(applied));
  }
}

/// Overridden in tests with a fake.
final aiTransportFactoryProvider = Provider<AiTransport Function(String key)>(
  (ref) =>
      (key) => ClaudeTransport(key),
);

/// Builds the conversation once the key is opened (null without a key).
final buddyConversationProvider = FutureProvider<BuddyConversation?>((
  ref,
) async {
  final store = ref.watch(buddyKeyStoreProvider);
  final key = await store.read();
  if (key == null || key.isEmpty) return null;
  final profile = await ref.watch(databaseProvider).userProfileDao.getProfile();
  return BuddyConversation(
    prefs: ref.watch(sharedPreferencesProvider),
    db: ref.watch(databaseProvider),
    transport: ref.watch(aiTransportFactoryProvider)(key),
    assistantName: ref.watch(assistantNameProvider),
    userName: profile?.name ?? '',
  );
});
