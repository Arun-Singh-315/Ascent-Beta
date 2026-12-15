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
  test('follow-ups ring when due, with Done / Not yet; past ones skip', () {
    final n = followUpNotices([
      row('a', now.subtract(const Duration(hours: 1))),
      row('b', DateTime(2026, 12, 9, 18)),
      row('c', now.add(const Duration(days: 9))),
    ], now);
    expect(n.single.at, DateTime(2026, 12, 9, 18));
    expect(n.single.copy.title, 'Call the bank');
    expect(n.single.copy.body, 'Did you get to it? · 6:00 pm');
    expect(n.single.payload, '/buddy?followUp=b');
    expect(n.single.followUpId, 'b');
    expect(
      followUpNotices(
        [row('b', DateTime(2026, 12, 9, 18))],
        now,
        redact: true,
      ).single.copy.title,
      isNot(contains('bank')),
    );
  });

  test('follow-ups due together ask once', () {
    final n = followUpNotices([
      row('b', DateTime(2026, 12, 9, 18)),
      row('c', DateTime(2026, 12, 9, 18, 5)),
    ], now).single;
    expect(n.copy.title, 'Did you get to these?');
    expect(n.followUpId, isNull);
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
