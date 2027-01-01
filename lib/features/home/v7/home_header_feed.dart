import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../core/buddy/buddy_pulse.dart' show slipGrace;
import '../../../core/database/app_database.dart';
import '../../../core/finance/fin_dispute.dart';
import '../../../core/finance/fin_engine.dart';
import '../../../core/finance/fin_providers.dart';
import '../../../core/finance/fin_types.dart';
import '../../../core/promises/promise_service.dart';
import '../../../core/providers/database_provider.dart';
import '../../medicine/medicine_today.dart';
import '../../money/money_activity.dart' show money;
import '../../money/money_data.dart' show unsorted;
import '../../money/money_leaving.dart';
import '../../money/money_payment_screen.dart' show txnKindLabel;

/// Filter category for the Home header live updates & attention feed.
enum HeaderFeedCategory {
  all('All'),
  urgent('Urgent'),
  live('Live'),
  money('Money'),
  tasks('Tasks'),
  care('Care'),
  nourish('Nourish'),
  mind('Mind'),
  promises('Promises'),
  trip('Trip');

  const HeaderFeedCategory(this.label);
  final String label;
}

/// Visual tone for a feed row icon / pill / amount.
enum HeaderItemTone { neutral, live, pending, urgent, positive, mind }

/// Explicit action triggered by tapping a row or its trailing pill.
enum HeaderActionKind {
  openThings,
  openTask,
  openReminders,
  openFocus,
  openCareMedicine,
  takeDose,
  addWater,
  openMoney,
  openPayment,
  openMoneyReview,
  openMoneySort,
  openMoneyVerify,
  openMoneyDispute,
  openMoneyBills,
  openThought,
  openPromises,
}

@immutable
class HeaderFeedItem {
  const HeaderFeedItem({
    required this.id,
    required this.category,
    required this.featureTag,
    required this.title,
    required this.subtitle,
    required this.actionKind,
    this.tone = HeaderItemTone.neutral,
    this.trailingText,
    this.actionLabel,
    this.txCategory,
    this.routeId,
    this.doseIds = const [],
    this.intId,
    this.isUrgent = false,
  });

  final String id;

  /// Which feature owns this occurrence.
  final HeaderFeedCategory category;

  /// Short category label shown in cross-feature sections ("Money", "Medicine").
  final String featureTag;
  final String title;
  final String subtitle;
  final HeaderActionKind actionKind;
  final HeaderItemTone tone;

  /// Right-hand value (e.g. "₹320", "+₹5,000"). Mutually exclusive with big button.
  final String? trailingText;

  /// Compact 1-tap action pill (e.g. "Take", "Review", "Sort", "+250 ml").
  final String? actionLabel;

  /// Original money category name for rendering its icon inside Money rows.
  final String? txCategory;

  /// String id (e.g. activity id for `/things?focus=<id>`).
  final String? routeId;

  /// Dose log ids for 1-tap Take.
  final List<int> doseIds;

  /// Numeric id (e.g. transaction id or thought id).
  final int? intId;
  final bool isUrgent;
}

@immutable
class HomeHeaderFeed {
  const HomeHeaderFeed({
    required this.urgent,
    required this.inProgress,
    required this.money,
    required this.moneyAll,
    required this.tasks,
    required this.tasksAll,
    required this.care,
    required this.careAll,
    this.nourish = const [],
    this.nourishAll = const [],
    required this.mind,
    required this.mindAll,
    required this.promises,
    required this.promisesAll,
    required this.moneyHasAction,
  });

  final List<HeaderFeedItem> urgent;
  final List<HeaderFeedItem> inProgress;

  /// Compact slice for the `All` view vs full slice when filtered to one feature.
  final List<HeaderFeedItem> money;
  final List<HeaderFeedItem> moneyAll;
  final List<HeaderFeedItem> tasks;
  final List<HeaderFeedItem> tasksAll;
  final List<HeaderFeedItem> care;
  final List<HeaderFeedItem> careAll;
  final List<HeaderFeedItem> nourish;
  final List<HeaderFeedItem> nourishAll;
  final List<HeaderFeedItem> mind;
  final List<HeaderFeedItem> mindAll;
  final List<HeaderFeedItem> promises;
  final List<HeaderFeedItem> promisesAll;

  /// True when Money has pending reviews, failed bills, disputes, suspicious,
  /// due-soon bills, or uncategorized payments.
  final bool moneyHasAction;

  bool get hasAny =>
      urgent.isNotEmpty ||
      inProgress.isNotEmpty ||
      moneyAll.isNotEmpty ||
      tasksAll.isNotEmpty ||
      careAll.isNotEmpty ||
      nourishAll.isNotEmpty ||
      mindAll.isNotEmpty ||
      promisesAll.isNotEmpty;

  /// Urgent items belonging to a single feature (for filtered tabs).
  List<HeaderFeedItem> urgentFor(HeaderFeedCategory c) => [
    for (final item in urgent)
      if (item.category == c) item,
  ];

  /// All items for a focused category tab (urgent first, zero duplicates).
  List<HeaderFeedItem> expandedFor(HeaderFeedCategory c) => switch (c) {
    HeaderFeedCategory.urgent => urgent,
    HeaderFeedCategory.live => inProgress,
    HeaderFeedCategory.money => [...urgentFor(c), ...moneyAll],
    HeaderFeedCategory.tasks => [...urgentFor(c), ...tasksAll],
    HeaderFeedCategory.care => [...urgentFor(c), ...careAll],
    HeaderFeedCategory.nourish => [...urgentFor(c), ...nourishAll],
    HeaderFeedCategory.mind => mindAll,
    HeaderFeedCategory.promises => [...urgentFor(c), ...promisesAll],
    _ => const [],
  };

  /// Count of items shown when focusing on [c].
  int countFor(HeaderFeedCategory c) => expandedFor(c).length;
}

/// Formats an occurrence timestamp as a calm, scannable relative label.
String formatHeaderTime(DateTime when, DateTime now) {
  final diff = now.difference(when);
  if (diff.isNegative) {
    final ahead = when.difference(now);
    if (ahead.inMinutes < 1) return 'Now';
    if (ahead.inMinutes < 60) return 'in ${ahead.inMinutes}m';
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(when.year, when.month, when.day);
    final dayDiff = day.difference(today).inDays;
    if (dayDiff == 0) return 'at ${DateFormat('h:mm a').format(when)}';
    if (dayDiff == 1) return 'Tomorrow';
    if (dayDiff < 7) return DateFormat('EEE').format(when);
    return DateFormat('d MMM').format(when);
  }
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(when.year, when.month, when.day);
  final dayDiff = today.difference(day).inDays;
  if (dayDiff == 0) {
    if (diff.inHours < 6) return '${diff.inHours}h ago';
    return 'Today, ${DateFormat('h:mm a').format(when)}';
  }
  if (dayDiff == 1) return 'Yesterday';
  if (when.year == now.year) return DateFormat('d MMM').format(when);
  return DateFormat('d MMM y').format(when);
}

/// Builds the single-line preview text for a thought without empty blanks.
String _thoughtPreview(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  return cleaned.isEmpty ? 'Untitled thought' : cleaned;
}

/// Whether water intake is meaningfully behind pace (mirrors `BuddyPulse`).
bool isWaterBehindPace({
  required int waterMl,
  required int waterGoal,
  required DateTime now,
}) {
  if (waterGoal <= 0 || waterMl >= waterGoal) return false;
  final h = now.hour + now.minute / 60;
  final share = ((h - 8) / 14).clamp(0.0, 1.0);
  final expected = (waterGoal * share).round();
  return expected - waterMl >= 500;
}

/// Pure builder that turns live feature state into categorized, duplicate-free
/// Home header updates — recent occurrences, in-progress work, and urgent
/// items needing attention (never static dashboard totals).
HomeHeaderFeed buildHomeHeaderFeed({
  required DateTime now,
  required bool hasThings,
  required bool hasCare,
  bool? hasNourish,
  required bool hasMoney,
  required bool hasMind,
  required bool hasFocus,
  required Set<String> dismissedIds,
  List<TodayActivityItem> activities = const [],
  List<Reminder> reminders = const [],
  TimeSession? activeSession,
  bool sessionRunning = false,
  bool sessionPaused = false,
  List<MedicineLog> activeDoseLogs = const [],
  Map<int, Medicine> medicinesById = const {},
  int waterMl = 0,
  int waterGoal = 2000,
  List<FinanceTransaction> recentTransactions = const [],
  List<FinReviewItem> moneyReviews = const [],
  List<Leaving> moneyLeaving = const [],
  List<Thought> recentThoughts = const [],
  List<PromiseView> activePromises = const [],
  String Function(PromiseView)? safePromiseLabelOf,
}) {
  final today = DateTime(now.year, now.month, now.day);
  bool keep(String id) => !dismissedIds.contains(id);

  final urgent = <HeaderFeedItem>[];
  final inProgress = <HeaderFeedItem>[];
  final moneyActionsAll = <HeaderFeedItem>[];
  final moneyRecentAll = <HeaderFeedItem>[];
  final tasksAll = <HeaderFeedItem>[];
  final careAll = <HeaderFeedItem>[];
  final nourishAll = <HeaderFeedItem>[];
  final mindAll = <HeaderFeedItem>[];
  final promisesAll = <HeaderFeedItem>[];
  var moneyHasAction = false;

  // ── 1. IN PROGRESS (Focus / Activity timer + active tasks) ───────────────
  final activeLinkedTaskId = activeSession?.linkedTaskId;
  if (hasFocus || hasThings) {
    if (activeSession != null && (sessionRunning || sessionPaused)) {
      final elapsedMin = now.difference(activeSession.startedAt).inMinutes;
      final id = 'live_session:${activeSession.id}';
      if (keep(id)) {
        final label = activeSession.label.trim().isEmpty
            ? 'Focus session'
            : activeSession.label.trim();
        inProgress.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.live,
            featureTag: sessionPaused ? 'Paused' : 'Live',
            title: label,
            subtitle: sessionPaused
                ? 'Paused · started ${formatHeaderTime(activeSession.startedAt, now)}'
                : elapsedMin < 1
                ? 'Running now'
                : 'In progress · ${elapsedMin}m elapsed',
            tone: sessionPaused ? HeaderItemTone.pending : HeaderItemTone.live,
            actionKind: HeaderActionKind.openFocus,
            actionLabel: 'Open',
          ),
        );
      }
    }
  }

  if (hasThings) {
    final nonDose = activities.where((a) => !a.isDose).toList();
    for (final a in nonDose) {
      if (a.status == TodayActivityStatus.inProgress ||
          a.status == TodayActivityStatus.paused) {
        if (activeLinkedTaskId != null &&
            a.linkedTaskId == activeLinkedTaskId) {
          continue; // Already surfaced as live session above.
        }
        final id = 'live_task:${a.id}';
        if (!keep(id)) continue;
        final mins = a.elapsedSecondsToday ~/ 60;
        inProgress.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.live,
            featureTag: 'Task',
            title: a.title,
            subtitle: a.status == TodayActivityStatus.paused
                ? 'Paused${mins > 0 ? ' · ${mins}m logged' : ''}'
                : mins > 0
                ? 'In progress · ${mins}m logged'
                : 'In progress right now',
            tone: a.status == TodayActivityStatus.paused
                ? HeaderItemTone.pending
                : HeaderItemTone.live,
            actionKind: HeaderActionKind.openTask,
            routeId: a.id,
            actionLabel: 'Open',
          ),
        );
      }
    }
  }

  // ── 2. CARE (Due-now in Urgent; missed, upcoming & taken cleanly categorized in Care) ──
  if (hasCare) {
    final dueNow = dueDoses(activeDoseLogs, now);
    final missed = [
      for (final l in activeDoseLogs)
        if (resolveDoseStatus(l, now) == DoseStatus.missed) l,
    ]..sort((a, b) => doseScheduledAt(a).compareTo(doseScheduledAt(b)));
    final upcoming = [
      for (final l in activeDoseLogs)
        if (resolveDoseStatus(l, now) == DoseStatus.upcoming) l,
    ]..sort((a, b) => doseScheduledAt(a).compareTo(doseScheduledAt(b)));
    final taken = [
      for (final l in activeDoseLogs)
        if (resolveDoseStatus(l, now) == DoseStatus.taken) l,
    ]..sort((a, b) => doseScheduledAt(b).compareTo(doseScheduledAt(a)));

    if (dueNow.isNotEmpty) {
      final ids = [for (final d in dueNow) d.id];
      final id = 'dose_due:${ids.join(",")}';
      if (keep(id)) {
        final firstMed = medicinesById[dueNow.first.medicineId]?.name.trim();
        final left = doseWindowLeft(dueNow.first, now);
        urgent.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.care,
            featureTag: 'Care Plan',
            title: dueNow.length == 1
                ? (firstMed?.isNotEmpty == true ? firstMed! : 'Dose due now')
                : '${dueNow.length} doses due now',
            subtitle: left == null ? 'Due now' : 'Due now · $left',
            tone: HeaderItemTone.urgent,
            actionKind: HeaderActionKind.takeDose,
            actionLabel: 'Take',
            doseIds: ids,
            isUrgent: true,
          ),
        );
      }
    }

    // Group missed doses by time slot and keep them in Care (pending amber),
    // never mixed into Urgent "Due now".
    final missedBySlot = <String, List<MedicineLog>>{};
    for (final m in missed) {
      (missedBySlot[m.timeSlot] ??= []).add(m);
    }
    for (final e in missedBySlot.entries) {
      final slotLogs = e.value;
      final id = 'dose_missed:${e.key}:${slotLogs.map((l) => l.id).join(",")}';
      if (!keep(id)) continue;
      final firstMed = medicinesById[slotLogs.first.medicineId]?.name.trim();
      final when = doseScheduledAt(slotLogs.first, fallbackDay: now);
      final clockText =
          '${when.hour == 0 ? 12 : (when.hour > 12 ? when.hour - 12 : when.hour)}:${when.minute.toString().padLeft(2, '0')} ${when.hour >= 12 ? 'pm' : 'am'}';
      careAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.care,
          featureTag: 'Care Plan',
          title: slotLogs.length == 1
              ? (firstMed?.isNotEmpty == true ? firstMed! : 'Missed dose')
              : '${dayPartOf(e.key)} · ${slotLogs.length} missed',
          subtitle: 'Missed earlier · $clockText',
          tone: HeaderItemTone.pending,
          actionKind: HeaderActionKind.openCareMedicine,
          actionLabel: 'Review',
        ),
      );
    }

    // Group upcoming doses by time slot so the feed reads cleanly instead of
    // repeating individual pill names from the same moment.
    final upcomingBySlot = <String, List<MedicineLog>>{};
    for (final u in upcoming) {
      (upcomingBySlot[u.timeSlot] ??= []).add(u);
    }
    for (final e in upcomingBySlot.entries.take(2)) {
      final slotLogs = e.value;
      final id = 'dose_next:${e.key}:${slotLogs.first.id}';
      if (!keep(id)) continue;
      final firstMed = medicinesById[slotLogs.first.medicineId]?.name.trim();
      final scheduled = doseScheduledAt(slotLogs.first, fallbackDay: now);
      careAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.care,
          featureTag: 'Care Plan',
          title: slotLogs.length == 1
              ? (firstMed?.isNotEmpty == true ? firstMed! : 'Upcoming dose')
              : '${dayPartOf(e.key)} · ${slotLogs.length} doses',
          subtitle: 'Next ${formatHeaderTime(scheduled, now)}',
          tone: HeaderItemTone.neutral,
          actionKind: HeaderActionKind.openCareMedicine,
        ),
      );
    }

    if (taken.isNotEmpty) {
      final latest = taken.first;
      final id = 'dose_taken:${latest.id}';
      if (keep(id)) {
        final name = medicinesById[latest.medicineId]?.name.trim();
        final when =
            latest.takenAt ?? doseScheduledAt(latest, fallbackDay: now);
        careAll.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.care,
            featureTag: 'Care Plan',
            title: '${name?.isNotEmpty == true ? name! : 'Dose'} taken',
            subtitle: formatHeaderTime(when, now),
            tone: HeaderItemTone.positive,
            actionKind: HeaderActionKind.openCareMedicine,
          ),
        );
      }
    }
  }

  // ── 2b. NOURISH (Everyday fuel & hydration — strictly separate from medical Care) ──
  if (hasNourish ?? hasCare) {
    if (isWaterBehindPace(waterMl: waterMl, waterGoal: waterGoal, now: now)) {
      const id = 'care_water_nudge';
      if (keep(id)) {
        nourishAll.add(
          const HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.nourish,
            featureTag: 'Nourish',
            title: 'Time for a glass of water',
            subtitle: 'Running behind today’s pace',
            tone: HeaderItemTone.live,
            actionKind: HeaderActionKind.addWater,
            actionLabel: '+250 ml',
          ),
        );
      }
    }
  }

  // ── 3. MONEY (Action needed + recent transactions, zero monthly totals) ──
  if (hasMoney) {
    final validTxns = [
      for (final tx in recentTransactions)
        if (txVerifyStateOf(tx) != TxVerifyState.wrongEntry) tx,
    ];
    final median = medianSpendingMinor(validTxns);

    // Failed bills / autopay -> URGENT
    for (final bill in moneyLeaving) {
      if (bill.kind == LeaveKind.failed) {
        final id = 'money_failed:${bill.id}';
        if (keep(id)) {
          moneyHasAction = true;
          urgent.add(
            HeaderFeedItem(
              id: id,
              category: HeaderFeedCategory.money,
              featureTag: 'Money',
              title: '${bill.name} payment failed',
              subtitle: bill.amountMinor != null
                  ? 'Failed · ${money(bill.amountMinor!)}'
                  : 'Needs retry or review',
              tone: HeaderItemTone.urgent,
              actionKind: HeaderActionKind.openMoneyBills,
              actionLabel: 'Fix',
              isUrgent: true,
            ),
          );
        }
      }
    }

    // Disputed payments -> URGENT
    for (final tx in validTxns) {
      if (txVerifyStateOf(tx) == TxVerifyState.disputed) {
        final id = 'money_disputed:${tx.id}';
        if (keep(id)) {
          moneyHasAction = true;
          final line = FinEngine.lineOf(tx);
          urgent.add(
            HeaderFeedItem(
              id: id,
              category: HeaderFeedCategory.money,
              featureTag: 'Money',
              title: 'Disputed: ${tx.title}',
              subtitle: '${money(line.amountMinor, line.currency)} · follow up',
              tone: HeaderItemTone.urgent,
              actionKind: HeaderActionKind.openMoneyDispute,
              intId: tx.id,
              actionLabel: 'Act',
              isUrgent: true,
            ),
          );
        }
        break;
      }
    }

    // Suspicious recent payments (last 30 days) -> URGENT
    final cutoff30 = now.subtract(const Duration(days: 30));
    for (final tx in validTxns) {
      if (tx.date.isAfter(cutoff30) &&
          looksSuspiciousPayment(tx, medianMinor: median)) {
        final id = 'money_suspicious:${tx.id}';
        if (keep(id)) {
          moneyHasAction = true;
          final line = FinEngine.lineOf(tx);
          urgent.add(
            HeaderFeedItem(
              id: id,
              category: HeaderFeedCategory.money,
              featureTag: 'Money',
              title: 'Verify: ${tx.title}',
              subtitle:
                  'Unusual amount · ${money(line.amountMinor, line.currency)}',
              tone: HeaderItemTone.urgent,
              actionKind: HeaderActionKind.openMoneyVerify,
              intId: tx.id,
              actionLabel: 'Check',
              isUrgent: true,
            ),
          );
        }
        break;
      }
    }

    // Auto-detected SMS / Gmail / notification items waiting for confirmation.
    // Filter individually by review ID so count changes never resurrect a
    // dismissed prompt.
    final pendingReviews = [
      for (final r in moneyReviews)
        if (keep('money_review:${r.review.id}') && r.found.amountMinor > 0) r,
    ];
    if (pendingReviews.isNotEmpty) {
      final first = pendingReviews.first;
      final id = 'money_review:${first.review.id}';
      moneyHasAction = true;
      final merchant = first.found.merchantRaw?.trim();
      final amt = money(first.found.amountMinor, first.found.currency);
      final sourceLabel = switch (first.found.source) {
        'sms' => 'SMS',
        'notification' => 'App alert',
        'receipt' => 'Receipt',
        _ => 'Import',
      };
      final item = HeaderFeedItem(
        id: id,
        category: HeaderFeedCategory.money,
        featureTag: 'Money',
        title: pendingReviews.length == 1
            ? 'Confirm ${merchant?.isNotEmpty == true ? merchant! : 'payment'}'
            : '${pendingReviews.length} detected payments',
        subtitle: pendingReviews.length == 1
            ? '$amt · $sourceLabel · ${formatHeaderTime(first.found.occurredAt, now)}'
            : 'From $sourceLabel · check before counting',
        tone: HeaderItemTone.pending,
        actionKind: HeaderActionKind.openMoneyReview,
        actionLabel: 'Review',
        isUrgent: true,
      );
      urgent.add(item);
    }

    // Upcoming bills / autopay due soon (non-failed, within 7 days)
    for (final bill in moneyLeaving) {
      if (bill.kind == LeaveKind.failed) continue;
      if (bill.amountMinor != null && bill.amountMinor! <= 0) continue;
      final dayDiff = DateTime(
        bill.on.year,
        bill.on.month,
        bill.on.day,
      ).difference(today).inDays;
      if (dayDiff > 7) continue;
      final id = 'money_bill:${bill.id}';
      if (!keep(id)) continue;
      moneyHasAction = true;
      final when = dayDiff <= 0
          ? 'Due today'
          : dayDiff == 1
          ? 'Due tomorrow'
          : 'Due in $dayDiff days';
      final priceJump =
          bill.wasMinor != null &&
          bill.amountMinor != null &&
          bill.amountMinor! > bill.wasMinor!;
      moneyActionsAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.money,
          featureTag: 'Bill',
          title: bill.name,
          subtitle: [
            when,
            if (bill.amountMinor != null) money(bill.amountMinor!),
            if (bill.fromSms) 'SMS',
            if (priceJump) 'Price up',
          ].join(' · '),
          tone: dayDiff <= 1 ? HeaderItemTone.pending : HeaderItemTone.neutral,
          actionKind: HeaderActionKind.openMoneyBills,
          actionLabel: 'Manage',
        ),
      );
    }

    // Uncategorized recent spending needing sort.
    // Keyed by the newest item's ID so sorting another payment does not
    // resurrect a dismissed prompt.
    final toSort = unsorted(validTxns)
        .where(
          (x) =>
              txVerifyStateOf(x) != TxVerifyState.disputed &&
              txVerifyStateOf(x) != TxVerifyState.refunded,
        )
        .toList();
    if (toSort.isNotEmpty) {
      final id = 'money_sort:${toSort.first.id}';
      if (keep(id)) {
        moneyHasAction = true;
        moneyActionsAll.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.money,
            featureTag: 'Sort',
            title: toSort.length == 1
                ? '1 payment needs category'
                : '${toSort.length} payments need category',
            subtitle: 'Latest: ${toSort.first.title}',
            tone: HeaderItemTone.pending,
            actionKind: HeaderActionKind.openMoneySort,
            actionLabel: 'Sort',
          ),
        );
      }
    }

    // Recent transactions (the actual occurrences — newest first!).
    // Only surface genuinely recent entries (last 48 hours) with a positive
    // amount so stale old payments never reappear as "live notifications".
    final cutoff48 = now.subtract(const Duration(hours: 48));
    for (final tx
        in validTxns.where((x) => !x.date.isBefore(cutoff48)).take(5)) {
      final id = 'tx:${tx.id}';
      if (!keep(id)) continue;
      final line = FinEngine.lineOf(tx);
      if (line.amountMinor <= 0) continue;
      final kind = line.kind;
      final inflow = kind == FinKind.income || kind.reducesSpending;
      final moved = !inflow && !kind.isSpending;
      final what = switch (kind) {
        FinKind.refund ||
        FinKind.reversal ||
        FinKind.transfer ||
        FinKind.cardBillPayment ||
        FinKind.investment => txnKindLabel(kind),
        _ => line.category,
      };
      final amountText =
          '${inflow ? '+' : ''}${money(line.amountMinor, line.currency)}';
      moneyRecentAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.money,
          featureTag: 'Money',
          title: tx.title,
          subtitle: [
            what,
            formatHeaderTime(tx.date, now),
            if (tx.origin == 'auto') 'Auto',
          ].join(' · '),
          trailingText: amountText,
          txCategory: line.category,
          tone: inflow
              ? HeaderItemTone.positive
              : moved
              ? HeaderItemTone.neutral
              : HeaderItemTone.neutral,
          actionKind: HeaderActionKind.openPayment,
          intId: tx.id,
        ),
      );
    }
  }

  // ── 4. TASKS & REMINDERS (Overdue in Urgent; upcoming & recently done in Tasks)
  if (hasThings) {
    final overdueRemIds = <int>{};
    for (final r in reminders) {
      if (!r.isActive) continue;
      if (r.scheduledAt.isBefore(now)) {
        overdueRemIds.add(r.id);
        final id = 'rem_overdue:${r.id}';
        if (keep(id)) {
          urgent.add(
            HeaderFeedItem(
              id: id,
              category: HeaderFeedCategory.tasks,
              featureTag: 'Reminder',
              title: r.title,
              subtitle: 'Overdue · ${formatHeaderTime(r.scheduledAt, now)}',
              tone: HeaderItemTone.urgent,
              actionKind: HeaderActionKind.openReminders,
              actionLabel: 'Open',
              isUrgent: true,
            ),
          );
        }
      }
    }

    final nonDose = activities.where((a) => !a.isDose).toList();
    final urgentTaskIds = <String>{};
    for (final a in nonDose) {
      if (a.status == TodayActivityStatus.done ||
          a.status == TodayActivityStatus.inProgress ||
          a.status == TodayActivityStatus.paused) {
        continue;
      }
      final slipped =
          a.scheduledTime != null &&
          now.isAfter(a.scheduledTime!.add(slipGrace));
      if (a.isOverdue || slipped) {
        urgentTaskIds.add(a.id);
        final id = 'task_urgent:${a.id}';
        if (keep(id)) {
          urgent.add(
            HeaderFeedItem(
              id: id,
              category: HeaderFeedCategory.tasks,
              featureTag: 'Task',
              title: a.title,
              subtitle: a.isOverdue
                  ? 'Overdue task'
                  : 'Slipped · was ${DateFormat('h:mm a').format(a.scheduledTime!)}',
              tone: HeaderItemTone.urgent,
              actionKind: HeaderActionKind.openTask,
              routeId: a.id,
              actionLabel: 'Open',
              isUrgent: true,
            ),
          );
        }
      }
    }

    // Upcoming reminders due later today
    final upcomingRems = [
      for (final r in reminders)
        if (r.isActive && !overdueRemIds.contains(r.id)) r,
    ]..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    for (final r in upcomingRems.take(3)) {
      final id = 'rem_next:${r.id}';
      if (!keep(id)) continue;
      tasksAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.tasks,
          featureTag: 'Reminder',
          title: r.title,
          subtitle: 'Reminder ${formatHeaderTime(r.scheduledAt, now)}',
          tone: HeaderItemTone.pending,
          actionKind: HeaderActionKind.openReminders,
        ),
      );
    }

    // Upcoming open tasks (timed soonest first, then untimed)
    final upcomingTasks =
        [
          for (final a in nonDose)
            if (a.status == TodayActivityStatus.notStarted &&
                !urgentTaskIds.contains(a.id))
              a,
        ]..sort((a, b) {
          if (a.scheduledTime != null && b.scheduledTime != null) {
            return a.scheduledTime!.compareTo(b.scheduledTime!);
          }
          if (a.scheduledTime != null) return -1;
          if (b.scheduledTime != null) return 1;
          return 0;
        });

    for (final a in upcomingTasks.take(3)) {
      final id = 'task_next:${a.id}';
      if (!keep(id)) continue;
      tasksAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.tasks,
          featureTag: 'Task',
          title: a.title,
          subtitle: a.scheduledTime != null
              ? 'Next ${formatHeaderTime(a.scheduledTime!, now)}'
              : 'Up next today',
          tone: HeaderItemTone.neutral,
          actionKind: HeaderActionKind.openTask,
          routeId: a.id,
        ),
      );
    }

    // Recently completed tasks today (recent occurrence / momentum)
    final doneToday = [
      for (final a in nonDose)
        if (a.status == TodayActivityStatus.done &&
            a.completedAt != null &&
            !a.completedAt!.isBefore(today))
          a,
    ]..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));

    for (final a in doneToday.take(2)) {
      final id = 'task_done:${a.id}';
      if (!keep(id)) continue;
      tasksAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.tasks,
          featureTag: 'Done',
          title: a.title,
          subtitle: 'Completed ${formatHeaderTime(a.completedAt!, now)}',
          tone: HeaderItemTone.positive,
          actionKind: HeaderActionKind.openThings,
        ),
      );
    }
  }

  // ── 5. MINDSPACE (Recent active thoughts captured today) ─────────────────
  if (hasMind) {
    final activeToday = [
      for (final th in recentThoughts)
        if (!th.isArchived && !th.isCompleted && !th.createdAt.isBefore(today))
          th,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    for (final th in activeToday.take(4)) {
      final id = 'thought:${th.id}';
      if (!keep(id)) continue;
      mindAll.add(
        HeaderFeedItem(
          id: id,
          category: HeaderFeedCategory.mind,
          featureTag: 'Mind',
          title: _thoughtPreview(th.content),
          subtitle: 'Captured ${formatHeaderTime(th.createdAt, now)}',
          tone: HeaderItemTone.mind,
          actionKind: HeaderActionKind.openThought,
          intId: th.id,
        ),
      );
    }
  }

  // ── 6. PROMISES (Code word ONLY — never leaks locked/secret text) ────────
  for (final p in activePromises) {
    final label = (safePromiseLabelOf?.call(p) ?? p.title).trim();
    if (label.isEmpty) continue;
    if (p.progress.yesterdayOpen) {
      final id = 'promise_y:${p.id}';
      if (keep(id)) {
        urgent.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.promises,
            featureTag: 'Promise',
            title: '◈  $label',
            subtitle: 'Yesterday’s check-in waiting',
            tone: HeaderItemTone.pending,
            actionKind: HeaderActionKind.openPromises,
            actionLabel: 'Check in',
            isUrgent: true,
          ),
        );
      }
    } else if (!p.progress.answeredToday) {
      final id = 'promise_t:${p.id}';
      if (keep(id)) {
        promisesAll.add(
          HeaderFeedItem(
            id: id,
            category: HeaderFeedCategory.promises,
            featureTag: 'Promise',
            title: '◈  $label',
            subtitle: 'Today’s check-in waiting',
            tone: HeaderItemTone.neutral,
            actionKind: HeaderActionKind.openPromises,
            actionLabel: 'Check in',
          ),
        );
      }
    }
  }

  // Compose compact `All` slices (calm, crisp, zero walls of text).
  final moneyAll = [...moneyActionsAll, ...moneyRecentAll];
  final moneyCompact = <HeaderFeedItem>[
    ...moneyActionsAll.take(1),
    ...moneyRecentAll.take(2),
  ];

  return HomeHeaderFeed(
    urgent: urgent,
    inProgress: inProgress,
    money: moneyCompact,
    moneyAll: moneyAll,
    tasks: tasksAll.take(2).toList(),
    tasksAll: tasksAll,
    care: careAll.take(2).toList(),
    careAll: careAll,
    nourish: nourishAll.take(2).toList(),
    nourishAll: nourishAll,
    mind: mindAll.take(1).toList(),
    mindAll: mindAll,
    promises: promisesAll.take(1).toList(),
    promisesAll: promisesAll,
    moneyHasAction: moneyHasAction,
  );
}
