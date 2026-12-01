import 'dart:convert';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_agent.dart';
import 'package:ascent/core/buddy/buddy_key.dart';
import 'package:ascent/core/buddy/buddy_tools.dart';
import 'package:ascent/core/buddy/claude_client.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/buddy_screen.dart';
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

  group('screen', () {
    Future<_FakeAi> pump(
      WidgetTester tester, {
      bool withKey = true,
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

    testWidgets('without a key it asks for one and checks it', (tester) async {
      await pump(tester, withKey: false);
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
      expect(find.text('Plan my day'), findsOneWidget);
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
