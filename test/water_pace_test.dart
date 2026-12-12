import 'package:ascent/features/hydration/hydration_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2026, 12, 12);
  DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 12, h, m);

  test('a steady pace: nothing at 8, half by 3 pm, all by 10 pm', () {
    expect(steadyPaceMl(at(7), 2800), 0);
    expect(steadyPaceMl(at(15), 2800), 1400);
    expect(steadyPaceMl(at(23), 2800), 2800);
    expect(steadyPaceMl(day, 0), 0);
  });

  test('how today is going, in one line', () {
    expect(waterStatus(at(15), 1400, 2800), 'On track');
    expect(waterStatus(at(15), 900, 2800), '500 ml behind');
    expect(waterStatus(at(10), 1200, 2800), 'Ahead by 800 ml');
    expect(waterStatus(at(12), 2800, 2800), 'Goal reached');
  });

  test('litres and the day as running totals', () {
    expect(waterAmount(0), '–');
    expect(waterAmount(750), '750 ml');
    expect(waterAmount(1300), '1.3 L');
    expect(waterAmount(2000), '2 L');
    expect(waterSteps([(at(13), 300), (at(8, 30), 250)]), [
      (8.5, 250),
      (13.0, 550),
    ]);
    expect(waterSteps(const []), isEmpty);
  });
}
