import 'package:ascent/core/services/quick_capture_service.dart';
import 'package:ascent/features/capture/capture_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('toggles force the type; Auto routes by meaning', () {
    final now = DateTime(2026, 11, 2, 9);
    expect(
      cardDrafts('₹250 lunch\nidea: calmer Home', now).map((d) => d.kind),
      [CaptureKind.expense, CaptureKind.thought],
    );
    final forced = cardDrafts(
      'Water the plants',
      now,
      force: CaptureTarget.reminder,
    ).single;
    expect(forced.kind, CaptureKind.reminder);
    expect(forced.validate(now), isNull);
    expect(
      cardDrafts('Gym 7am', now, force: CaptureTarget.thought).single.kind,
      CaptureKind.thought,
    );
  });
}
