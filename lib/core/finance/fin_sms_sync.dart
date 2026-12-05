import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import 'fin_engine.dart';
import 'fin_types.dart';

/// One SMS from the inbox (already filtered on the phone to bank and
/// payment senders).
class SmsRow {
  const SmsRow(this.id, this.address, this.body, this.date);
  final String id, address, body;
  final DateTime date;
}

/// The phone's SMS inbox.
abstract class SmsGateway {
  Future<bool> granted();

  /// Shows Android's permission prompt; true when allowed.
  Future<bool> request();

  /// Bank messages received after [since], oldest first.
  Future<List<SmsRow>> inbox({required DateTime since, int limit = 500});
}

class DeviceSmsGateway implements SmsGateway {
  static const _channel = MethodChannel('ascent/sms');

  @override
  Future<bool> granted() async {
    try {
      return await _channel.invokeMethod<bool>('granted') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> request() async {
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<SmsRow>> inbox({required DateTime since, int limit = 500}) async {
    final rows = await _channel.invokeListMethod<Map>('inbox', {
      'since': since.millisecondsSinceEpoch,
      'limit': limit,
    });
    return [
      for (final r in rows ?? const <Map>[])
        SmsRow(
          '${r['id']}',
          '${r['address']}',
          '${r['body']}',
          DateTime.fromMillisecondsSinceEpoch((r['date'] as num).toInt()),
        ),
    ];
  }
}

/// What one sync did.
class FinSyncReport {
  const FinSyncReport({
    this.read = 0,
    this.created = 0,
    this.linked = 0,
    this.review = 0,
    this.ignored = 0,
    this.error,
  });
  final int read, created, linked, review, ignored;

  /// Why nothing could be read (permission off), or null.
  final String? error;

  @override
  String toString() =>
      'FinSyncReport(read $read, new $created, joined $linked, review $review, ignored $ignored${error == null ? '' : ', $error'})';
}

/// Reads bank SMS into the money engine: once for the history the user
/// picks, then from where it stopped each time the app opens.
class FinSmsSync {
  FinSmsSync(
    this.db,
    this.engine,
    this.gateway,
    this.prefs, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final FinEngine engine;
  final SmsGateway gateway;
  final SharedPreferences prefs;
  final DateTime Function() _clock;

  /// Mirror of "SMS is on", readable without touching the database.
  static const enabledKey = 'fin_sms_enabled_v1';

  /// Message text is kept this long, then cleared (what was read stays).
  static const keepText = Duration(days: 90);
  static const _page = 500;

  static bool isOn(SharedPreferences prefs) =>
      prefs.getBool(enabledKey) ?? false;

  Future<FinSyncReport>? _running;

  Future<FinSourceState?> state() => (db.select(
    db.finSourceTable,
  )..where((s) => s.source.equals(FinSource.sms.name))).getSingleOrNull();

  Future<void> _save(FinSourceTableCompanion c) => db
      .into(db.finSourceTable)
      .insertOnConflictUpdate(
        c.copyWith(
          source: Value(FinSource.sms.name),
          updatedAt: Value(_clock()),
        ),
      );

  /// Asks for permission, then imports the last [days] days. Returns null
  /// when the user says no (Money keeps working as before).
  Future<FinSyncReport?> turnOn({required int days}) async {
    if (!await gateway.granted() && !await gateway.request()) return null;
    final now = _clock();
    await _save(
      FinSourceTableCompanion(
        enabled: const Value(true),
        historyFrom: Value(now.subtract(Duration(days: days))),
        lastError: const Value(null),
      ),
    );
    await prefs.setBool(enabledKey, true);
    return sync();
  }

  /// Stops reading. With [forget], the stored message text and what was
  /// read from unrecorded messages are deleted too; recorded transactions
  /// stay.
  Future<void> turnOff({bool forget = false}) async {
    await prefs.setBool(enabledKey, false);
    await _save(const FinSourceTableCompanion(enabled: Value(false)));
    if (forget) await engine.forgetSource(FinSource.sms);
  }

  /// Reads what arrived since the last sync. Safe to call often and from
  /// several places at once: overlapping calls share one run.
  Future<FinSyncReport> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<FinSyncReport> _sync() async {
    final s = await state();
    if (s == null || !s.enabled) return const FinSyncReport();
    if (!await gateway.granted()) {
      await _save(
        const FinSourceTableCompanion(
          lastError: Value('SMS permission is off'),
        ),
      );
      return const FinSyncReport(error: 'SMS permission is off');
    }
    final from = s.historyFrom ?? _clock().subtract(const Duration(days: 30));
    // Re-read the last hour: messages can land slightly out of order, and
    // ingesting is idempotent.
    var since = s.checkpoint == null
        ? from
        : s.checkpoint!.subtract(const Duration(hours: 1));
    if (since.isBefore(from)) since = from;
    var read = 0, created = 0, linked = 0, review = 0, ignored = 0;
    DateTime? newest = s.checkpoint;
    try {
      while (true) {
        final rows = await gateway.inbox(since: since, limit: _page);
        for (final r in rows) {
          read++;
          final res = await engine.ingest(
            FinRawInput(
              source: FinSource.sms,
              sourceRecordId: 'sms:${r.id}',
              sender: r.address,
              body: r.body,
              receivedAt: r.date,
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
          if (newest == null || r.date.isAfter(newest)) newest = r.date;
        }
        if (rows.length < _page) break;
        final next = rows.last.date;
        if (!next.isAfter(since)) break;
        since = next;
      }
    } catch (e) {
      await _save(
        FinSourceTableCompanion(
          lastError: Value('$e'),
          checkpoint: Value(newest),
        ),
      );
      return FinSyncReport(
        read: read,
        created: created,
        linked: linked,
        review: review,
        ignored: ignored,
        error: '$e',
      );
    }
    await engine.retryFailed();
    await engine.clearTextBefore(_clock().subtract(keepText));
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
