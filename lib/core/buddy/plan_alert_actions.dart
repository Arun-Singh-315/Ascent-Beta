import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_service.dart';
import '../notifications/reminder_alert_sync.dart';
import '../security/app_lock_provider.dart'
    show
        kAppLockEnabledKey,
        kAppLockAllowNotificationsKey,
        kAppLockRedactContentKey;
import 'buddy_plans.dart';
import 'day_alarms.dart';
import 'day_state.dart';
import 'plan_alerts.dart';

/// First notification id for plan heads-ups (40 slots; the last one says
/// what a button changed).
const planAlertIdBase = 830300;
const _noteId = planAlertIdBase + 39;

/// Recaps after plans end (5 slots).
const _recapIdBase = planAlertIdBase + 40;

const _channel = 'ascent_plan_v1';
const _channelName = 'Plan heads-ups';
const _group = 'ascent.plan';

/// Whether [actionId] is a button on a plan heads-up.
bool isPlanAction(String actionId) =>
    actionId == planActionLater ||
    actionId == planActionSkip ||
    actionId == planActionCarry ||
    isDayAction(actionId);

/// Applies +15 min or Skip from a plan heads-up: moves the step and re-plans
/// the rest. Returns the one-line note to tell the person, or null when the
/// plan or step is gone.
Future<String?> applyPlanAction(
  AppDatabase db,
  String actionId,
  String? payload, {
  DateTime Function()? clock,
}) async {
  if (isDayAction(actionId)) {
    return applyDayAction(db, actionId, clock: clock);
  }
  final q = Uri.tryParse(payload ?? '')?.queryParameters ?? const {};
  final planId = q['plan'];
  if (planId == null) return null;
  final store = BuddyPlans(db, clock: clock);
  final plan = await store.byId(planId);
  if (plan == null) return null;
  if (actionId == planActionCarry) {
    final shift = carryRest(plan, (clock ?? DateTime.now)());
    if (shift == null) return null;
    await store.moveSteps(shift.times);
    for (final id in shift.times.keys) {
      await store.skipStep(planId, id);
    }
    return shift.note;
  }
  final taskId = int.tryParse(q['focus'] ?? '');
  if (taskId == null) return null;
  final now = (clock ?? DateTime.now)();
  final shift = replanRest(plan, taskId, actionId, now);
  if (shift == null) return null;
  await store.moveSteps(shift.times);
  if (actionId == planActionSkip) await store.skipStep(planId, taskId);
  return shift.note;
}

/// Cancels and re-schedules a heads-up before each open step of today's and
/// tomorrow's plans, with Start, +15 min and Skip. None come once a day has
/// slipped or on a rest day ([days]); one "Everything okay?" comes instead.
Future<void> schedulePlanAlerts(
  AppDatabase db,
  NotificationService service, {
  required bool redact,
}) => service.batch(() => _schedulePlanAlerts(db, service, redact: redact));

Future<void> _schedulePlanAlerts(
  AppDatabase db,
  NotificationService service, {
  required bool redact,
}) async {
  await cancelPlanAlerts(service);
  final now = DateTime.now();
  final days = await dayPictures(db, now);
  await scheduleDayChecks(service, days, now, redact: redact);
  await holdReminders(db, service, await remindersToHold(db, days, now));
  final store = BuddyPlans(db);
  final today = DateTime(now.year, now.month, now.day);
  final rows = await store.between(today, today.add(const Duration(days: 2)));
  final plans = [for (final r in rows) await store.live(r)];
  await _scheduleRecaps(service, plans, days, now, redact: redact);
  // Steps of different plans in the same moment make one heads-up.
  final alerts = clubPlanAlerts(
    planAlerts(
      plans,
      now,
      redact: redact,
    ).where((a) => !dayHolds(days, a.at)).toList(),
    redact: redact,
  ).take(_noteId - planAlertIdBase);
  for (final (i, a) in alerts.indexed) {
    await service.scheduleThingsCheckIn(
      id: planAlertIdBase + i,
      at: a.at,
      title: a.title,
      body: a.body,
      payload: a.payload,
      channelId: _channel,
      channelName: _channelName,
      summary: 'Your plan',
      group: _group,
      actions: a.actions.isEmpty
          ? const []
          : const [
              AndroidNotificationAction(
                planActionStart,
                'Start',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(planActionLater, '+15 min'),
              AndroidNotificationAction(planActionSkip, 'Skip'),
            ],
    );
  }
}

Future<void> _scheduleRecaps(
  NotificationService service,
  List<LivePlan> plans,
  List<DayPicture> days,
  DateTime now, {
  required bool redact,
}) async {
  final recaps = [
    for (final p in plans) ?planRecap(p, now, redact: redact),
  ].where((r) => !dayHolds(days, r.at)).take(5);
  for (final (i, r) in recaps.indexed) {
    await service.scheduleThingsCheckIn(
      id: _recapIdBase + i,
      at: r.at,
      title: r.title,
      body: r.body,
      payload: r.payload,
      channelId: _channel,
      channelName: _channelName,
      summary: 'Your plan',
      group: _group,
      actions: [
        const AndroidNotificationAction(
          planActionTomorrow,
          'Plan tomorrow',
          showsUserInterface: true,
        ),
        if (r.actions.contains(planActionCarry))
          const AndroidNotificationAction(planActionCarry, 'Move the rest'),
      ],
    );
  }
}

/// Takes back every scheduled plan heads-up (not the last note).
Future<void> cancelPlanAlerts(NotificationService service) async {
  for (var id = planAlertIdBase; id < _noteId; id++) {
    await service.cancel(id);
  }
  for (var id = _recapIdBase; id < _recapIdBase + 5; id++) {
    await service.cancel(id);
  }
  for (var id = dayCheckIdBase; id < dayCheckIdBase + 2; id++) {
    await service.cancel(id);
  }
}

/// Says, in the plan's group, what a button changed ("DSA moved to 8:30 pm").
Future<void> postPlanNote(NotificationService service, String note) =>
    service.scheduleThingsCheckIn(
      id: _noteId,
      at: DateTime.now().add(const Duration(seconds: 2)),
      title: 'Plan updated',
      body: note,
      payload: '/buddy',
      channelId: _channel,
      channelName: _channelName,
      summary: 'Your plan',
      group: _group,
    );

/// +15 min or Skip tapped while Ascent is closed: runs in a fresh
/// background isolate. Moves the steps, re-arms the heads-ups (minding app
/// lock) and says what changed.
Future<void> applyPlanActionWhileClosed(
  String actionId,
  String? payload,
) async {
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    final service = NotificationService.instance;
    await service.initialize();
    final note = await applyPlanAction(db, actionId, payload);
    if (note == null) return;
    final prefs = await SharedPreferences.getInstance();
    final locked = prefs.getBool(kAppLockEnabledKey) ?? false;
    if (locked && !(prefs.getBool(kAppLockAllowNotificationsKey) ?? true)) {
      return;
    }
    final redact = locked && (prefs.getBool(kAppLockRedactContentKey) ?? true);
    await schedulePlanAlerts(db, service, redact: redact);
    // Reminders that moved or may ring again.
    await ReminderAlertSync.device(db).sync(onlyPending: true);
    await postPlanNote(service, note);
  } finally {
    await db.close();
  }
}
