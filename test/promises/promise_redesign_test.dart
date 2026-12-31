import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_meta.dart';
import 'package:ascent/core/promises/promise_parser.dart';
import 'package:ascent/core/promises/promise_providers.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/promises/promise_detail_screen.dart';
import 'package:ascent/features/promises/promise_point_screen.dart';
import 'package:ascent/features/promises/promises_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingNudger implements PromiseNudger {
  final scheduled = <({int id, String title, String body, DateTime at})>[];
  final cancelled = <int>[];

  @override
  Future<void> schedule(
    int id,
    String title,
    String body,
    DateTime at, {
    String? promiseId,
  }) async {
    scheduled.add((id: id, title: title, body: body, at: at));
  }

  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}

void main() {
  test('PromiseMeta hides locked title & shows codeWord everywhere safe', () {
    const withCode = PromiseMeta(codeWord: 'North Star', isLocked: true);
    expect(withCode.safeLabel('Quit late scrolling'), 'North Star');

    const lockedNoCode = PromiseMeta(isLocked: true);
    expect(lockedNoCode.safeLabel('Secret vow'), 'Private promise');

    const open = PromiseMeta(isLocked: false);
    expect(open.safeLabel('Read every night'), 'Read every night');

    final rt = PromiseMeta.fromJson(
      withCode.copyWith(
        mergedFrom: const ['A', 'B'],
        nightNotes: const {'2026-12-25': 'Felt calm today'},
        viewStyle: PromiseViewStyle.checklist,
        encouragementTone: PromiseEncouragementTone.steady,
      ).toJson(),
    );
    expect(rt.codeWord, 'North Star');
    expect(rt.isLocked, isTrue);
    expect(rt.mergedFrom, ['A', 'B']);
    expect(rt.nightNotes['2026-12-25'], 'Felt calm today');
    expect(rt.viewStyle, PromiseViewStyle.checklist);
    expect(rt.encouragementTone, PromiseEncouragementTone.steady);
  });

  test('parsePromiseDraft handles single vows, mixed bullets, no-heading lists & prose', () {
    // 1. Single vow
    final single = parsePromiseDraft('Read 20 pages before sleep');
    expect(single.heading, 'Read 20 pages before sleep');
    expect(single.points, isEmpty);
    expect(single.isCluster, isFalse);

    // 2. Inline split detection
    final inline = parsePromiseDraft('No scrolling; read 20 pages; sleep by 11');
    expect(inline.canSplitInline, isTrue);
    expect(
      splitInlinePromiseClauses('No scrolling; read 20 pages; sleep by 11'),
      ['No scrolling', 'read 20 pages', 'sleep by 11'],
    );

    // 3. Heading + mixed bullets/arrows/numbered/checkboxes + prose
    final mixed = parsePromiseDraft('''
Peaceful nights:
- No phone after 10:30
1. Read 20 pages
-> Dim the bedroom lights
[ ] Five slow breaths

I want to wake up calm and clear-headed instead of rushing into the day feeling drained.
''');
    expect(mixed.hasExplicitHeading, isTrue);
    expect(mixed.heading, 'Peaceful nights');
    expect(mixed.points, [
      'No phone after 10:30',
      'Read 20 pages',
      'Dim the bedroom lights',
      'Five slow breaths',
    ]);
    expect(mixed.proseNote, contains('wake up calm'));
    expect(mixed.isCluster, isTrue);

    // 4. Bullet-only list (no header line) + double-dash "-- testing"
    final dashDraft = parsePromiseDraft('-- testing');
    expect(dashDraft.heading, 'testing');
    final previewDash = parsePromisePreviewLines('-- testing\n☐ Read\n1. Walk');
    expect(previewDash.map((l) => l.kind).toList(), [
      PromiseLineKind.bullet,
      PromiseLineKind.checkbox,
      PromiseLineKind.numbered,
    ]);
    expect(previewDash.first.text, 'testing');

    final listOnly = parsePromiseDraft('''
• Morning walk
• Drink water first
• Stretch 5 minutes
''');
    expect(listOnly.hasExplicitHeading, isFalse);
    expect(listOnly.points, [
      'Morning walk',
      'Drink water first',
      'Stretch 5 minutes',
    ]);
    expect(listOnly.isCluster, isTrue);
  });

  test('reconcilePromisePoints preserves notes, logs & rules across edits', () {
    final original = PromisePoint(
      id: 'pt_keep',
      text: 'Read 20 pages',
      note: 'Fiction only so my mind relaxes',
      isCore: true,
      cadence: PromisePointCadence.weekdays,
      dayLogs: const {
        '2026-12-25': PromisePointLog(status: 'kept', note: 'Finished ch. 4'),
      },
    );
    final prevMeta = PromiseMeta(points: [original]);
    final editedDraft = parsePromiseDraft('''
Quiet nights
- Read 20 pages
- Lights out by 11
''');
    final nextMeta = buildMetaFromDraft(
      rawInput: 'Quiet nights\n- Read 20 pages\n- Lights out by 11',
      draft: editedDraft,
      previous: prevMeta,
    );
    expect(nextMeta.points.length, 2);
    expect(nextMeta.points.first.id, 'pt_keep');
    expect(nextMeta.points.first.note, 'Fiction only so my mind relaxes');
    expect(nextMeta.points.first.isCore, isTrue);
    expect(nextMeta.points.first.cadence, PromisePointCadence.weekdays);
    expect(nextMeta.points.first.dayLogs['2026-12-25']?.status, 'kept');
    expect(nextMeta.points.last.text, 'Lights out by 11');
  });

  test('PromisePoint isDueOn respects weekdays, paused/done & custom date bounds', () {
    const weekdayPt = PromisePoint(
      id: 'p1',
      text: 'Deep work hour',
      cadence: PromisePointCadence.weekdays,
      customStartDay: '2026-12-22',
      customEndDay: '2026-12-26',
    );
    // 2026-12-25 is a Friday
    expect(weekdayPt.isDueOn(DateTime(2026, 12, 25)), isTrue);
    // 2026-12-26 is a Saturday
    expect(weekdayPt.isDueOn(DateTime(2026, 12, 26)), isFalse);
    // Before custom start
    expect(weekdayPt.isDueOn(DateTime(2026, 12, 21)), isFalse);
    // Paused never due
    expect(
      weekdayPt
          .copyWith(state: PromisePointState.paused)
          .isDueOn(DateTime(2026, 12, 25)),
      isFalse,
    );
  });

  test('PromiseMetaStore enforces 6-hour cooldown on encouragement popup', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = PromiseMetaStore(prefs);
    final t0 = DateTime(2026, 12, 25, 10, 0);
    await store.markEncouragementShown(t0);
    expect(store.shouldShowEncouragement(t0.add(const Duration(hours: 2))), isFalse);
    expect(store.shouldShowEncouragement(t0.add(const Duration(hours: 5, minutes: 59))), isFalse);
  });

  test('mergePromises combines check-ins (kept wins) & soft-deletes old rows', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final nudger = _RecordingNudger();
    final now = DateTime(2026, 12, 25, 21, 0);
    final svc = PromiseService(db, clock: () => now, nudger: nudger);

    final p1 = await svc.create(
      title: 'Sleep early',
      startDay: DateTime(2026, 12, 20),
      lengthDays: 10,
    );
    final p2 = await svc.create(
      title: 'No phone after 10',
      startDay: DateTime(2026, 12, 22),
      lengthDays: 20,
    );

    await svc.checkIn(p1, 'missed', day: DateTime(2026, 12, 25));
    await svc.checkIn(p2, 'kept', day: DateTime(2026, 12, 25));
    await svc.checkIn(p1, 'kept', day: DateTime(2026, 12, 24));

    final mergedId = await svc.mergePromises(
      sourceIds: [p1, p2],
      title: 'Peaceful nights',
      startDay: DateTime(2026, 12, 20),
      lengthDays: 25,
    );

    final all = await svc.loadAll();
    expect(all.map((p) => p.id).toList(), [mergedId]);
    final merged = all.first;
    expect(merged.title, 'Peaceful nights');
    expect(merged.progress.today, 'kept');
    expect(merged.progress.kept, 2);
    expect(nudger.cancelled, contains(PromiseService.nudgeId(p1)));
    expect(nudger.cancelled, contains(PromiseService.nudgeId(p2)));
  });

  test('syncNudge uses safeTitleOf code word on notifications', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final nudger = _RecordingNudger();
    final now = DateTime(2026, 12, 25, 10, 0);
    final svc = PromiseService(
      db,
      clock: () => now,
      nudger: nudger,
      safeTitleOf: (_) => 'Anchor',
    );
    await svc.create(
      title: 'Very private personal promise',
      nudgeMinute: 21 * 60 + 30,
    );
    expect(nudger.scheduled, isNotEmpty);
    expect(nudger.scheduled.last.title, 'Anchor');
    expect(nudger.scheduled.last.title, isNot(contains('private')));
  });

  testWidgets('Empty state previews bullets, asks upfront details before sealing, and drills into a point', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final svc = PromiseService(
      db,
      clock: () => DateTime(2026, 12, 25, 20, 0),
      nudger: _RecordingNudger(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          promiseServiceProvider.overrideWithValue(svc),
        ],
        child: const MaterialApp(
          home: PromisesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // First-visit cascading quote + live formatting bar are visible
    expect(find.text('Some vows'), findsOneWidget);
    expect(find.text('are meant only for you.'), findsOneWidget);
    expect(find.text('• Bullet'), findsOneWidget);
    expect(find.text('☐ Check'), findsOneWidget);
    expect(find.byKey(const ValueKey('promise_empty_input')), findsOneWidget);

    // Write a multi-point promise right in the box and see LIVE preview
    await tester.enterText(
      find.byKey(const ValueKey('promise_empty_input')),
      'Evenings for me\n- No phone after 10\n- Read 20 pages\n- Five slow breaths',
    );
    await tester.pump();
    expect(find.text('PREVIEW'), findsOneWidget);
    expect(find.text('Read 20 pages'), findsOneWidget);

    // Tapping Continue opens upfront details BEFORE saving (zero silent defaults!)
    await tester.tap(find.byKey(const ValueKey('promise_empty_continue')));
    await tester.pumpAndSettle();
    final composerScroll = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Privacy & code word'),
      250,
      scrollable: composerScroll,
    );
    expect(find.text('Privacy & code word'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('How long'),
      250,
      scrollable: composerScroll,
    );
    expect(find.text('How long'), findsOneWidget);
    expect(find.text('21d'), findsOneWidget);
    expect((await svc.loadAll()), isEmpty);

    // Seal from composer screen after reviewing details
    await tester.tap(find.byKey(const ValueKey('promise_save_button')));
    await tester.pumpAndSettle();

    // Established card appears with heading + points + bottom draft bar
    expect(find.text('Evenings for me'), findsOneWidget);
    expect(find.text('Read 20 pages'), findsOneWidget);
    expect(find.byKey(const ValueKey('promise_bottom_input')), findsOneWidget);

    // Tap the established promise to open PromiseDetailScreen with upfront details card
    await tester.tap(find.text('Evenings for me'));
    await tester.pumpAndSettle();
    expect(find.byType(PromiseDetailScreen), findsOneWidget);
    expect(find.text('DETAILS & PRIVACY'), findsOneWidget);

    // Tap one point to open PromisePointScreen & write about it
    await tester.tap(find.text('Read 20 pages'));
    await tester.pumpAndSettle();
    expect(find.byType(PromisePointScreen), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('promise_point_note')),
      'Keep the book on my pillow so it is easier than scrolling.',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // Verify note persisted in SharedPreferences
    final all = await svc.loadAll();
    final savedMeta = PromiseMetaStore(prefs).read(all.first.id);
    final readPt = savedMeta.points.firstWhere((p) => p.text == 'Read 20 pages');
    expect(readPt.note, contains('book on my pillow'));

    // Flush Drift's 0ms stream close timer cleanly before test teardown.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
