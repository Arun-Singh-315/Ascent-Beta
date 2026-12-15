import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Keeps the user's words intact in expansion, with a compact collapsed preview.
class ReminderNotificationCopy {
  ReminderNotificationCopy(String content, {this.redacted = false})
    : expandedBody = content.trim();
  final String expandedBody;
  final bool redacted;

  String get title {
    if (redacted) return 'Ascent Reminder';
    final compact = expandedBody.replaceAll(RegExp(r'\s+'), ' ');
    final runes = compact.runes.toList();
    return runes.length <= 80
        ? compact
        : '${String.fromCharCodes(runes.take(79))}…';
  }

  // Short facts, no emoji and no "Tap to …" (Arun's call, 15 Dec 2026:
  // notifications should read like a premium card, not a paragraph).
  String get body => redacted ? 'Ascent is locked' : 'Due now · Reminder';

  String bodyFor(String destination) {
    if (redacted) return 'Ascent is locked';
    if (destination.startsWith('/things')) return 'Now · Things';
    if (destination.startsWith('/hydration')) return 'Now · Water';
    if (destination.startsWith('/thought-wall')) return 'From Mind';
    if (destination.startsWith('/home')) return 'Now · Today';
    return body;
  }
}

String notificationClock(int seconds) {
  final safe = seconds.clamp(0, 359999);
  final h = safe ~/ 3600;
  final m = (safe % 3600) ~/ 60;
  final s = safe % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// How a notification's text is laid out (Arun's call, 15 Dec 2026): a body
/// with several lines shows as a list, one item per row (at most five, then
/// "+N more"); a single line stays one line. Never a paragraph of advice.
StyleInformation notificationStyleFor({
  required String title,
  required String body,
  String? summaryText,
}) {
  final lines = [
    for (final l in body.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  if (lines.length > 1) {
    return InboxStyleInformation(
      notificationLines(lines),
      contentTitle: title,
      summaryText: summaryText,
    );
  }
  return BigTextStyleInformation(
    body,
    contentTitle: title,
    summaryText: summaryText,
  );
}

/// At most five rows; the rest become "+N more".
List<String> notificationLines(List<String> lines) => lines.length <= 5
    ? lines
    : [...lines.take(4), '+${lines.length - 4} more'];
