import 'dart:convert';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_agent.dart';
import 'package:ascent/core/buddy/buddy_key.dart';
import 'package:ascent/core/buddy/buddy_tools.dart';
import 'package:ascent/core/buddy/claude_client.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/habit_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/buddy_screen.dart';
import 'package:ascent/shared/widgets/ascent_composer.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plays back scripted API responses and records what was sent.
class _FakeAi implements AiTransport {
  _FakeAi(this.replies);
  final List<Map<String, dynamic>> replies;
  final sent = <Map<String, dynamic>>[];
  Object? fail;

  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> body) async {
    sent.add(jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
    if (fail != null) throw fail!;
    return replies.removeAt(0);
  }
}

class _PlainBox implements SecretBox {
  @override
  Future<String> seal(String plain) async => 'sealed:$plain';
  @override
  Future<String> open(String sealed) async => sealed.substring(7);
}

Map<String, dynamic> _text(String t) => {
  'stop_reason': 'end_turn',
  'content': [
    {'type': 'text', 'text': t},
  ],
};

Map<String, dynamic> _tool(
  String id,
  String name,
  Map<String, dynamic> input,
) => {
  'stop_reason': 'tool_use',
  'content': [
    {'type': 'thinking', 'thinking': '', 'signature': 'sig'},
    {'type': 'tool_use', 'id': id, 'name': name, 'input': input},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late AppDatabase db;
  late SharedPreferences prefs;
  final today = DateTime.now();
  final d0 = DateTime(today.year, today.month, today.day);
  final ymd =
      '${d0.year}-${d0.month.toString().padLeft(2, '0')}-${d0.day.toString().padLeft(2, '0')}';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  test('tools read the day and keep memory', () async {
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Gym',
        plannedDate: Value(d0.add(const Duration(hours: 7))),
        estimatedMinutes: const Value(45),
      ),
    );
    await db
        .into(db.waterLogTable)
        .insert(WaterLogTableCompanion.insert(amountMl: 500, date: d0));
    final run = BuddyToolRunner(db, BuddyMemory(prefs));
    final day = jsonDecode(await run.run('get_day', {'date': ymd})) as Map;
    expect((day['things'] as List).single['title'], 'Gym');
    expect((day['things'] as List).single['time'], '07:00');
    expect((day['things'] as List).single['minutes'], 45);
    expect(day['water_ml'], 500);

    final saved =
        jsonDecode(await run.run('remember', {'fact': 'Works 10 to 7'})) as Map;
    expect(BuddyMemory(prefs).facts.single.text, 'Works 10 to 7');
    await run.run('forget', {'id': saved['saved']});
    expect(BuddyMemory(prefs).facts, isEmpty);
    expect(
      jsonDecode(await run.run('get_day', {'date': 'soon'})),
      containsPair('error', isA<String>()),
    );
  });

  test('a plan comes back as a card; Apply adds it, Undo removes it', () async {
    final ai = _FakeAi([
      _tool('t1', 'get_day', {'date': ymd}),
      _tool('t2', 'propose_plan', {
        'title': 'Your day',
        'items': [
          {
            'kind': 'todo',
            'title': 'Deep work',
            'date': ymd,
            'time': '10:00',
            'minutes': 90,
          },
          {'kind': 'todo', 'title': 'Call mom', 'date': ymd},
          {
            'kind': 'reminder',
            'title': 'Drink water',
            'date': ymd,
            'time': '15:00',
          },
        ],
      }),
      _text('Here is your day. Tap Apply when it looks right.'),
      _text('Got it.'),
    ]);
    final c = BuddyConversation(
      prefs: prefs,
      db: db,
      transport: ai,
      assistantName: 'Riya',
      userName: 'Arun',
    );
    await c.send('Plan my day');

    // Three calls: read, propose, answer. Tool results go back together and
    // the assistant turns are sent back exactly as received.
    expect(ai.sent.length, 3);
    final second = ai.sent[1]['messages'] as List;
    expect((second[1] as Map)['content'][0]['type'], 'thinking');
    expect((second[2] as Map)['content'][0]['type'], 'tool_result');
    final system = ai.sent.first['system'] as List;
    expect(system.first['cache_control'], {'type': 'ephemeral'});
    expect(system.last['text'], contains('Arun'));

    final plan = c.turns.firstWhere((t) => t.role == 'plan');
    expect((plan.plan!['items'] as List).length, 3);
    expect(c.turns.last.text, contains('Apply'));

    final n = await c.apply(plan.planId!, plan.plan!);
    expect(n, 3);
    expect(c.isApplied(plan.planId!), isTrue);
    final tasks = await db.select(db.taskTable).get();
    expect(tasks.map((t) => t.title), containsAll(['Deep work', 'Call mom']));
    final deep = tasks.firstWhere((t) => t.title == 'Deep work');
    expect(deep.plannedDate, d0.add(const Duration(hours: 10)));
    expect(deep.estimatedMinutes, 90);
    final reminders = await db.select(db.reminderTable).get();
    expect(reminders.single.scheduledAt, d0.add(const Duration(hours: 15)));
    // Applying twice adds nothing.
    expect(await c.apply(plan.planId!, plan.plan!), 0);
    // Next time, Buddy knows the lengths they kept.
    await c.send('Thanks');
    expect(
      (ai.sent.last['system'] as List).last['text'],
      contains('deep work 90 min'),
    );

    await c.undo(plan.planId!);
    expect(c.isApplied(plan.planId!), isFalse);

    // The conversation survives a restart.
    final again = BuddyConversation(
      prefs: prefs,
      db: db,
      transport: ai,
      assistantName: 'Riya',
      userName: 'Arun',
    );
    expect(again.turns.first.text, 'Plan my day');
  });

  test('a plan builds live: drafts, changes Buddy sees, routines', () async {
    final ai = _FakeAi([
      _tool('d1', 'propose_plan', {
        'title': 'Tonight',
        'ready': false,
        'items': [
          {
            'kind': 'todo',
            'title': 'Gym',
            'date': ymd,
            'time': '18:00',
            'minutes': 45,
          },
        ],
      }),
      _text('When do you want DSA?\n[[Before 9|After dinner]]'),
      _tool('d2', 'propose_plan', {
        'title': 'Tonight',
        'ready': true,
        'items': [
          {
            'kind': 'todo',
            'title': 'Gym',
            'date': ymd,
            'time': '18:00',
            'repeat': [1, 3, 5],
          },
          {
            'kind': 'todo',
            'title': 'DSA',
            'date': ymd,
            'time': '19:15',
            'minutes': 60,
          },
        ],
      }),
      _text('Ready to add.'),
    ]);
    final c = BuddyConversation(
      prefs: prefs,
      db: db,
      transport: ai,
      assistantName: 'Riya',
      userName: 'Arun',
    );
    await c.send('Plan my evening');
    final draft = c.turns.firstWhere((t) => t.role == 'plan');
    expect(draft.ready, isFalse);
    expect(c.turns.last.text, 'When do you want DSA?');
    expect(c.turns.last.replies, ['Before 9', 'After dinner']);
    // The model is told the draft is on screen, not added.
    final result = (ai.sent[1]['messages'] as List)[2]['content'][0];
    expect(result['content'], contains('draft'));

    // A change made on screen sticks and reaches Buddy next time.
    final items = [
      for (final i in draft.plan!['items'] as List)
        {...Map<String, dynamic>.from(i as Map), 'minutes': 60},
    ];
    await c.editPlan(draft.planId!, {...draft.plan!, 'items': items});
    expect(
      (c.turns.firstWhere((t) => t.role == 'plan').plan!['items'] as List)
          .single['minutes'],
      60,
    );
    await c.send('After dinner');
    expect(
      (ai.sent[2]['system'] as List).last['text'],
      contains('They changed your latest plan'),
    );

    // Adding the ready plan: the repeating item becomes a routine.
    final ready = c.turns.lastWhere((t) => t.role == 'plan');
    expect(ready.ready, isTrue);
    expect(await c.apply(ready.planId!, ready.plan!), 2);
    final tasks = await db.select(db.taskTable).get();
    expect(tasks.map((t) => t.title), contains('DSA'));
    final rule = await db.select(db.planDefinitionTable).getSingle();
    expect(rule.recurrenceRule, 'custom_days');
    await c.undo(ready.planId!);
    expect(await db.select(db.planCollectionTable).get(), isEmpty);
    expect(
      (await db.select(db.taskTable).get()).map((t) => t.title),
      isNot(contains('DSA')),
    );
  });

  group('screen', () {
    Future<_FakeAi> pump(
      WidgetTester tester, {
      bool withKey = true,
      List<LearnedPhrase> phrases = const [],
      List<Map<String, dynamic>>? replies,
    }) async {
      if (withKey)
        await prefs.setString(
          'buddy_key_sealed_v1',
          'sealed:sk-ant-test-0123456789012345678901',
        );
      final ai = _FakeAi(replies ?? [_text('You have a calm day, Arun.')]);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            learnedPhrasesProvider.overrideWithValue(phrases),
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            secretBoxProvider.overrideWithValue(_PlainBox()),
            aiTransportFactoryProvider.overrideWithValue((_) => ai),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: const BuddyScreen(),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      return ai;
    }

    testWidgets('without a key it plans on the phone; a key is optional', (
      tester,
    ) async {
      await pump(tester, withKey: false);
      expect(find.byKey(const ValueKey('buddy_phone_welcome')), findsOneWidget);
      expect(find.byKey(const ValueKey('buddy_how')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('buddy_connect_open')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('buddy_phone_welcome')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('buddy_connect_open')));
      await tester.pump();
      expect(find.byKey(const ValueKey('buddy_connect')), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('buddy_key_field')),
          matching: find.byType(EditableText),
        ),
        'not-a-key',
      );
      await tester.tap(find.byKey(const ValueKey('buddy_connect_save')));
      await tester.pump();
      expect(find.textContaining('starts with sk-ant-'), findsOneWidget);
      expect(prefs.getString('buddy_key_sealed_v1'), isNull);
    });

    testWidgets('a starter asks the buddy and shows the answer', (
      tester,
    ) async {
      final ai = await pump(tester);
      // The starter (the "Right now" card may offer the same words).
      expect(
        find.byKey(const ValueKey('buddy_start_Plan my day')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('buddy_start_Plan my day')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ai.sent.single['messages'][0]['content'], 'Plan my day');
      expect(find.text('You have a calm day, Arun.'), findsOneWidget);
    });

    testWidgets('the plan fills in as you chat, then you change and add it', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Map<String, dynamic> item(String title, String time, int minutes) => {
        'kind': 'todo',
        'title': title,
        'date': ymd,
        'time': time,
        'minutes': minutes,
      };
      await pump(
        tester,
        replies: [
          _tool('d1', 'propose_plan', {
            'title': 'Tonight',
            'ready': false,
            'items': [item('Gym', '18:00', 45)],
          }),
          _text('When do you want DSA?\n[[Before 9|After dinner]]'),
          _tool('d2', 'propose_plan', {
            'title': 'Tonight',
            'ready': true,
            'items': [item('Gym', '18:00', 45), item('DSA', '21:00', 60)],
          }),
          _text('Ready to add.'),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('buddy_start_Plan my day')));
      await settle();
      // A draft, pinned; the question with tap answers, marker hidden.
      expect(find.byKey(const ValueKey('buddy_draft')), findsOneWidget);
      expect(find.byKey(const ValueKey('buddy_plan')), findsNothing);
      expect(find.text('When do you want DSA?'), findsOneWidget);
      expect(find.textContaining('[['), findsNothing);

      final answer = find.byKey(const ValueKey('buddy_reply_After dinner'));
      await tester.ensureVisible(answer);
      await tester.tap(answer);
      await settle();
      expect(find.byKey(const ValueKey('buddy_draft')), findsNothing);
      expect(find.byKey(const ValueKey('buddy_replies')), findsNothing);
      expect(find.text('Plan ready'), findsOneWidget);

      // Change DSA to 30 minutes.
      final dsa = find.byKey(const ValueKey('buddy_plan_row_1'));
      await tester.ensureVisible(dsa);
      await tester.tap(dsa);
      await settle();
      await tester.tap(find.byKey(const ValueKey('buddy_edit_len_30')));
      await tester.tap(find.byKey(const ValueKey('buddy_edit_save')));
      await settle();
      expect(
        find.descendant(of: dsa, matching: find.textContaining('30 min')),
        findsOneWidget,
      );

      final add = find.byKey(const ValueKey('buddy_apply'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await settle();
      expect(find.text('Added to your day'), findsOneWidget);
      final dsaTask = (await tester.runAsync(
        () => db.select(db.taskTable).get(),
      ))!.firstWhere((t) => t.title == 'DSA');
      expect(dsaTask.estimatedMinutes, 30);
    });

    testWidgets('on the phone: tap answers build a plan you can add', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> tap(String key) async {
        await tester.ensureVisible(
          find.byKey(ValueKey(key), skipOffstage: false),
        );
        await tester.pump();
        await tester.tap(find.byKey(ValueKey(key)));
        await settle();
      }

      await pump(
        tester,
        withKey: false,
        phrases: const [LearnedPhrase('Gym', 4)],
      );
      await tap('buddy_start_Plan my evening');
      expect(find.text('Planning on your phone'), findsOneWidget);
      await tap('buddy_reply_Gym');
      // A plan right away; then a tweak makes version 2 and v1 a pill.
      expect(find.text('Plan ready'), findsOneWidget);
      await tap('buddy_reply_Lighter');
      expect(find.text('Plan · v2'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('buddy_plan_pill_1'), skipOffstage: false),
        findsOneWidget,
      );
      // Going back to v1 brings its 30 minutes back.
      await tap('buddy_plan_pill_1');
      await tap('buddy_plan_restore');
      expect(find.text('Back to v1'), findsOneWidget);
      expect(find.byKey(const ValueKey('buddy_steps')), findsOneWidget);
      await tap('buddy_apply');
      expect(find.text('Added to your day'), findsOneWidget);
      // Never a dead end: what's next once it's in your day.
      expect(
        find.byKey(const ValueKey('buddy_after_add'), skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('buddy_step_hint_2')), findsOneWidget);
      final gym = (await tester.runAsync(
        () => db.select(db.taskTable).get(),
      ))!.single;
      expect(gym.title, 'Gym');
      expect(gym.estimatedMinutes, 30);
      expect(gym.plannedDate?.hour, isNot(0));
    });

    testWidgets('offline AI offers to plan on the phone', (tester) async {
      final ai = await pump(tester);
      ai.fail = const BuddyOffline();
      await tester.tap(find.byKey(const ValueKey('buddy_start_Plan my day')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      final phone = find.byKey(const ValueKey('buddy_plan_on_phone'));
      await tester.ensureVisible(phone);
      await tester.tap(phone);
      await tester.pump();
      expect(find.text('Planning on your phone'), findsOneWidget);
      expect(find.textContaining('What has to happen'), findsOneWidget);
    });

    testWidgets('on the phone, a quick command is added at once, with Undo', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> say(String text) async {
        await tester.enterText(
          find.descendant(
            of: find.byType(AscentComposer),
            matching: find.byType(EditableText),
          ),
          text,
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('composer_send')));
        await settle();
      }

      await pump(tester, withKey: false);
      expect(find.byKey(const ValueKey('buddy_commands')), findsOneWidget);
      await say('todo: call the bank');
      expect(find.textContaining('Done.'), findsOneWidget);
      final tasks = (await tester.runAsync(
        () => db.select(db.taskTable).get(),
      ))!;
      expect(tasks.single.title.toLowerCase(), contains('call the bank'));
      await tester.tap(find.text('Undo'));
      await settle();
      expect(
        await tester.runAsync(() => db.select(db.taskTable).get()),
        isEmpty,
      );
      expect(find.text('Undone.'), findsOneWidget);

      // Asking for a plan starts planning instead.
      await say('plan my evening');
      expect(find.text('Planning on your phone'), findsOneWidget);
      expect(find.textContaining('What has to happen'), findsOneWidget);
    });

    testWidgets('offline shows a calm message, nothing is lost', (
      tester,
    ) async {
      final ai = await pump(tester);
      ai.fail = const BuddyOffline();
      await tester.tap(
        find.byKey(const ValueKey('buddy_start_How am I doing this week?')),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('Offline'), findsOneWidget);
      expect(find.text('How am I doing this week?'), findsWidgets);
    });
  });
}
