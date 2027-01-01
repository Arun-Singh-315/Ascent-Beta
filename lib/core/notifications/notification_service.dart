import 'dart:async';
import '../../app/app_navigation.dart';
import 'dart:isolate';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../buddy/plan_alert_actions.dart';
import 'medicine_actions.dart';
import 'water_alerts.dart';
import 'notification_channels.dart';
import 'notification_copy.dart';
import 'notification_policy.dart';
import 'notification_presentation.dart';
import 'reminder_button.dart';
import 'reminder_alarm_bridge.dart';
import 'schedule_memo.dart';
import '../../app/theme/calm_blue_palette.dart';

/// A notification button tapped while Ascent is not in front (Android runs
/// this in a background isolate). The running app does it when there is
/// one, without opening; otherwise it is done right here.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(
  NotificationResponse notificationResponse,
) async {
  if (await NotificationService.handToApp(notificationResponse)) return;
  if (isPlanAction(notificationResponse.actionId ?? '')) {
    // Ascent is closed: move the plan right here.
    applyPlanActionWhileClosed(
      notificationResponse.actionId!,
      notificationResponse.payload,
    );
  } else if (notificationResponse.actionId == 'water_250' ||
      notificationResponse.actionId == 'water_500') {
    // Ascent is closed: log the water right here.
    logWaterWhileClosed(notificationResponse.actionId!);
  } else if (reminderDoneId(notificationResponse.actionId ?? '')
      case final int id) {
    // Ascent is closed: finish the reminder right here.
    finishReminderWhileClosed(id);
  } else if (isMedicineAction(notificationResponse.actionId ?? '')) {
    // Ascent is closed: answer the dose right here.
    applyMedicineActionWhileClosed(
      notificationResponse.actionId!,
      notificationResponse.payload,
    );
  } else {
    // If main isolate is unavailable (e.g. app terminated), handle via service instance
    NotificationService.instance.handleNotificationResponse(
      notificationResponse,
    );
  }
}

/// Notification Service for Ascent.
/// Every alert goes out on one of the [NotifyChannel]s, laid out the same way
/// and silent in quiet hours unless it is a medicine or an alarm.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  /// What this run last scheduled or cancelled, so a resync that changes
  /// nothing makes no calls to Android (see [ScheduleMemo]).
  final _memo = ScheduleMemo();

  /// Forget [ScheduleMemo]: the next resync checks every alert again. Call
  /// on resume, when a notification button may have acted in the
  /// background.
  void forgetScheduled() => _memo.clear();

  static final _batchZone = Object();

  /// Runs a resync as one batch: cancels wait until it ends and are
  /// dropped for alerts it sets again, so an unchanged alert is left alone.
  Future<T> batch<T>(Future<T> Function() body) async {
    _memo.beginBatch();
    try {
      // Only this resync's own cancels wait (the zone follows its awaits);
      // a cancel from anywhere else, like a tapped "Taken", goes at once.
      return await runZoned(body, zoneValues: {_batchZone: true});
    } finally {
      for (final id in _memo.endBatch()) {
        await cancel(id);
      }
    }
  }

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  static const actionPromiseKept = 'promise_kept';
  static const actionPromiseMissed = 'promise_missed';

  /// `/promises?promise=ID` so a tap opens it and an action can answer it.
  static String promiseCheckInPayload(String? promiseId) => promiseId == null
      ? '/promises'
      : '/promises?promise=${Uri.encodeQueryComponent(promiseId)}';

  /// The promise a check-in payload is about, or null.
  static String? promiseIdFromPayload(String? payload) {
    if (payload == null) return null;
    final uri = Uri.tryParse(payload);
    if (uri == null || uri.path != '/promises') return null;
    final id = uri.queryParameters['promise'];
    return id == null || id.isEmpty ? null : id;
  }

  static const _groupChannel = MethodChannel('ascent/notification-groups');

  Future<void> _updateGroup(
    String method, [
    Map<String, Object>? arguments,
  ]) async {
    try {
      await _groupChannel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      /* Desktop and iOS use platform grouping. */
    } on PlatformException catch (error) {
      debugPrint('Notification grouping deferred: ${error.code}');
    }
  }

  // Older versions paired each reminder with a second nudge at this offset;
  // cancelling one still clears it.
  static const int followUpIdOffset = 500000;
  static const actionMedicineTaken = 'medicine_taken';

  /// Opens "10 min or 1 hour" ([remindLaterRoute]).
  static const actionMedicineLater = 'medicine_later';

  static const String channelOngoingSessionId = 'ascent_ongoing_session';
  static const String channelOngoingSessionName = 'Ongoing Timers & Sessions';
  static const int ongoingLectureNotificationId = 888800;
  static const int ongoingSessionNotificationId = 888804;
  static const int ongoingWalkNotificationId = 888801;
  static const int ongoingChaiBreakNotificationId = 888802;
  static const int ongoingFocusNotificationId = 888803;
  static const String remindersDestination = '/reminders';

  /// Keep notification payloads within destinations registered by the app.
  /// Maps incoming notification payloads to valid application routes.
  /// Preserves query parameters while falling back to /home for invalid routes.
  static String destinationForPayload(String? payload) {
    if (payload == null || payload.trim().isEmpty) return '/home';
    var trimmed = payload.trim();
    var uri = Uri.tryParse(trimmed);
    if (uri == null) return '/home';

    // Handle ascent:// custom schemes, e.g. ascent://open/things?focus=10 or ascent://things?focus=10
    if (uri.scheme == 'ascent') {
      String resolvedPath;
      if (uri.host == 'open') {
        resolvedPath = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
      } else if (uri.host.isNotEmpty) {
        resolvedPath = '/${uri.host}${uri.path}';
      } else {
        resolvedPath = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
      }
      final querySuffix = uri.hasQuery ? '?${uri.query}' : '';
      trimmed = '$resolvedPath$querySuffix';
      uri = Uri.tryParse(trimmed);
      if (uri == null) return '/home';
    }

    if (uri.hasScheme || !uri.path.startsWith('/')) {
      return '/home';
    }

    // Links to the retired task board open Things at the same item.
    trimmed = currentLocation(trimmed);
    uri = Uri.parse(trimmed);

    // A plan's heads-up or recap opens that plan, at the step it is about.
    if (uri.queryParameters['plan'] case final String plan
        when plan.isNotEmpty) {
      final step = uri.queryParameters['focus'];
      return Uri(
        path: '/your-plans/plan',
        queryParameters: {'id': plan, 'focus': ?step},
      ).toString();
    }

    if (uri.queryParameters.containsKey('checkin')) {
      final checkinVal = uri.queryParameters['checkin'];
      if (checkinVal == null || int.tryParse(checkinVal) == null) {
        return '/home';
      }
    }

    // Only parameters the app actually reads may pass through; anything
    // else (from a tampered or stale payload) sends the user Home.
    const allowedParams = {
      'answer',
      'applicationId',
      'at',
      'booking',
      'checkin',
      'date',
      'entity',
      'focus',
      'followUp',
      'id',
      'key',
      'logId',
      'logIds',
      'mode',
      'module',
      'occ',
      'promise',
      'prompt',
      'reminder',
      'scope',
      'session',
      'share',
      'tab',
      'thought',
      'trip',
      'view',
    };
    if (uri.queryParameters.keys.any((k) => !allowedParams.contains(k))) {
      return '/home';
    }

    final path = uri.path;

    // Only screens that exist. Payloads for retired features (Learning,
    // Walk, Momentum and the old career tools) open Home instead.
    const baseDestinations = {
      '/home',
      '/things',
      '/your-plans',
      '/your-plans/plan',
      '/reminders',
      remindLaterPath,
      '/calendar',
      '/plans',
      '/promises',
      '/thought-wall',
      '/ai-assistant',
      '/you',
      '/more',
      '/focus',
      '/medicine',
      '/hydration',
      '/nourish',
      '/money',
      '/vault',
      '/travel',
      '/travel/new',
      '/travel/trip',
      '/travel/bookings',
      '/travel/booking',
      '/travel/docs',
      '/travel/checklist',
      '/travel/plan',
      '/travel/bills',
      '/travel/scan',
      '/travel/recap',
      '/history',
      '/settings',
      '/backup',
      '/review',
      '/health',
      '/buddy',
      '/morning-checkin',
      '/add-activity',
    };

    if (baseDestinations.contains(path)) {
      return trimmed;
    }

    return '/home';
  }

  // Interactive Notification Actions
  static const String actionPause = 'action_pause';
  static const String actionResume = 'action_resume';
  static const String actionRewind = 'action_rewind';
  static const String actionForward = 'action_forward';
  static const String actionDone = 'action_done';
  static const String isolatePortName = 'ascent_notification_actions_port';
  static ReceivePort? _actionReceivePort;

  static const liveSessionChannel = MethodChannel('ascent/live-sessions');
  static String? _pendingRoute;
  static void deferDestination(String route) =>
      _pendingRoute = destinationForPayload(route);
  static String? consumePendingDestination() {
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }

  static String? _pendingActionId;
  static String? _pendingActionPayload;
  static void Function(String route)? onNotificationNavigate;
  static void Function(String actionId, String? payload)? onNotificationAction;

  static void setNotificationNavigateHandler(
    void Function(String route) handler,
  ) {
    onNotificationNavigate = handler;
    if (_pendingRoute != null) {
      final route = _pendingRoute!;
      _pendingRoute = null;
      handler(route);
    }
  }

  static void setNotificationActionHandler(
    void Function(String actionId, String? payload) handler,
  ) {
    onNotificationAction = handler;
    _listenForActions();
    if (_pendingActionId != null) {
      final actionId = _pendingActionId!;
      final payload = _pendingActionPayload;
      _pendingActionId = null;
      _pendingActionPayload = null;
      handler(actionId, payload);
    }
  }

  /// How long the app may take to say it has a tapped button.
  static const _handOver = Duration(seconds: 2);

  /// Takes button taps from [notificationTapBackground]. Only the app
  /// itself does: a background isolate has no handler to run them.
  static void _listenForActions() {
    if (_actionReceivePort != null) return;
    final port = _actionReceivePort = ReceivePort();
    IsolateNameServer.removePortNameMapping(isolatePortName);
    IsolateNameServer.registerPortWithName(port.sendPort, isolatePortName);
    port.listen((message) {
      if (message case {
        'actionId': final String actionId,
        'payload': final String? payload,
        'reply': final SendPort reply,
        'until': final int until,
      }) {
        // Too late: it is being done in the background.
        if (DateTime.now().millisecondsSinceEpoch > until) return;
        reply.send(true);
        onNotificationAction?.call(actionId, payload);
      }
    });
  }

  /// Gives a tapped button to the running app. False when there is none, or
  /// it is gone and only its name is left (Ascent swiped from recents).
  static Future<bool> handToApp(NotificationResponse response) async {
    final app = IsolateNameServer.lookupPortByName(isolatePortName);
    final actionId = response.actionId;
    if (app == null || actionId == null || actionId.isEmpty) return false;
    final reply = ReceivePort();
    try {
      app.send({
        'actionId': actionId,
        'payload': response.payload,
        'reply': reply.sendPort,
        // Earlier than the wait ends, so a tap is never done twice.
        'until': DateTime.now().add(_handOver * 0.75).millisecondsSinceEpoch,
      });
      await reply.first.timeout(_handOver);
      return true;
    } on TimeoutException {
      if (IsolateNameServer.lookupPortByName(isolatePortName) == app) {
        IsolateNameServer.removePortNameMapping(isolatePortName);
      }
      return false;
    } finally {
      reply.close();
    }
  }

  void handleNotificationResponse(NotificationResponse response) {
    if (response.actionId != null && response.actionId!.isNotEmpty) {
      if (onNotificationAction != null) {
        onNotificationAction!(response.actionId!, response.payload);
      } else {
        _pendingActionId = response.actionId;
        _pendingActionPayload = response.payload;
      }
    } else if (response.payload != null && response.payload!.isNotEmpty) {
      if (onNotificationNavigate != null) {
        onNotificationNavigate!(response.payload!);
      } else {
        _pendingRoute = response.payload;
      }
    }
  }

  /// Refresh the IANA zone from the OS; no location permission is needed.
  /// Unsupported platforms can still schedule absolute one-off instants.
  static Future<bool> refreshLocalTimeZone() async {
    try {
      final name = await const MethodChannel(
        'ascent/device-timezone',
      ).invokeMethod<String>('getTimeZone');
      if (name == null) return false;
      tz.setLocalLocation(tz.getLocation(name));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      liveSessionChannel.setMethodCallHandler((call) async {
        if (call.method == 'action' || call.method == 'open') {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final action = args['action'] as String?;
          if (action != null) {
            handleNotificationResponse(
              NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotificationAction,
                actionId: action,
                payload: args['route'],
              ),
            );
          }
          if (call.method == 'open') {
            handleNotificationResponse(
              NotificationResponse(
                notificationResponseType:
                    NotificationResponseType.selectedNotification,
                payload: args['route'],
              ),
            );
          }
        }
      });
    } catch (_) {
      /* No binary messenger in database-only tests. */
    }
    try {
      final args = await liveSessionChannel.invokeMapMethod<String, dynamic>(
        'consumeIntent',
      );
      if (args?['route'] != null) {
        final action = args?['action'] as String?;
        if (action != null) {
          handleNotificationResponse(
            NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotificationAction,
              actionId: action,
              payload: args!['route'],
            ),
          );
        }
        deferDestination(args!['route']);
      }
    } catch (_) {
      /* Native launch metadata is unavailable outside Android. */
    }

    // Initialize timezones
    try {
      tz.initializeTimeZones();
      await refreshLocalTimeZone();
    } catch (e) {
      debugPrint('Error initializing timezone: $e');
    }

    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_launcher_foreground',
    );
    final darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      notificationCategories: [
        DarwinNotificationCategory(
          'home_checkin',
          actions: [
            DarwinNotificationAction.plain(
              'home_done',
              'Done',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'home_later',
              'Later',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );
    const linuxSettings = LinuxInitializationSettings(
      defaultActionName: 'Open Ascent',
    );

    final initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: linuxSettings,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          handleNotificationResponse(response);
        },
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );

      // Create Android Notification Channels
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        for (final g in NotifyGroup.values) {
          await androidImpl.createNotificationChannelGroup(
            AndroidNotificationChannelGroup(g.key, g.label),
          );
        }
        for (final c in NotifyChannel.values) {
          await androidImpl.createNotificationChannel(c.android);
        }
        // Their alerts are set again on the new channels at this start.
        for (final id in retiredNotifyChannels) {
          await androidImpl.deleteNotificationChannel(channelId: id);
        }
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            channelOngoingSessionId,
            channelOngoingSessionName,
            description:
                'Ongoing background lecture playback and active focus session timers',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
            showBadge: false,
          ),
        );
      }
      _isInitialized = true;

      // Check if application was launched from a notification tap (cold start)
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails != null &&
          launchDetails.didNotificationLaunchApp &&
          launchDetails.notificationResponse != null) {
        handleNotificationResponse(launchDetails.notificationResponse!);
      }
    } catch (e) {
      debugPrint('NotificationService initialization failed: $e');
    }
  }

  /// Checks if notifications are currently permitted by the OS.
  Future<bool> areNotificationsEnabled() async {
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        final enabled = await androidImpl.areNotificationsEnabled();
        return enabled ?? false;
      }
    } catch (e) {
      debugPrint('Error checking notifications enabled: $e');
    }
    return true;
  }

  /// Requests exact alarms access on Android 12+.
  Future<bool> requestExactAlarmsPermission() async {
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        await androidImpl.requestExactAlarmsPermission();
        return true;
      }
    } catch (e) {
      debugPrint('Error requesting exact alarm permission: $e');
    }
    return false;
  }

  /// Request permissions on Android 13+ (POST_NOTIFICATIONS) and iOS.
  Future<bool> requestPermissions() async {
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        final granted = await androidImpl.requestNotificationsPermission();
        try {
          await androidImpl.requestExactAlarmsPermission();
        } catch (_) {}
        return granted ?? false;
      }
      final iosImpl = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (iosImpl != null) {
        final granted = await iosImpl.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
    } catch (e) {
      debugPrint('Error requesting notification permissions: $e');
    }
    return true;
  }

  /// The channel [wanted] becomes at [at]: in quiet hours only medicine
  /// rings, so everything else arrives silently.
  Future<NotifyChannel> _channelAt(NotifyChannel wanted, DateTime at) async {
    if (wanted == NotifyChannel.care || wanted.silent) return wanted;
    try {
      final quiet = QuietHours.read(await SharedPreferences.getInstance());
      return quiet.covers(at) ? NotifyChannel.brief : wanted;
    } catch (_) {
      return wanted;
    }
  }

  /// One look for every alert: the area's picture, steel blue, its lines as
  /// a list, stacked with the rest of [group].
  NotificationDetails _details(
    NotifyChannel channel,
    NotificationCopy copy, {
    required NotifyGroup group,
    List<AndroidNotificationAction>? actions,
    String? darwinCategory,
  }) {
    assert((actions?.length ?? 0) <= 2);
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.label,
        channelDescription: channel.about,
        importance: channel.importance,
        priority: switch (channel.importance) {
          Importance.high => Priority.high,
          Importance.low => Priority.low,
          _ => Priority.defaultPriority,
        },
        playSound: !channel.silent,
        enableVibration: !channel.silent,
        icon: '@drawable/ic_notification_ascent',
        largeIcon: DrawableResourceAndroidBitmap(group.glyph),
        color: CalmBluePalette.action,
        subText: copy.summary,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.private,
        groupKey: group.key,
        groupAlertBehavior: GroupAlertBehavior.children,
        onlyAlertOnce: true,
        actions: actions,
        styleInformation: notificationStyleFor(
          title: copy.title,
          body: copy.body,
        ),
      ),
      iOS: DarwinNotificationDetails(
        threadIdentifier: group.key,
        categoryIdentifier: darwinCategory,
        presentSound: !channel.silent,
        interruptionLevel: channel == NotifyChannel.care
            ? InterruptionLevel.timeSensitive
            : channel.silent
            ? InterruptionLevel.passive
            : InterruptionLevel.active,
      ),
    );
  }

  /// Hands one alert to Android: to the minute when [exact] (and allowed),
  /// else about then. Its stack's summary is refreshed just after.
  Future<bool> _put({
    required int id,
    required DateTime at,
    required NotifyChannel channel,
    required NotificationCopy copy,
    required String payload,
    List<AndroidNotificationAction>? actions,
    String? darwinCategory,
    bool exact = false,
  }) async {
    final when = tz.TZDateTime.from(at, tz.local);
    final details = _details(
      await _channelAt(channel, at),
      copy,
      group: channel.group,
      actions: actions,
      darwinCategory: darwinCategory,
    );
    Future<void> set(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id: id,
      title: copy.title,
      body: copy.body,
      scheduledDate: when,
      notificationDetails: details,
      androidScheduleMode: mode,
      payload: payload,
    );
    try {
      await set(
        exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('Alert $id could not be set: $e');
      if (!exact) return false;
      try {
        await set(AndroidScheduleMode.inexactAllowWhileIdle);
      } catch (e) {
        debugPrint('Alert $id could not be set at all: $e');
        return false;
      }
    }
    await _updateGroup('schedule', {
      'id': id,
      'at': when.millisecondsSinceEpoch + 1500,
    });
    return true;
  }

  /// A time that slipped by while saving becomes ten seconds from now; one
  /// longer ago is null.
  DateTime? _soon(DateTime at) {
    final now = DateTime.now();
    if (!at.isBefore(now)) return at;
    return now.difference(at).inSeconds < 45
        ? now.add(const Duration(seconds: 10))
        : null;
  }

  /// Sets one alert, unless the very same one is already set.
  Future<bool> scheduleNotice({
    required int id,
    required DateTime at,
    required NotificationCopy copy,
    required NotifyChannel channel,
    required String payload,
    List<AndroidNotificationAction>? actions,
    bool exact = false,
  }) async {
    if (!_isInitialized) await initialize();
    if (!at.isAfter(DateTime.now())) return false;
    final signature = [
      at.toIso8601String(),
      copy.title,
      copy.body,
      copy.summary,
      payload,
      (await _channelAt(channel, at)).id,
      for (final a in actions ?? const <AndroidNotificationAction>[]) a.id,
    ].join('\u0000');
    _memo.filling(id);
    if (!_memo.needsSchedule(id, signature)) return true;
    await refreshLocalTimeZone();
    if (!await areNotificationsEnabled()) return false;
    _memo.forget(id);
    final set = await _put(
      id: id,
      at: at,
      channel: channel,
      copy: copy,
      payload: payload,
      actions: actions,
      exact: exact,
    );
    if (set) _memo.scheduled(id, signature);
    return set;
  }

  /// Today's check-in for one promise, answered from the shade.
  Future<bool> schedulePromiseCheckIn({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    String? promiseId,
  }) => scheduleNotice(
    id: id,
    at: scheduledAt,
    copy: notificationCopyFor(NotifyKind.promise, [
      NotifyItem(title, note: body),
    ]),
    channel: NotifyChannel.steps,
    payload: promiseCheckInPayload(promiseId),
    actions: promiseId == null
        ? null
        : const [
            AndroidNotificationAction(
              actionPromiseKept,
              'Kept it',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              actionPromiseMissed,
              'Not today',
              showsUserInterface: true,
            ),
          ],
  );

  Future<bool> scheduleReminderNotificationChecked({
    required int id,
    required String title,
    required DateTime scheduledAt,
    bool alarmEnabled = false,
    String destination = remindersDestination,
    bool checkIn = false,

    /// A to-do's one-tap action as a button ("Call Mom", "Watch").
    ({String id, String label})? call,
  }) async {
    _memo.forget(id);
    if (!_isInitialized) await initialize();
    await refreshLocalTimeZone();
    final at = _soon(scheduledAt);
    if (at == null) return false;

    if (alarmEnabled) {
      // Changing modes replaces the old delivery path, including legacy nudges.
      try {
        await _plugin.cancel(id: id);
        await _plugin.cancel(id: id + followUpIdOffset);
      } catch (_) {
        return false;
      }
      try {
        return await ReminderAlarmBridge.schedule(id: id, title: title, at: at);
      } catch (_) {
        return false;
      }
    }
    await ReminderAlarmBridge.cancel(id);
    try {
      await _plugin.cancel(id: id + followUpIdOffset);
    } catch (_) {
      return false;
    }
    if (!await areNotificationsEnabled()) return false;
    // A planned activity is answered on its own card, which asks first.
    final activity = destination.startsWith('/home?session=');
    return _put(
      id: id,
      at: at,
      copy: notificationCopyFor(
        checkIn ? NotifyKind.checkIn : NotifyKind.reminder,
        [NotifyItem(title, at: at)],
      ),
      channel: isMoneyTitle(title) ? NotifyChannel.money : NotifyChannel.plan,
      payload: destination,
      exact: true,
      darwinCategory: checkIn ? 'home_checkin' : null,
      actions: checkIn
          ? const [
              AndroidNotificationAction(
                'home_done',
                'Done',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'home_later',
                'Later',
                showsUserInterface: true,
              ),
            ]
          : activity
          ? null
          : [
              if (call != null)
                AndroidNotificationAction(
                  call.id,
                  call.label,
                  showsUserInterface: true,
                )
              else
                AndroidNotificationAction('$reminderDoneAction$id', 'Done'),
              AndroidNotificationAction(
                '$reminderLaterAction$id',
                'Later',
                showsUserInterface: true,
              ),
            ],
    );
  }

  /// One alert for doses due together ([logIds]), answered together.
  Future<bool> scheduleMedicineReminderChecked({
    required int id,
    required NotificationCopy copy,
    required DateTime scheduledAt,
    List<int> logIds = const [],
  }) async {
    _memo.forget(id);
    if (!_isInitialized) await initialize();
    if (!await areNotificationsEnabled()) return false;
    await refreshLocalTimeZone();
    final at = _soon(scheduledAt);
    if (at == null) return false;
    return _put(
      id: id,
      at: at,
      copy: copy,
      channel: NotifyChannel.care,
      payload: logIds.isEmpty
          ? '/medicine'
          : logIds.length == 1
          ? '/medicine?logId=${logIds.single}'
          : '/medicine?logIds=${logIds.join(',')}&logId=${logIds.first}',
      exact: true,
      actions: logIds.isEmpty
          ? null
          : [
              AndroidNotificationAction(
                actionMedicineTaken,
                logIds.length > 1 ? 'All taken' : 'Taken',
              ),
              const AndroidNotificationAction(
                actionMedicineLater,
                'Later',
                showsUserInterface: true,
              ),
            ],
    );
  }

  /// Cancels a notification by id and also clears the old follow-up paired with it.
  Future<void> cancel(int id) async {
    // In a resync, wait: it may set this id again.
    if (Zone.current[_batchZone] == true && _memo.defer(id)) return;
    // Already gone in this run: three calls to Android saved.
    if (!_memo.needsCancel(id)) return;
    await ReminderAlarmBridge.cancel(id);
    try {
      await _plugin.cancel(id: id);
      await _plugin.cancel(id: id + followUpIdOffset);
      await _updateGroup('cancel', {'id': id});
      _memo.cancelled(id);
    } catch (e) {
      debugPrint('Failed to cancel notification: $e');
    }
  }

  /// Ids of every alert still waiting to fire.
  Future<Set<int>> pendingIds() async {
    if (!_isInitialized) await initialize();
    try {
      final list = await _plugin.pendingNotificationRequests();
      return {for (final r in list) r.id};
    } catch (_) {
      return const {};
    }
  }

  Future<bool> cancelChecked(int id) async {
    _memo.forget(id);
    try {
      await ReminderAlarmBridge.cancel(id);
      await _plugin.cancel(id: id);
      await _plugin.cancel(id: id + followUpIdOffset);
      await _updateGroup('cancel', {'id': id});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Cancels all notifications.
  Future<void> cancelAll() async {
    await cancelAllChecked();
  }

  Future<bool> cancelAllChecked() async {
    _memo.clear();
    try {
      await ReminderAlarmBridge.cancelAll();
      for (final route in ['/focus', '/learning']) {
        try {
          await liveSessionChannel.invokeMethod('cancel', {'route': route});
        } on MissingPluginException {
          /* No native session service on this platform. */
        }
      }
      await _plugin.cancelAll();
      await _updateGroup('clear');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Shows or updates an ongoing notification for background lectures or active focus sessions.
  Future<void> showOngoingSessionNotification({
    required String title,
    required String body,
    String? subText,
    int? elapsedSeconds,
    bool isPaused = false,
    String payload = '/focus',
    int? totalSeconds,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      final native = await liveSessionChannel.invokeMethod<bool>('update', {
        'route': payload,
        'title': title,
        'body': body,
        'elapsed': elapsedSeconds ?? 0,
        'paused': isPaused,
        'total': totalSeconds ?? 0,
      });
      if (native == true) return;
    } on MissingPluginException {
      /* Use platform notification fallback. */
    } on PlatformException {
      /* Retain controls if foreground service cannot start. */
    }

    try {
      final nowMillis = DateTime.now().millisecondsSinceEpoch;
      final chronometerStart = elapsedSeconds != null
          ? nowMillis - (elapsedSeconds * 1000)
          : nowMillis;

      final actions = <AndroidNotificationAction>[
        const AndroidNotificationAction(
          actionRewind,
          '-10s',
          showsUserInterface: false,
        ),
        AndroidNotificationAction(
          isPaused ? actionResume : actionPause,
          isPaused ? 'Resume' : 'Pause',
          showsUserInterface: false,
        ),
        const AndroidNotificationAction(
          actionForward,
          '+30s',
          showsUserInterface: false,
        ),
        const AndroidNotificationAction(
          actionDone,
          'Done',
          showsUserInterface: false,
        ),
      ];

      final isLecture = payload == '/learning';
      final notificationId = isLecture
          ? ongoingLectureNotificationId
          : ongoingFocusNotificationId;

      final androidDetails = AndroidNotificationDetails(
        channelOngoingSessionId,
        channelOngoingSessionName,
        channelDescription:
            'Ongoing background lecture playback and active focus session timers',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: !isPaused,
        autoCancel: false,
        onlyAlertOnce: true,
        showWhen: true,
        usesChronometer: !isPaused,
        when: chronometerStart,
        color: CalmBluePalette.action,
        subText:
            subText ??
            (isPaused ? 'Paused' : (isLecture ? 'Learning' : 'Focus')),
        category: AndroidNotificationCategory.status,
        actions: actions,
        showProgress: totalSeconds != null && totalSeconds > 0,
        maxProgress: totalSeconds ?? 0,
        progress: elapsedSeconds ?? 0,
      );
      const darwinDetails = DarwinNotificationDetails(
        presentSound: false,
        presentAlert: false,
      );
      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: darwinDetails,
        ),
      );
    } catch (e) {
      debugPrint('Failed to show ongoing session notification: $e');
    }
  }

  /// Cancels ongoing session notification (cancels both lecture and focus by default).
  Future<void> cancelOngoingSessionNotification() async {
    _memo.clear();
    await cancelOngoingFocusNotification();
    await cancelOngoingLectureNotification();
    try {
      await _plugin.cancel(id: ongoingLectureNotificationId);
      await _plugin.cancel(id: ongoingFocusNotificationId);
      await _plugin.cancel(id: ongoingSessionNotificationId);
    } catch (e) {
      debugPrint('Failed to cancel ongoing session notification: $e');
    }
  }

  /// Cancels focus session notification.
  Future<void> cancelOngoingFocusNotification() async {
    _memo.clear();
    try {
      await liveSessionChannel.invokeMethod('cancel', {'route': '/focus'});
    } catch (_) {}
    try {
      await _plugin.cancel(id: ongoingFocusNotificationId);
    } catch (e) {
      debugPrint('Failed to cancel ongoing focus notification: $e');
    }
  }

  /// Cancels ongoing lecture playback notification.
  Future<void> cancelOngoingLectureNotification() async {
    _memo.clear();
    try {
      await liveSessionChannel.invokeMethod('cancel', {'route': '/learning'});
    } catch (_) {}
    try {
      await _plugin.cancel(id: ongoingLectureNotificationId);
    } catch (e) {
      debugPrint('Failed to cancel ongoing lecture notification: $e');
    }
  }
}
