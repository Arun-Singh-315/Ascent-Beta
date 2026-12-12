import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_answer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/buddy/plan_record.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/buddy_pulse_card.dart';
import 'package:ascent/features/capture/capture_card.dart';
import 'package:ascent/features/home/v7/home_buddy_v7.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(
    () => drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true,
  );

  group('reading what was typed', () {
    test('a clear time with no day means today, or tomorrow once gone', () {
      final morning = DateTime(2026, 12, 10, 10);
      final night = DateTime(2026, 12, 10, 20);
      final d = cardDrafts('call mom at 6pm', morning).single;
      expect(d.title, 'Call mom');
      expect(d.at, DateTime(2026, 12, 10, 18));
      expect(d.validate(morning), isNull);
      expect(
        cardDrafts('call mom 6pm', night).single.at,
        DateTime(2026, 12, 11, 18),
      );
      expect(
        cardDrafts('meeting at 6:30 pm', morning).single.at,
        DateTime(2026, 12, 10, 18, 30),
      );
    });

    test('questions are told apart from things to add', () {
      expect(isBuddyQuestion('what should I do now?'), isTrue);
      expect(isBuddyQuestion('how much water today'), isTrue);
      expect(isBuddyQuestion('call mom at 6'), isFalse);
      expect(isBuddyQuestion('buy milk'), isFalse);
    });

    test('the preview says what sending will do', () {
      final now = DateTime(2026, 12, 10, 10);
      expect(
        draftPreview(cardDrafts('call mom at 6pm', now).single, now),
        'To-do · today 6:00 pm · Things',
      );
    });
  });

  group('answers about today', () {
    final now = DateTime(2026, 12, 10, 16);
    final pulse = BuddyPulse(
      now: now,
      tasks: [
        PulseTask(id: 1, title: 'Gym', at: DateTime(2026, 12, 10, 18)),
        PulseTask(id: 2, title: 'Read', done: true),
      ],
      doses: [PulseDose('Vitamin D', DateTime(2026, 12, 10, 20))],
      waterMl: 1200,
    );

    test('what is next, what is left, water and medicine', () {
      expect(
        buddyAnswer(pulse, 'what should I do now?')!.text,
        'Next: Gym at 6:00 pm',
      );
      expect(
        buddyAnswer(pulse, 'what is left today?')!.text,
        '1 left · 1 done',
      );
      final water = buddyAnswer(pulse, 'how much water?')!;
      expect(water.text, '1.2 L of 2 L so far');
      expect(water.detail, '800 ml to go');
      expect(
        buddyAnswer(pulse, 'any medicine?')!.text,
        'Next dose: Vitamin D at 8:00 pm',
      );
    });

    test('anything else goes to Buddy', () {
      expect(buddyAnswer(pulse, 'who won the match?'), isNull);
    });
  });

  group('Home field', () {
    late AppDatabase db;
    late List<String> opened;

    Future<void> pump(WidgetTester t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      opened = [];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: HomeBuddySection()),
            ),
          ),
          GoRoute(
            path: '/things',
            builder: (_, s) => Scaffold(body: Text('${s.uri}')),
          ),
          GoRoute(
            path: '/your-plans/new',
            builder: (_, s) {
              opened.add(s.uri.toString());
              return const Scaffold(body: Text('Plan pad'));
            },
          ),
          GoRoute(
            path: '/buddy',
            builder: (_, s) {
              opened.add(s.uri.toString());
              return const Scaffold(body: Text('Buddy'));
            },
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            databaseProvider.overrideWithValue(db),
            buddyPulseProvider.overrideWith(
              (ref) async => BuddyPulse(now: DateTime.now(), waterMl: 500),
            ),
            buddyNowPlanProvider.overrideWith((ref) => null),
            planRecordProvider.overrideWith((ref) async => const PlanRecord()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AscentTheme.light(),
          ),
        ),
      );
      await t.pump();
    }

    Finder field() => find.descendant(
      of: find.byKey(const ValueKey('home_buddy_field')),
      matching: find.byType(EditableText),
    );

    Future<void> send(WidgetTester t, String said) async {
      await t.enterText(field(), said);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('home_buddy_send')));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('adds "call mom at 6pm" with a time, then Undo takes it back', (
      t,
    ) async {
      await pump(t);
      await t.enterText(field(), 'call mom at 6pm');
      await t.pump();
      expect(find.byKey(const ValueKey('home_buddy_preview')), findsOneWidget);
      await send(t, 'call mom at 6pm');
      final tasks = await t.runAsync(() => db.select(db.taskTable).get());
      expect(tasks!.single.title, 'Call mom');
      expect(find.text('Added “Call mom”'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('home_buddy_reply_undo')));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
      final left = await t.runAsync(() => db.select(db.taskTable).get());
      expect(left, isEmpty);
      expect(find.text('Undone'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('Open goes to the new thing itself, in Things', (t) async {
      await pump(t);
      await send(t, 'call mom at 8');
      final task = (await t.runAsync(() => db.select(db.taskTable).get()))!;
      expect(task.single.title, 'Call mom');
      expect(task.single.plannedDate, isNotNull);
      await t.tap(find.byKey(const ValueKey('home_buddy_reply_open')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('/things?focus=${task.single.id}'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('a question about today is answered in the card', (t) async {
      await pump(t);
      await send(t, 'how much water today?');
      expect(find.text('500 ml of 2 L so far'), findsOneWidget);
      final thoughts = await t.runAsync(() => db.select(db.thoughtTable).get());
      expect(thoughts, isEmpty);
      expect(opened, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('"down with fever" makes today a rest day, with Undo', (
      t,
    ) async {
      await pump(t);
      await send(t, 'I’m down with fever');
      expect(find.text('Get well soon'), findsOneWidget);
      var rows = await t.runAsync(() => db.select(db.dayStateTable).get());
      expect(rows!.single.kind, 'fever');
      final thoughts = await t.runAsync(() => db.select(db.thoughtTable).get());
      expect(thoughts, isEmpty);
      await t.tap(find.byKey(const ValueKey('home_buddy_reply_undo')));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
      rows = await t.runAsync(() => db.select(db.dayStateTable).get());
      expect(rows!.single.deletedAt, isNotNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('asking for a plan opens the plan pad', (t) async {
      await pump(t);
      await send(t, 'plan my evening');
      expect(opened.single, '/your-plans/new');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('fits at 320 px with large text', (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(t);
      await send(t, 'call mom at 6pm');
      expect(find.byKey(const ValueKey('home_buddy_reply')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  });
}
