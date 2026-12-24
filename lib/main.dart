import 'core/buddy/buddy_follow_ups.dart';
import 'core/buddy/plan_alert_actions.dart';
import 'core/buddy/plan_alerts.dart';
import 'core/notifications/medicine_actions.dart';
import 'core/actions/open_apps.dart';
import 'core/actions/thing_action.dart';
import 'core/contacts/phone_contacts.dart';
import 'dart:async';

import 'core/backup/backup_service.dart';
import 'core/backup/backup_providers.dart';
import 'core/medicine/homeopathy_seed.dart';
import 'core/services/plan_collection_service.dart';
import 'core/notifications/alarm_lifecycle.dart';
import 'core/notifications/reminder_alarm_bridge.dart';
import 'core/providers/database_provider.dart';
import 'core/notifications/reminder_alert_sync.dart';
import 'core/ai/riya_alert_effects.dart';
import 'core/database/app_database.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'core/cloud/cloud_gateway.dart';
import 'core/cloud/cloud_providers.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app.dart';
import 'app/app_navigation.dart';
import 'core/services/share_intake.dart';
import 'app/router.dart';
import 'core/notifications/notification_service.dart';
import 'core/notifications/reminder_button.dart';
import 'core/notifications/water_alerts.dart';
import 'core/providers/settings_provider.dart';
import 'core/providers/time_tracking_provider.dart';
import 'core/promises/promise_providers.dart';
import 'core/promises/promise_service.dart';
import 'core/travel/here_locator.dart';
import 'core/travel/travel_providers.dart';
import 'core/travel/travel_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  final prefs = await SharedPreferences.getInstance();
  // A restore chosen last session is moved in before the database opens.
  final restoring = prefs.getBool(BackupService.pendingRestoreKey) ?? false;
  try {
    await BackupService.applyPendingRestore(prefs);
  } catch (e) {
    debugPrint('Restore could not be applied: $e');
  }
  // Old plans move into collections once (and again after a restore,
  // which may bring old plans back), not on every launch: it opened a
  // second database connection and checked every plan before the first
  // frame.
  const legacyDone = 'ascent_plan_legacy_import_v1';
  if (restoring) await prefs.remove(legacyDone);
  if (!(prefs.getBool(legacyDone) ?? false)) {
    final bootstrapDb = AppDatabase();
    try {
      await PlanCollectionService(bootstrapDb).importLegacy();
      await prefs.setBool(legacyDone, true);
    } finally {
      await bootstrapDb.close();
    }
  }
  await touchLastOpened(prefs);

  // Online features (docs/PRODUCT.md §7) exist only when a Supabase project is
  // configured at build time; otherwise the app is fully offline.
  CloudGateway cloud = const OfflineCloudGateway();
  const cloudConfig = CloudConfig.fromEnvironment;
  if (cloudConfig.isConfigured) {
    try {
      await Supabase.initialize(
        url: cloudConfig.url,
        publishableKey: cloudConfig.anonKey,
      );
      cloud = SupabaseCloudGateway(Supabase.instance.client);
    } catch (e) {
      debugPrint('Cloud unavailable, staying offline: $e');
    }
  }

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      cloudGatewayProvider.overrideWithValue(cloud),
    ],
  );

  // One-time pre-feed of Arun's 4 homeopathy medicines (24 Dec 2026).
  unawaited(() async {
    try {
      await HomeopathySeed.runOnce(
        db: container.read(databaseProvider),
        medicines: container.read(medicineServiceProvider),
        prefs: prefs,
      );
    } catch (e) {
      debugPrint('Homeopathy pre-feed skipped: $e');
    }
  }());

  // Daily automatic backup, after start-up so it never slows the first frame.
  Future<void>.delayed(const Duration(seconds: 20), () async {
    try {
      await container.read(backupServiceProvider).runAutoIfDue();
    } catch (e) {
      debugPrint('Automatic backup skipped: $e');
    }
  });

  NotificationService.setNotificationNavigateHandler((route) {
    final destination = NotificationService.destinationForPayload(route);
    final currentUri = ascentRouter.routerDelegate.currentConfiguration.uri
        .toString();
    // Empty until the first screen is up (a share that started the app).
    if (currentUri.isEmpty ||
        currentUri == '/' ||
        currentUri == '/onboarding' ||
        currentUri == '/login') {
      NotificationService.deferDestination(destination);
      return;
    }
    if (currentUri != destination) {
      // Tab roots (Home, Things, Assistant, Mind, You) open as their tab;
      // anything else opens over Home so back returns there.
      if (AscentTabs.indexOf(destination) == null) {
        ascentRouter.go(AscentTabs.home);
        ascentRouter.push(destination);
      } else {
        ascentRouter.go(destination);
      }
    }
  });

  // Tickets shared from another app go to Travel, other text to Mindspace.
  // It opens through the same path as a notification tap, which waits for splash.
  unawaited(
    ShareIntake.start(
      container: () => container,
      open: (location) =>
          NotificationService.onNotificationNavigate?.call(location),
    ),
  );

  NotificationService.setNotificationActionHandler((actionId, payload) {
    final effectivePayload = payload?.isNotEmpty == true ? payload : null;
    if (actionId.startsWith('open_task:')) {
      final taskId = int.tryParse(actionId.substring(10));
      if (taskId != null) {
        final db = container.read(databaseProvider);
        unawaited(() async {
          final task = await db.taskDao.getTaskById(taskId);
          final action = task == null
              ? null
              : thingActionFor(task.title, notes: task.notes);
          if (task == null || action == null) return;
          final saved = await db.taskDao.contactFor(taskId);
          final done = await openThing(
            container.read(openAppsProvider),
            container.read(phoneContactsProvider),
            action,
            title: task.title,
            who: saved == null ? null : (name: saved.name, phone: saved.phone),
          );
          // Couldn't open it: show the to-do instead.
          if (!done) {
            NotificationService.onNotificationNavigate?.call(
              '/things?focus=$taskId',
            );
          }
        }());
      }
      return;
    }
    if (actionId.startsWith('call_task:')) {
      final taskId = int.tryParse(actionId.substring(10));
      if (taskId != null) {
        final db = container.read(databaseProvider);
        unawaited(() async {
          final who = await db.taskDao.contactFor(taskId);
          if (who != null) await const PhoneContacts().call(who.phone);
        }());
      }
      return;
    }
    void later(Map<String, String> about) => NotificationService
        .onNotificationNavigate
        ?.call(remindLaterRoute(about: about));
    if (reminderDoneId(actionId) case final int id) {
      final db = container.read(databaseProvider);
      unawaited(
        finishReminder(db, id, sync: (id) => syncReminderOnDevice(db, id)),
      );
      return;
    }
    if (actionId.startsWith(reminderLaterAction)) {
      later({'reminder': actionId.substring(reminderLaterAction.length)});
      return;
    }
    if (actionId == NotificationService.actionMedicineLater) {
      final ids = doseIdsIn(effectivePayload);
      if (ids.isNotEmpty) later({'logIds': ids.join(',')});
      return;
    }
    if ({'home_done', 'home_later'}.contains(actionId) &&
        effectivePayload != null &&
        RegExp(
          r'^/home\?checkin=\d+&at=\d+(?:&occ=[a-zA-Z0-9_:.\-]+)?$',
        ).hasMatch(effectivePayload)) {
      if (actionId == 'home_later') {
        later(Uri.parse(effectivePayload).queryParameters);
      } else {
        NotificationService.onNotificationNavigate?.call(
          '$effectivePayload&answer=done',
        );
      }
      return;
    }
    if (actionId == planActionTomorrow) {
      NotificationService.onNotificationNavigate?.call(planTomorrowRoute);
      return;
    }
    if (isPlanAction(actionId)) {
      final db = container.read(databaseProvider);
      unawaited(() async {
        final note = await applyPlanAction(db, actionId, effectivePayload);
        // The heads-ups re-arm on their own when the to-dos move.
        if (note != null) {
          await postPlanNote(NotificationService.instance, note);
        }
      }());
      return;
    }
    if ((actionId == 'buddy_done' || actionId == 'buddy_later') &&
        effectivePayload != null) {
      final id = Uri.tryParse(effectivePayload)?.queryParameters['followUp'];
      if (id != null) {
        final db = container.read(databaseProvider);
        final done = actionId == 'buddy_done';
        unawaited(
          BuddyFollowUps(db).answer(
            id,
            done ? FollowUpStatus.done : FollowUpStatus.notYet,
            // "Not yet" asks again in two hours.
            askAgainAt: done
                ? null
                : DateTime.now().add(const Duration(hours: 2)),
          ),
        );
      }
      return;
    }
    if (actionId == 'things_review') {
      NotificationService.onNotificationNavigate?.call('/review');
      return;
    }
    if (actionId == NotificationService.actionPromiseKept ||
        actionId == NotificationService.actionPromiseMissed) {
      final id = NotificationService.promiseIdFromPayload(effectivePayload);
      if (id != null) {
        final kept = actionId == NotificationService.actionPromiseKept;
        unawaited(() async {
          try {
            final promises = container.read(promiseServiceProvider);
            await promises.checkIn(id, kept ? 'kept' : 'missed');
            await promises.syncNudge(id);
          } catch (_) {
            // Already answered or gone: open it so the user can see why.
            NotificationService.onNotificationNavigate?.call('/promises');
          }
        }());
      }
      return;
    }
    if (actionId == 'water_250') {
      final db = container.read(databaseProvider);
      unawaited(() async {
        await db.waterDao.addWater(250);
        await WaterAlertSync(db).sync();
      }());
      return;
    }
    if (actionId == 'water_500') {
      final db = container.read(databaseProvider);
      unawaited(() async {
        await db.waterDao.addWater(500);
        await WaterAlertSync(db).sync();
      }());
      return;
    }
    if (isMedicineAction(actionId)) {
      unawaited(
        applyMedicineAction(
          container.read(databaseProvider),
          actionId,
          effectivePayload,
        ),
      );
      return;
    }
    if (effectivePayload == '/focus') {
      () async {
        final dao = container.read(timeSessionDaoProvider);
        final active = await dao.getActiveFocusSession();
        if (active == null) return;
        if (actionId == NotificationService.actionPause) {
          await dao.pauseSession(active.id);
        } else if (actionId == NotificationService.actionResume) {
          await dao.resumeSession(active.id);
        } else if (actionId == NotificationService.actionDone) {
          await dao.completeSession(active.id);
          NotificationService.instance.cancelOngoingFocusNotification();
        }
      }();
    } else {
      final focusState = container.read(timeTrackingProvider);
      if (focusState.isRunning) {
        if (actionId == NotificationService.actionPause) {
          container.read(timeTrackingProvider.notifier).pauseSession();
        }
      } else if (focusState.isPaused) {
        if (actionId == NotificationService.actionResume) {
          container.read(timeTrackingProvider.notifier).resumeSession();
        }
      }
    }
  });

  // Edge-to-edge display (enforced by Android 15+; set explicitly for all versions)
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Lock to portrait orientation only (job-prep app, not a media player)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(
    UncontrolledProviderScope(
      key: UniqueKey(),
      container: container,
      child: const AscentApp(),
    ),
  );
  // Draw the workspace before reconciling platform alarms. Restore recovery
  // and legacy imports above remain prerequisites for reading user records.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_reconcileStartupAlerts(container.read(databaseProvider), prefs));
  });
  AlarmLifecycle(
    () => container.read(databaseProvider),
    () => rootNavigatorKey.currentContext,
  ).start();
}

Future<void> _reconcileStartupAlerts(
  AppDatabase db,
  SharedPreferences prefs,
) async {
  try {
    await PlanCollectionService(db).reconcileLocalSchedules();

    if (!(prefs.getBool('ascent_restore_alert_sync_v1') ?? false)) {
      try {
        await ReminderAlarmBridge.reconcile(db);
      } catch (e) {
        debugPrint('ReminderAlarmBridge reconcile skipped or failed: $e');
      }
    }

    await NotificationService.instance.initialize();

    if (prefs.getBool('ascent_restore_alert_sync_v1') ?? false) {
      try {
        await finishRestoredAlerts(db, prefs);
      } catch (e) {
        debugPrint('finishRestoredAlerts failed: $e');
      }
    }

    try {
      await RiyaAlertEffects.device(db).syncPending();
      // Alerts set by older versions move to the new channels, once.
      final moved = prefs.getBool('ascent_notification_channels_v2') ?? false;
      final result = await ReminderAlertSync.device(
        db,
      ).sync(onlyPending: moved);
      if (result.complete) {
        await prefs.setBool('ascent_notification_channels_v2', true);
      }
    } catch (e) {
      // Pending rows remain durable for retry when alerts become available.
      debugPrint('Alert sync skipped/deferred: $e');
    }
    try {
      // Promise nudges are one-shot; plan the next one for each promise.
      await PromiseService(
        db,
        nudger: const DevicePromiseNudger(),
      ).syncAllNudges();
    } catch (e) {
      debugPrint('Promise nudges deferred: $e');
    }
    try {
      // Visits saved offline get their place names once online.
      await nameOfflineVisits(TravelService(db), const DeviceHereLocator());
    } catch (e) {
      debugPrint('Visit naming deferred: $e');
    }
  } catch (e) {
    debugPrint('Startup maintenance deferred: $e');
  }
}
