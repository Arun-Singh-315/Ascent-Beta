import 'package:flutter_local_notifications/flutter_local_notifications.dart';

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
List<String> notificationLines(List<String> lines) =>
    lines.length <= 5 ? lines : [...lines.take(4), '+${lines.length - 4} more'];
