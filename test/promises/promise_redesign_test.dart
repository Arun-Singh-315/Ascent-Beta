import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_meta.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:drift/native.dart';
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
      ).toJson(),
    );
    expect(rt.codeWord, 'North Star');
    expect(rt.isLocked, isTrue);
    expect(rt.mergedFrom, ['A', 'B']);
    expect(rt.nightNotes['2026-12-25'], 'Felt calm today');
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

    // Day 25: p1 missed, p2 kept -> merged MUST be kept!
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
}
