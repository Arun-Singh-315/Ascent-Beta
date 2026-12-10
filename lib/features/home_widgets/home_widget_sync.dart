import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/time_tracking_provider.dart';
import 'home_widget_snapshot.dart';

/// Talks to the Android home-screen widgets (`AscentWidgets.kt`).
const homeWidgetChannel = MethodChannel('ascent/home-widgets');

/// Water tapped on the widget while the app was closed waits on the phone;
/// this logs each glass at the time it was tapped. Returns how many.
Future<int> logWidgetWater(WaterDao water, List<Object?> taps) async {
  var n = 0;
  for (final raw in taps) {
    if (raw is! Map) continue;
    final ml = (raw['ml'] as num?)?.toInt() ?? 0;
    final at = (raw['at'] as num?)?.toInt();
    if (ml <= 0 || ml > 5000 || at == null) continue;
    await water.addWaterForDate(ml, DateTime.fromMillisecondsSinceEpoch(at));
    n++;
  }
  return n;
}

/// Keeps the widgets current while the app runs: on any change to today,
/// water or a live session, on resume, and every 15 minutes so "now" moves
/// on. Android only; elsewhere it does nothing.
final homeWidgetSyncProvider = Provider<void>((ref) {
  if (kIsWeb || !Platform.isAndroid) return;
  final db = ref.watch(databaseProvider);
  Timer? debounce;
  var disposed = false;

  void push() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 500), () async {
      if (disposed) return;
      try {
        final live = ref.read(timeTrackingProvider);
        final snap = homeWidgetSnapshot(
          activities: ref.read(todayActivitiesProvider).value ?? const [],
          reminders: ref.read(homeVisibleRemindersProvider),
          hasLiveSession:
              live.activeSession != null && (live.isRunning || live.isPaused),
          waterMl: ref.read(todayWaterMlStreamProvider).value ?? 0,
          waterGoalMl: ref.read(dailyWaterGoalStreamProvider).value ?? 2000,
          now: DateTime.now(),
        );
        await homeWidgetChannel.invokeMethod('update', {
          'json': jsonEncode(snap),
        });
      } catch (_) {
        /* No widgets placed, or the platform side is unavailable. */
      }
    });
  }

  Future<void> drain() async {
    try {
      final taps =
          await homeWidgetChannel.invokeListMethod<Object?>('drainWater') ??
          const [];
      if (await logWidgetWater(db.waterDao, taps) > 0) push();
    } catch (_) {
      /* Taps stay queued on the phone and are logged next time. */
    }
  }

  ref.listen(todayActivitiesProvider, (_, _) => push());
  ref.listen(homeVisibleRemindersProvider, (_, _) => push());
  ref.listen(todayWaterMlStreamProvider, (_, _) => push());
  ref.listen(dailyWaterGoalStreamProvider, (_, _) => push());
  ref.listen(
    timeTrackingProvider.select(
      (s) => s.activeSession != null && (s.isRunning || s.isPaused),
    ),
    (_, _) => push(),
  );
  homeWidgetChannel.setMethodCallHandler((call) async {
    if (call.method == 'waterAdded') await drain();
  });
  final lifecycle = AppLifecycleListener(
    onResume: () {
      unawaited(drain());
      push();
    },
  );
  final tick = Timer.periodic(const Duration(minutes: 15), (_) => push());
  unawaited(drain());
  push();
  ref.onDispose(() {
    disposed = true;
    debounce?.cancel();
    tick.cancel();
    lifecycle.dispose();
    homeWidgetChannel.setMethodCallHandler(null);
  });
});
