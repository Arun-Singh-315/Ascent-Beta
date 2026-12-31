import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/home/v7/home_header_feed.dart';
import 'package:ascent/features/money/money_leaving.dart';
import 'package:flutter_test/flutter_test.dart';

FinanceTransaction _tx({
  required int id,
  required String title,
  required double amount,
  required DateTime date,
  String category = 'Food',
  String type = 'expense',
  String origin = 'manual',
  bool userEdited = true,
  String? notes,
}) => FinanceTransaction(
  id: id,
  uuid: 'tx-$id',
  title: title,
  amount: amount,
  amountMinor: (amount * 100).round(),
  currency: 'INR',
  type: type,
  category: category,
  account: 'Primary',
  date: date,
  origin: origin,
  userEdited: userEdited,
  notes: notes,
  isRecurring: false,
  createdAt: date,
  updatedAt: date,
);

Medicine _med(int id, String name, String slot, DateTime now) => Medicine(
  id: id,
  name: name,
  purpose: 'Health',
  dosage: '1 tab',
  scheduledTimes: '["$slot"]',
  durationDays: 30,
  startDate: now,
  instructions: '',
  type: 'tablet',
  isActive: true,
  unitsPerDose: 1,
  system: 'modern',
  everyDays: 1,
  createdAt: now,
);

void main() {
  final now = DateTime(2026, 12, 27, 15, 0);

  test('money section surfaces recent txns + action needed without duplicates', () {
    final failed = Leaving(
      key: 'netflix',
      name: 'Netflix',
      on: now,
      kind: LeaveKind.failed,
      amountMinor: 64900,
    );
    final upcoming = Leaving(
      key: 'wifi',
      name: 'ACT Fibernet',
      on: DateTime(2026, 12, 28),
      kind: LeaveKind.bill,
      amountMinor: 99900,
      wasMinor: 89900,
    );
    final review = (
      review: FinReview(
        id: 1,
        uuid: 'rev-1',
        extractionId: 10,
        reason: 'low_confidence',
        note: '',
        state: 'open',
        createdAt: now.subtract(const Duration(minutes: 10)),
        updatedAt: now.subtract(const Duration(minutes: 10)),
      ),
      found: FinExtraction(
        id: 10,
        uuid: 'ext-10',
        rawEventId: 10,
        source: 'sms',
        amountMinor: 45000,
        currency: 'INR',
        direction: 'debit',
        kind: 'purchase',
        merchantRaw: 'Zomato',
        occurredAt: now.subtract(const Duration(minutes: 12)),
        confidence: 0.6,
        createdAt: now.subtract(const Duration(minutes: 12)),
        updatedAt: now.subtract(const Duration(minutes: 12)),
      ),
      candidate: null,
    );

    final feed = buildHomeHeaderFeed(
      now: now,
      hasThings: false,
      hasCare: false,
      hasMoney: true,
      hasMind: false,
      hasFocus: false,
      dismissedIds: const {},
      recentTransactions: [
        _tx(
          id: 1,
          title: 'Swiggy',
          amount: 320,
          date: now.subtract(const Duration(minutes: 18)),
          category: 'Food',
          origin: 'auto',
        ),
        _tx(
          id: 2,
          title: 'Client Refund',
          amount: 5000,
          date: now.subtract(const Duration(hours: 2)),
          category: 'Income',
          type: 'income',
        ),
        _tx(
          id: 3,
          title: 'UPI Unknown',
          amount: 180,
          date: now.subtract(const Duration(days: 1)),
          category: 'Other',
          userEdited: false,
        ),
      ],
      moneyReviews: [review],
      moneyLeaving: [failed, upcoming],
    );

    expect(feed.moneyHasAction, isTrue);
    // Failed bill & pending review go straight to Urgent (never duplicated in Money).
    expect(feed.urgent.any((i) => i.title.contains('Netflix')), isTrue);
    expect(feed.urgent.any((i) => i.title.contains('Zomato')), isTrue);
    // Money card holds upcoming bill (with Price up), sort prompt, and recent txns.
    expect(
      feed.moneyAll.any(
        (i) => i.title == 'ACT Fibernet' && i.subtitle.contains('Price up'),
      ),
      isTrue,
    );
    expect(
      feed.moneyAll.any((i) => i.actionKind == HeaderActionKind.openMoneySort),
      isTrue,
    );
    expect(
      feed.moneyAll.any((i) => i.title == 'Swiggy' && i.trailingText == '₹320'),
      isTrue,
    );
    expect(
      feed.moneyAll.any(
        (i) => i.title == 'Client Refund' && i.trailingText == '+₹5,000',
      ),
      isTrue,
    );
    // Focused Money tab combines urgent Money items + full Money list.
    final focused = feed.expandedFor(HeaderFeedCategory.money);
    expect(focused.first.title, contains('Netflix'));
    expect(focused.any((i) => i.title == 'Swiggy'), isTrue);
  });

  test('water nudge only appears when meaningfully behind pace', () {
    expect(
      isWaterBehindPace(waterMl: 1200, waterGoal: 2000, now: now),
      isFalse,
    );
    expect(isWaterBehindPace(waterMl: 200, waterGoal: 2000, now: now), isTrue);
    expect(
      isWaterBehindPace(
        waterMl: 0,
        waterGoal: 2000,
        now: DateTime(2026, 12, 27, 7, 0),
      ),
      isFalse,
    );
  });

  test('tasks, live session, care & promises stay categorized without dupes', () {
    final activeSession = TimeSession(
      id: 9,
      label: 'Deep work',
      activityType: 'study',
      categoryId: 1,
      linkedTaskId: 42,
      startedAt: now.subtract(const Duration(minutes: 25)),
      pausedIntervals: '[]',
      durationSeconds: 0,
      activityRefType: 'task',
      status: 'running',
      createdAt: now.subtract(const Duration(minutes: 25)),
    );
    final overdueReminder = Reminder(
      id: 3,
      title: 'Pay electricity',
      scheduledAt: now.subtract(const Duration(hours: 1)),
      alarmEnabled: false,
      alertSyncPending: false,
      isActive: true,
      createdAt: now.subtract(const Duration(days: 1)),
    );
    final linkedTask = TodayActivityItem(
      id: 'task_42',
      title: 'Deep work task',
      sourceType: 'task',
      status: TodayActivityStatus.inProgress,
      elapsedSecondsToday: 1500,
      linkedTaskId: 42,
      categoryTag: 'Work',
    );
    final doneTask = TodayActivityItem(
      id: 'task_7',
      title: 'Send invoice',
      sourceType: 'task',
      status: TodayActivityStatus.done,
      elapsedSecondsToday: 0,
      linkedTaskId: 7,
      categoryTag: 'Work',
      completedAt: now.subtract(const Duration(minutes: 15)),
    );
    final dueDose = MedicineLog(
      id: 1,
      medicineId: 11,
      dateStr: '2026-12-27',
      timeSlot: '14:50',
      isTaken: false,
      createdAt: now,
    );
    final nextDose = MedicineLog(
      id: 2,
      medicineId: 12,
      dateStr: '2026-12-27',
      timeSlot: '18:00',
      isTaken: false,
      createdAt: now,
    );
    final meds = {
      11: _med(11, 'Vitamin D', '14:50', now),
      12: _med(12, 'Magnesium', '18:00', now),
    };
    final promise = PromiseView(
      PromiseRow(
        id: 'p1',
        title: 'Secret Real Title',
        startDay: DateTime(2026, 12, 1),
        lengthDays: 30,
        status: 'active',
        createdAt: now,
        updatedAt: now,
      ),
      const [],
      const PromiseProgress(
        dayNumber: 27,
        length: 30,
        kept: 20,
        missed: 1,
        graceAllowance: 3,
        graceUsed: 1,
        streak: 5,
        best: 10,
        today: null,
        yesterdayOpen: true,
        finished: false,
        days: [],
      ),
    );

    final feed = buildHomeHeaderFeed(
      now: now,
      hasThings: true,
      hasCare: true,
      hasMoney: false,
      hasMind: true,
      hasFocus: true,
      dismissedIds: const {},
      activities: [linkedTask, doneTask],
      reminders: [overdueReminder],
      activeSession: activeSession,
      sessionRunning: true,
      activeDoseLogs: [dueDose, nextDose],
      medicinesById: meds,
      waterMl: 1800,
      waterGoal: 2000,
      activePromises: [promise],
      safePromiseLabelOf: (_) => 'Phoenix',
    );

    // Linked task is NOT duplicated alongside its live session.
    expect(feed.inProgress.length, 1);
    expect(feed.inProgress.single.title, 'Deep work');

    // Urgent has overdue reminder, due dose, and promise CODE WORD only (never secret title!).
    expect(feed.urgent.any((i) => i.title == 'Pay electricity'), isTrue);
    expect(feed.urgent.any((i) => i.title == 'Vitamin D'), isTrue);
    expect(feed.urgent.any((i) => i.title.contains('Phoenix')), isTrue);
    expect(
      feed.urgent.any((i) => i.title.contains('Secret Real Title')),
      isFalse,
    );

    // Tasks card shows recently completed task today.
    expect(feed.tasksAll.any((i) => i.title == 'Send invoice'), isTrue);
    // Care card shows upcoming dose only (due dose isn't duplicated, water isn't behind).
    expect(feed.careAll.length, 1);
    expect(feed.careAll.single.title, 'Magnesium');
  });

  test('missed doses stay out of Urgent due-now and group by slot in Care', () {
    final missedA = MedicineLog(
      id: 1,
      medicineId: 11,
      dateStr: '2026-12-27',
      timeSlot: '08:00',
      isTaken: false,
      createdAt: now,
    );
    final missedB = MedicineLog(
      id: 2,
      medicineId: 12,
      dateStr: '2026-12-27',
      timeSlot: '08:00',
      isTaken: false,
      createdAt: now,
    );
    final dueNow = MedicineLog(
      id: 3,
      medicineId: 13,
      dateStr: '2026-12-27',
      timeSlot: '14:50',
      isTaken: false,
      createdAt: now,
    );
    final nextA = MedicineLog(
      id: 4,
      medicineId: 11,
      dateStr: '2026-12-27',
      timeSlot: '20:00',
      isTaken: false,
      createdAt: now,
    );
    final nextB = MedicineLog(
      id: 5,
      medicineId: 12,
      dateStr: '2026-12-27',
      timeSlot: '20:00',
      isTaken: false,
      createdAt: now,
    );
    final meds = {
      11: _med(11, 'Drop 1', '08:00', now),
      12: _med(12, 'Drop 2', '08:00', now),
      13: _med(13, 'Vitamin D', '14:50', now),
    };
    final feed = buildHomeHeaderFeed(
      now: now,
      hasThings: false,
      hasCare: true,
      hasMoney: false,
      hasMind: false,
      hasFocus: false,
      dismissedIds: const {},
      activeDoseLogs: [missedA, missedB, dueNow, nextA, nextB],
      medicinesById: meds,
      waterMl: 1800,
      waterGoal: 2000,
    );
    // Only the actively due dose sits in Urgent.
    expect(feed.urgent.length, 1);
    expect(feed.urgent.single.title, 'Vitamin D');
    // Missed & upcoming doses live in Care, cleanly grouped by time slot.
    expect(feed.careAll.length, 2);
    expect(feed.careAll.first.title, 'Morning · 2 missed');
    expect(feed.careAll.first.tone, HeaderItemTone.pending);
    expect(feed.careAll.last.title, 'Evening · 2 doses');
  });

  test('dismissing money txns & actions clears money completely', () {
    final upcoming = Leaving(
      key: 'wifi',
      name: 'ACT Fibernet',
      on: DateTime(2026, 12, 28),
      kind: LeaveKind.bill,
      amountMinor: 99900,
    );
    final feed = buildHomeHeaderFeed(
      now: now,
      hasThings: false,
      hasCare: false,
      hasMoney: true,
      hasMind: false,
      hasFocus: false,
      dismissedIds: const {'money_bill:wifi|2026-12-28', 'tx:1', 'tx:2'},
      recentTransactions: [
        _tx(id: 1, title: 'Swiggy', amount: 320, date: now),
        _tx(id: 2, title: 'Zomato', amount: 540, date: now),
      ],
      moneyLeaving: [upcoming],
    );
    expect(feed.moneyHasAction, isFalse);
    expect(feed.moneyAll, isEmpty);
    expect(feed.hasAny, isFalse);
  });

  test('formatHeaderTime formats past and future times clearly', () {
    expect(formatHeaderTime(now, now), 'Just now');
    expect(
      formatHeaderTime(now.subtract(const Duration(minutes: 14)), now),
      '14m ago',
    );
    expect(
      formatHeaderTime(now.add(const Duration(minutes: 25)), now),
      'in 25m',
    );
    expect(formatHeaderTime(DateTime(2026, 12, 26, 10, 0), now), 'Yesterday');
    expect(formatHeaderTime(DateTime(2026, 12, 28, 9, 0), now), 'Tomorrow');
  });
}
