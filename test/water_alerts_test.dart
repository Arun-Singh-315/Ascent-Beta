import 'package:ascent/core/notifications/water_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = WaterAlertSettings(every: 90, from: 8, to: 22);
  DateTime at(int d, int h, [int m = 0]) => DateTime(2026, 12, d, h, m);

  test('the next alert comes one interval after your last drink', () {
    final slots = waterSlots(
      now: at(12, 13),
      s: s,
      lastDrink: at(12, 12, 40),
      drank: 900,
      goal: 2500,
    );
    expect(slots.first, at(12, 14, 10));
    expect(slots[1], at(12, 15, 40));
    // Today ends by 10 pm; tomorrow starts at 8 am.
    expect(slots.where((t) => t.day == 12).last, at(12, 21, 40));
    expect(slots.firstWhere((t) => t.day == 13), at(13, 8));
  });

  test('none today once the goal is met; only while awake', () {
    final met = waterSlots(now: at(12, 13), s: s, drank: 2500, goal: 2500);
    expect(met.every((t) => t.day == 13), isTrue);
    final night = waterSlots(now: at(12, 23), s: s, goal: 2500);
    expect(night.first, at(13, 8));
    final early = waterSlots(now: at(12, 6), s: s, goal: 2500);
    expect(early.first, at(12, 8));
  });

  test('the message says how far along you are', () {
    expect(waterAlertLine(0, 2500), 'Start with a glass of water');
    expect(waterAlertLine(1300, 2500), '1.3 L of 2.5 L · 5 glasses to go');
    expect(waterAlertLine(2400, 2500), '2.4 L of 2.5 L · 1 glass to go');
  });
}
