import '../database/app_database.dart';
import '../notifications/notification_copy.dart';
import '../notifications/notification_policy.dart';

/// "Did you get to it?", for one thing or the few due together.
class BuddyNotice {
  const BuddyNotice(this.at, this.copy, this.payload, {this.followUpId});
  final DateTime at;
  final NotificationCopy copy;
  final String payload;

  /// Set when it asks about one thing: the notification gets Done / Not
  /// yet.
  final String? followUpId;
}

/// "Did you get to it?" at the time each open follow-up is due, within
/// [horizon]; ones due together ask once; at most [cap], soonest first.
/// [redact] hides the words on the lock screen (app lock).
List<BuddyNotice> followUpNotices(
  List<BuddyFollowUpRow> open,
  DateTime now, {
  Duration horizon = const Duration(days: 7),
  int cap = 20,
  bool redact = false,
}) => [
  for (final group in byMoment(
    open.where(
      (f) => f.dueAt.isAfter(now) && f.dueAt.isBefore(now.add(horizon)),
    ),
    (f) => f.dueAt,
  ).take(cap))
    BuddyNotice(
      group.first.dueAt,
      notificationCopyFor(NotifyKind.followUp, [
        for (final f in group) NotifyItem(f.what, at: f.dueAt),
      ], redact: redact),
      group.length == 1 ? '/buddy?followUp=${group.first.id}' : '/buddy',
      followUpId: group.length == 1 ? group.first.id : null,
    ),
];
