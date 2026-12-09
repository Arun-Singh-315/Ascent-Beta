import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features/feature_registry.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/quick_capture_service.dart';
import '../capture/capture_card.dart' show cardDrafts;
import '../capture/capture_sheet.dart' show allowedCaptureKinds;

/// "Plan my day", "help me plan tomorrow", "plan the evening"…
final buddyPlanAsk = RegExp(
  r'^\s*(help me\s+)?plan\b|\bplan (my|the|for)\b',
  caseSensitive: false,
);

/// Adds what was said ("call mom at 6", "spent 250 on lunch") straight
/// away, through the same capture as Home's +. Used by Buddy and by its Home
/// card. Throws [ArgumentError] when there's nothing to add.
Future<CaptureReceipt> buddyQuickAdd(WidgetRef ref, String said) async {
  final db = ref.read(databaseProvider);
  final now = DateTime.now();
  final drafts = cardDrafts(
    said,
    now,
    allowed: allowedCaptureKinds(ref.read(unlockedFeaturesProvider)),
  );
  if (drafts.isEmpty) throw ArgumentError('Say what to add or plan.');
  final receipt = await QuickCaptureService(
    db,
  ).save(drafts, requestId: 'buddy:${now.microsecondsSinceEpoch}');
  if (receipt.reminderIds.isNotEmpty) {
    ReminderAlertSync.device(
      db,
    ).sync(ids: receipt.reminderIds, onlyPending: true).ignore();
  }
  return receipt;
}

/// Takes back what [buddyQuickAdd] added, alerts included.
Future<void> buddyQuickUndo(WidgetRef ref, CaptureReceipt receipt) async {
  await QuickCaptureService(ref.read(databaseProvider)).undo(receipt);
  for (final id in receipt.reminderIds) {
    NotificationService.instance.cancelChecked(id).ignore();
  }
}
