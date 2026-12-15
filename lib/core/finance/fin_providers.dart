import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../buddy/buddy_key.dart';
import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import 'fin_cipher.dart';
import 'fin_engine.dart';
import 'fin_gmail_sync.dart';
import 'fin_notification_sync.dart';
import 'fin_photo_import.dart';
import 'fin_receipt.dart';
import 'fin_sms_sync.dart';
import 'fin_types.dart';
import '../notifications/reminder_alert_sync.dart';
import '../radar/radar_reminders.dart';

/// The SMS inbox (a fake in tests).
final smsGatewayProvider = Provider<SmsGateway>((ref) => DeviceSmsGateway());

/// The key that seals stored message text, opened once per run.
final finCipherProvider = FutureProvider<FinCipher>((ref) async {
  final prefs = ref.watch(sharedPreferencesProvider);
  try {
    return await loadFinCipher(prefs, ref.watch(secretBoxProvider));
  } catch (_) {
    // The Keystore key is gone (a restore onto another phone): start a
    // new key. Older text can no longer be re-read, but what was read
    // from it stays.
    await prefs.remove('fin_text_key_sealed_v1');
    return loadFinCipher(prefs, ref.watch(secretBoxProvider));
  }
});

final finEngineProvider = FutureProvider<FinEngine>(
  (ref) async {
    final db = ref.watch(databaseProvider);
    final radar = RadarReminders(
      db,
      alert: (id) =>
          ReminderAlertSync.device(db).sync(ids: [id], onlyPending: true),
    );
    return FinEngine(
      db,
      cipher: await ref.watch(finCipherProvider.future),
      onRadar: (signal, at) async {
        await radar.take(signal, receivedAt: at);
      },
    );
  },
);

final finSmsSyncProvider = FutureProvider<FinSmsSync>(
  (ref) async => FinSmsSync(
    ref.watch(databaseProvider),
    await ref.watch(finEngineProvider.future),
    ref.watch(smsGatewayProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);

/// The payment-app notification listener (a fake in tests).
final alertGatewayProvider = Provider<AlertGateway>(
  (ref) => DeviceAlertGateway(),
);

final finAlertSyncProvider = FutureProvider<FinNotificationSync>(
  (ref) async => FinNotificationSync(
    ref.watch(databaseProvider),
    await ref.watch(finEngineProvider.future),
    ref.watch(alertGatewayProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);

/// Payment-app alerts on/off and last result.
final finAlertStateProvider = StreamProvider.autoDispose<FinSourceState?>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.finSourceTable)
        ..where((s) => s.source.equals(FinSource.notification.name)))
      .watchSingleOrNull();
});

/// The photo picker and the on-phone text reader (fakes in tests).
final photoPickerProvider = Provider<PhotoPicker>((ref) => SystemPhotoPicker());
final receiptReaderProvider = Provider<ReceiptReader>(
  (ref) => MlKitReceiptReader(),
);

final finPhotoImportProvider = FutureProvider<FinPhotoImport>(
  (ref) async => FinPhotoImport(
    ref.watch(databaseProvider),
    await ref.watch(finEngineProvider.future),
    ref.watch(photoPickerProvider),
    ref.watch(receiptReaderProvider),
  ),
);

/// Photos read so far, and the last import.
final finPhotoStateProvider = StreamProvider.autoDispose<FinSourceState?>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.finSourceTable,
  )..where((s) => s.source.equals(FinSource.receipt.name))).watchSingleOrNull();
});

/// Gmail, read-only (a fake in tests).
final gmailGatewayProvider = Provider<GmailGateway>(
  (ref) => DeviceGmailGateway(),
);

final finGmailSyncProvider = FutureProvider<FinGmailSync>(
  (ref) async => FinGmailSync(
    ref.watch(databaseProvider),
    await ref.watch(finEngineProvider.future),
    ref.watch(gmailGatewayProvider),
    ref.watch(sharedPreferencesProvider),
  ),
);

final finGmailStateProvider = StreamProvider.autoDispose<FinSourceState?>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.finSourceTable,
  )..where((s) => s.source.equals(FinSource.email.name))).watchSingleOrNull();
});

/// SMS on/off, checkpoint and last result.
final finSmsStateProvider = StreamProvider.autoDispose<FinSourceState?>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.finSourceTable,
  )..where((s) => s.source.equals(FinSource.sms.name))).watchSingleOrNull();
});

/// An item waiting for the user, with what was read.
typedef FinReviewItem = ({
  FinReview review,
  FinExtraction found,
  FinanceTransaction? candidate,
});

/// Open review items, newest first.
final finReviewItemsProvider = StreamProvider.autoDispose<List<FinReviewItem>>((ref) {
  final db = ref.watch(databaseProvider);
  final r = db.finReviewTable,
      x = db.finExtractionTable,
      t = db.financeTransactionTable;
  final q =
      db.select(r).join([
          innerJoin(x, x.id.equalsExp(r.extractionId)),
          leftOuterJoin(t, t.id.equalsExp(r.candidateTransactionId)),
        ])
        ..where(r.state.equals('open'))
        ..orderBy([OrderingTerm.desc(x.occurredAt)]);
  return q.watch().map(
    (rows) => [
      for (final row in rows)
        (
          review: row.readTable(r),
          found: row.readTable(x),
          candidate: row.readTableOrNull(t),
        ),
    ],
  );
});
