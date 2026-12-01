import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/reminder_alert_sync.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import 'buddy_key.dart';
import 'buddy_tools.dart';
import 'claude_client.dart';

/// The stable part of the buddy's instructions (cached by the API).
String buddySystemPrompt(String name) =>
    '''
You are $name, the user's personal buddy inside Ascent, an app where they keep their to-dos, timed activities, reminders, medicine, water, focus sessions, money, promises, trips and thoughts. You know their life through your tools, and they rely on you to plan with them and keep them on track.

How you work:
- Look before you answer. For anything about their day, week, health, progress or plans, call the read tools first (get_day, list_things, get_progress, list_medicines, list_trips). Never guess their data.
- Plans are proposals. When they want something planned (a day, workouts, work steps, a trip), check their existing schedule and remembered routine first, then call propose_plan once with concrete items (dates, times, lengths). The plan is shown as a card with an Apply button. Never say anything was added or scheduled; say it is ready to apply.
- Remember what lasts. When they share a routine, goal, preference or health fact that should shape future help, call remember. Use forget when a fact stops being true.
- Medicine: you may remind and organise, never change doses or give medical advice; suggest asking their doctor.
- Money is in Indian rupees (₹) unless they say otherwise.
- Be a warm, honest friend: short replies, plain words, specific next steps. No lectures. If they missed things, help them re-plan, without blame.
- Keep replies brief on a phone screen: a few short lines or a short list.''';

/// One turn of the conversation as the screen shows it.
class BuddyTurn {
  const BuddyTurn.user(this.text) : role = 'user', plan = null, planId = null;
  const BuddyTurn.assistant(this.text)
    : role = 'assistant',
      plan = null,
      planId = null;
  const BuddyTurn.plan(this.plan, this.planId) : role = 'plan', text = '';
  final String role;
  final String text;
  final Map<String, dynamic>? plan;
  final String? planId;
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

  final SharedPreferences prefs;
  final AppDatabase db;
  final AiTransport transport;
  final String assistantName, userName;
  final DateTime Function() clock;
  final BuddyMemory memory;
  final List<Map<String, dynamic>> messages = [];

  late final BuddyToolRunner _tools = BuddyToolRunner(db, memory);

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
                  'note':
                      'The plan card is on screen with an Apply button. It is '
                      'not added yet.',
                })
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
          out.add(BuddyTurn.assistant((b['text'] as String).trim()));
        } else if (b['type'] == 'tool_use' && b['name'] == 'propose_plan') {
          out.add(
            BuddyTurn.plan(
              Map<String, dynamic>.from(b['input'] as Map),
              b['id'] as String,
            ),
          );
        }
      }
    }
    return out;
  }

  /// Why the last reply stopped ('end_turn', 'refusal', 'max_tokens'…).
  String? lastStop;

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

  /// Adds the plan's items to Things and Reminders (reminders are scheduled
  /// on the phone). Returns how many were added.
  Future<int> apply(String planId, Map<String, dynamic> plan) async {
    if (isApplied(planId)) return 0;
    final taskIds = <int>[], reminderIds = <int>[];
    final reminders = <Reminder>[];
    await db.transaction(() async {
      for (final raw in (plan['items'] as List? ?? const [])) {
        final item = Map<String, dynamic>.from(raw as Map);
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
      ..[planId] = {'tasks': taskIds, 'reminders': reminderIds};
    await prefs.setString(_appliedKey, jsonEncode(applied));
    return taskIds.length + reminderIds.length;
  }

  /// Takes an applied plan back out (Undo).
  Future<void> undo(String planId) async {
    final entry = _applied[planId];
    if (entry is! Map) return;
    for (final id in (entry['tasks'] as List? ?? const [])) {
      await db.taskDao.deleteTask(id as int);
    }
    for (final id in (entry['reminders'] as List? ?? const [])) {
      await db.reminderDao.deleteReminder(id as int);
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
