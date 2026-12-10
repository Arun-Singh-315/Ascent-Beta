import '../../core/services/quick_capture_service.dart';

/// The four places a captured line can be sent to.
enum CaptureTarget { thing, reminder, thought, money }

CaptureTarget captureTargetOf(CaptureKind kind) => switch (kind) {
  CaptureKind.reminder => CaptureTarget.reminder,
  CaptureKind.thought => CaptureTarget.thought,
  CaptureKind.expense ||
  CaptureKind.income ||
  CaptureKind.water => CaptureTarget.money,
  _ => CaptureTarget.thing,
};

/// Drafts for [raw] (one per line). [force] is a type toggle: it adds
/// the matching prefix so parsing keeps that type; `null` routes by meaning.
List<CaptureDraft> cardDrafts(
  String raw,
  DateTime now, {
  CaptureTarget? force,
  Set<CaptureKind>? allowed,
}) {
  final prefix = switch (force) {
    null => '',
    CaptureTarget.thing => 'todo: ',
    CaptureTarget.reminder => 'reminder: ',
    CaptureTarget.thought => 'thought: ',
    CaptureTarget.money => 'spent ',
  };
  final lines = raw
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .map((l) => '$prefix$l')
      .join('\n');
  final drafts = parseQuickCapture(lines, now, allowed: allowed);
  // A flipped toggle is a promise: never let parsing move the line elsewhere.
  if (force == CaptureTarget.money) {
    for (final d in drafts) {
      if (captureTargetOf(d.kind) != CaptureTarget.money) {
        d
          ..kind = CaptureKind.expense
          ..at = null
          ..needsClock = false;
      }
    }
  }
  return drafts;
}
