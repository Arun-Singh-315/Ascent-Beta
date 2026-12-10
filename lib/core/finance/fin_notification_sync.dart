import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import 'fin_engine.dart';
import 'fin_sms_sync.dart' show FinSyncReport;
import 'fin_types.dart';

/// A payment-app alert captured by the phone's notification listener.
class AppAlert {
  const AppAlert(this.id, this.app, this.body, this.at);
  final String id, app, body;
  final DateTime at;
}

/// A payment app Ascent can read alerts from.
class PaymentApp {
  const PaymentApp(this.package, this.name);
  final String package, name;
}

/// The phone's notification listener, limited to payment apps.
abstract class AlertGateway {
  /// Whether Android lets Ascent see notifications at all.
  Future<bool> access();

  /// Opens Android's Notification access settings.
  Future<void> openSettings();

  /// Starts or stops capturing (and, when stopping, drops the queue).
  Future<void> setCapture(bool on);

  /// Supported payment apps installed on this phone.
  Future<List<PaymentApp>> installed();

  /// Alerts captured since the last call; the queue is emptied.
  Future<List<AppAlert>> drain();
}

class DeviceAlertGateway implements AlertGateway {
  static const _channel = MethodChannel('ascent/money-notifications');

  @override
  Future<bool> access() async {
    try {
      return await _channel.invokeMethod<bool>('access') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> openSettings() => _channel.invokeMethod('settings');

  @override
  Future<void> setCapture(bool on) =>
      _channel.invokeMethod('setEnabled', {'on': on});

  @override
  Future<List<PaymentApp>> installed() async {
    final rows = await _channel.invokeListMethod<Map>('installed');
    return [
      for (final r in rows ?? const <Map>[])
        PaymentApp('${r['package']}', '${r['name']}'),
    ];
  }

  @override
  Future<List<AppAlert>> drain() async {
    final rows = await _channel.invokeListMethod<Map>('drain');
    return [
      for (final r in rows ?? const <Map>[])
        AppAlert(
          '${r['id']}',
          '${r['app']}',
          '${r['body']}',
          DateTime.fromMillisecondsSinceEpoch((r['at'] as num).toInt()),
        ),
    ];
  }
}

/// Where turning on stands.
enum AlertsTurnOn { on, needsAccess }

/// Feeds payment-app alerts (Google Pay, PhonePe, Paytm, bank apps) into
/// the money engine. The listener captures them even while Ascent is
/// closed; they are read the next time Ascent opens.
class FinNotificationSync {
  FinNotificationSync(
    this.db,
    this.engine,
    this.gateway,
    this.prefs, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final FinEngine engine;
  final AlertGateway gateway;
  final SharedPreferences prefs;
  final DateTime Function() _clock;

  static const enabledKey = 'fin_alerts_enabled_v1';
  static bool isOn(SharedPreferences prefs) =>
      prefs.getBool(enabledKey) ?? false;

  Future<FinSyncReport>? _running;

  Future<FinSourceState?> state() =>
      (db.select(db.finSourceTable)
            ..where((s) => s.source.equals(FinSource.notification.name)))
          .getSingleOrNull();

  Future<void> _save(FinSourceTableCompanion c) => db
      .into(db.finSourceTable)
      .insertOnConflictUpdate(
        c.copyWith(
          source: Value(FinSource.notification.name),
          updatedAt: Value(_clock()),
        ),
      );

  /// Turns capturing on. When Android has not allowed notification access
  /// yet, opens its settings and returns [AlertsTurnOn.needsAccess]; call
  /// again (or [sync]) after the user comes back.
  Future<AlertsTurnOn> turnOn() async {
    await prefs.setBool(enabledKey, true);
    await gateway.setCapture(true);
    await _save(
      const FinSourceTableCompanion(
        enabled: Value(true),
        lastError: Value(null),
      ),
    );
    if (!await gateway.access()) {
      await gateway.openSettings();
      return AlertsTurnOn.needsAccess;
    }
    return AlertsTurnOn.on;
  }

  Future<void> turnOff({bool forget = false}) async {
    await prefs.setBool(enabledKey, false);
    await gateway.setCapture(false);
    await _save(const FinSourceTableCompanion(enabled: Value(false)));
    if (forget) await engine.forgetSource(FinSource.notification);
  }

  Future<FinSyncReport> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<FinSyncReport> _sync() async {
    final s = await state();
    if (s == null || !s.enabled) return const FinSyncReport();
    if (!await gateway.access()) {
      await _save(
        const FinSourceTableCompanion(
          lastError: Value('Notification access is off'),
        ),
      );
      return const FinSyncReport(error: 'Notification access is off');
    }
    var read = 0, created = 0, linked = 0, review = 0, ignored = 0;
    DateTime? newest = s.checkpoint;
    try {
      final alerts = await gateway.drain();
      alerts.sort((a, b) => a.at.compareTo(b.at));
      for (final a in alerts) {
        read++;
        final res = await engine.ingest(
          FinRawInput(
            source: FinSource.notification,
            sourceRecordId: 'n:${a.id}',
            sender: a.app,
            body: a.body,
            receivedAt: a.at,
          ),
        );
        switch (res.outcome) {
          case FinOutcome.created:
            created++;
          case FinOutcome.linked:
            linked++;
          case FinOutcome.review:
            review++;
          case FinOutcome.ignored || FinOutcome.duplicateMessage:
            ignored++;
          case FinOutcome.alreadySeen || FinOutcome.failed:
            break;
        }
        if (newest == null || a.at.isAfter(newest)) newest = a.at;
      }
    } catch (e) {
      await _save(FinSourceTableCompanion(lastError: Value('$e')));
      return FinSyncReport(
        read: read,
        created: created,
        linked: linked,
        review: review,
        ignored: ignored,
        error: '$e',
      );
    }
    await _save(
      FinSourceTableCompanion(
        checkpoint: Value(newest),
        lastSyncAt: Value(_clock()),
        lastError: const Value(null),
        lastFound: Value(created + linked),
      ),
    );
    return FinSyncReport(
      read: read,
      created: created,
      linked: linked,
      review: review,
      ignored: ignored,
    );
  }
}
