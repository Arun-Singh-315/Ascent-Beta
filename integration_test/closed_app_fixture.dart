import 'dart:io';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/notifications/notification_channels.dart';
import 'package:ascent/core/notifications/notification_policy.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:ascent/core/notifications/water_alerts.dart';
import 'package:ascent/core/occurrences/dose_alarm_sync.dart';
import 'package:ascent/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ascent, for `scripts/test_closed_app_alerts.py`. When the script left a
/// setup file saying `water` or `doses/<minutes>`, this sets up that alert
/// and waits; otherwise it is the real app. Seeds only the QA package.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final setup = File('/data/data/com.arun.ascent.qa/files/qa_setup');
  if (!setup.existsSync()) return app.main();
  final what = setup.readAsStringSync().trim();
  setup.deleteSync();
  final package = (await PackageInfo.fromPlatform()).packageName;
  if (package != 'com.arun.ascent.qa') {
    throw StateError('Refusing to seed $package');
  }
  await _seed(what.split('/'));
  // The test looks for this line in the log.
  // ignore: avoid_print
  print('QA-SEEDED $what');
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('Ready'))),
    ),
  );
}

Future<void> _seed(List<String> path) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('ascent_quick_start_v1', true);
  await prefs.setBool('ascent_onboarding_complete', true);
  // Any time of day must do: no quiet hours, awake all day.
  await prefs.setBool(QuietHours.onKey, false);
  await prefs.setInt(WaterAlertSettings.fromKey, 0);
  await prefs.setInt(WaterAlertSettings.toKey, 24);
  await prefs.remove('notify_budget_v1');
  await NotificationService.instance.initialize();
  final db = AppDatabase();
  try {
    await db.delete(db.waterLogTable).go();
    final medicines = MedicineService(db);
    for (final m in await db.select(db.medicineTable).get()) {
      await medicines.deleteMedicine(m.id);
    }
    switch (path) {
      case ['water']:
        await prefs.setBool(WaterAlertSettings.onKey, true);
        await WaterAlertSync(db).sync();
      case ['pair']:
        // Two alerts outside the app's own ids, so answering one leaves
        // the other.
        await prefs.setBool(WaterAlertSettings.onKey, false);
        for (final i in [1, 2]) {
          await NotificationService.instance.scheduleNotice(
            id: 91000 + i,
            at: DateTime.now().add(Duration(seconds: 45 + i)),
            copy: waterCopy(0, 2000),
            channel: NotifyChannel.water,
            payload: '/hydration',
            exact: true,
            actions: const [AndroidNotificationAction('water_250', '+250 ml')],
          );
        }
      case ['doses', final minutes]:
        await prefs.setBool(WaterAlertSettings.onKey, false);
        await WaterAlertSync(db).sync();
        final at = DateTime.now().add(Duration(minutes: int.parse(minutes)));
        for (final name in ['QA One', 'QA Two']) {
          await medicines.addMedicine(
            name: name,
            dosage: '1 tablet',
            scheduledTimes: [DateFormat('HH:mm').format(at)],
            durationDays: 3,
            startDate: at,
          );
        }
        // The running app does this after every change.
        await DoseAlarmSync.device(db).sync();
    }
  } finally {
    await db.close();
  }
}
