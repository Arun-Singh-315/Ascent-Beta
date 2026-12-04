import 'package:ascent/features/capture/capture_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the capture example follows the time of day', () {
    DateTime at(int h) => DateTime(2026, 11, 29, h);
    expect(captureHintFor(at(8)), startsWith('Plan your day'));
    expect(captureHintFor(at(14)), contains('₹ spent'));
    expect(captureHintFor(at(19)), startsWith('Anything to remember'));
    expect(captureHintFor(at(23)), startsWith('Note it now'));
    expect(captureHintFor(at(3)), startsWith('Note it now'));
  });
}
