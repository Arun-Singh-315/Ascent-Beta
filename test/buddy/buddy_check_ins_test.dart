import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_check_ins.dart';
import 'package:ascent/core/buddy/buddy_follow_ups.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/buddy/buddy_pulse_card.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 9, 7);
  BuddyFollowUpRow row(String id, DateTime due) => BuddyFollowUpRow(
    id: id,
    what: 'Call the bank',
    dueAt: due,
    status: 'open',
    createdAt: now,
    updatedAt: now,
  );
  Task task(String title, DateTime? at) => Task(
    id: title.hashCode,
    title: title,
    plannedDate: at,
    isArchived: false,
    isDailyStanding: false,
    priority: 'medium',
    revisitFlag: false,
    createdAt: now,
    updatedAt: now,
  );

  test('follow-ups ring when due, with Done / Not yet; past ones skip', () {
    final n = followUpNotices([
      row('a', now.subtract(const Duration(hours: 1))),
      row('b', DateTime(2026, 12, 9, 18)),
      row('c', now.add(const Duration(days: 9))),
    ], now);
    expect(n.single.at, DateTime(2026, 12, 9, 18));
    expect(n.single.body, 'You said you’d: Call the bank. How did it go?');
    expect(n.single.payload, '/buddy?followUp=b');
    expect(n.single.followUpId, 'b');
    expect(
      followUpNotices(
        [row('b', DateTime(2026, 12, 9, 18))],
        now,
        redact: true,
      ).single.body,
      isNot(contains('bank')),
    );
  });

  test('morning plan names the first timed thing; empty day invites', () {
    final day = DateTime(2026, 12, 9);
    final n = morningNotice(day, [
      task('Groceries', day),
      task('Gym', DateTime(2026, 12, 9, 18)),
      task('Study', DateTime(2026, 12, 9, 10)),
    ], now)!;
    expect(n.at, DateTime(2026, 12, 9, 8, 30));
    expect(n.body, '3 things today. First up: Study at 10:00 AM.');
    expect(
      morningNotice(day, const [], now)!.body,
      'Your day is open. Want to plan it together?',
    );
    expect(morningNotice(day, const [], DateTime(2026, 12, 9, 9)), isNull);
  });

  testWidgets('Right now card: Done on a follow-up, with Undo', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final f = BuddyFollowUps(db);
    late BuddyFollowUpRow r;
    await tester.runAsync(() async {
      r = await f.add(
        'Call the bank',
        DateTime.now().subtract(const Duration(minutes: 5)),
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: const Scaffold(body: BuddyPulseCard()),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Durations.short4));
    await tester.pump();
    expect(find.text('You said you’d: Call the bank'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('buddy_nudge_followUp')));
    await tester.runAsync(() => Future<void>.delayed(Durations.short4));
    await tester.pump();
    expect(find.text('Nice, that’s done'), findsOneWidget);
    await tester.runAsync(() async {
      final open = await f.open();
      expect(open.map((x) => x.id), isNot(contains(r.id)));
    });
    await tester.runAsync(() => Future<void>.delayed(Durations.short4));
    await tester.pump();
    expect(find.text('You said you’d: Call the bank'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
