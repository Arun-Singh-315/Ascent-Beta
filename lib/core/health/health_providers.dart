import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import 'health_connect.dart';

final healthConnectProvider = Provider<HealthConnect>(
  (ref) => const DeviceHealthConnect(),
);

/// Whether Health Connect is turned on in Ascent (off by default).
class HealthOnNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(healthOnKey) ?? false;

  Future<void> set(bool on) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(healthOnKey, on);
    // Turning off forgets what was written, so turning on again re-sends.
    if (!on) await prefs.remove(healthWaterKey);
    state = on;
  }
}

final healthOnProvider = NotifierProvider<HealthOnNotifier, bool>(
  HealthOnNotifier.new,
);

/// Today at a glance from Health Connect, for the Health Connect page.
class HealthToday {
  const HealthToday({
    required this.status,
    required this.access,
    this.steps,
    this.sleepMinutes,
  });
  final HealthStatus status;
  final Set<HealthAccess> access;
  final int? steps, sleepMinutes;
}

final healthTodayProvider = FutureProvider.autoDispose<HealthToday>((
  ref,
) async {
  final health = ref.watch(healthConnectProvider);
  final on = ref.watch(healthOnProvider);
  final status = await health.status();
  if (status != HealthStatus.available || !on) {
    return HealthToday(status: status, access: const {});
  }
  final access = await health.granted();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  int? steps, sleep;
  try {
    if (access.contains(HealthAccess.steps)) {
      final byDay = await health.stepsByDay(
        today,
        today.add(const Duration(days: 1)),
      );
      steps = byDay.values.fold<int>(0, (a, b) => a + b);
    }
    if (access.contains(HealthAccess.sleep)) {
      final (from, to) = lastNight(now);
      sleep = sleepMinutes(await health.sleep(from, to), from, to);
    }
  } catch (_) {
    /* Show what we have; Health Connect may be busy. */
  }
  return HealthToday(
    status: status,
    access: access,
    steps: steps,
    sleepMinutes: sleep,
  );
});

/// Writes water to Health Connect as it's logged (and removes deleted
/// logs), debounced. Watched once by the app; does nothing when off.
final healthWaterSyncProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final on = ref.watch(healthOnProvider);
  if (!on) return;
  final sync = HealthWaterSync(
    db,
    ref.watch(healthConnectProvider),
    ref.watch(sharedPreferencesProvider),
  );
  Timer? debounce;
  final sub = db
      .customSelect('SELECT 1', readsFrom: {db.waterLogTable})
      .watch()
      .listen((_) {
        debounce?.cancel();
        // Long enough that an Undo right after logging never reaches
        // Health Connect.
        debounce = Timer(const Duration(seconds: 8), () => sync.sync());
      });
  ref.onDispose(() {
    debounce?.cancel();
    sub.cancel();
  });
});
