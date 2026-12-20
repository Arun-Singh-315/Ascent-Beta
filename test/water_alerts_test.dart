import 'package:ascent/core/notifications/notification_policy.dart';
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

  test('an alert that already came starts the wait again', () {
    final slots = waterSlots(
      now: at(12, 13),
      s: s,
      lastDrink: at(12, 9),
      lastAlert: at(12, 12, 30),
      goal: 2500,
    );
    expect(slots.first, at(12, 14));
  });

  test('keeps clear of medicine and quiet hours', () {
    expect(
      clearWaterSlots(
        [at(12, 8), at(12, 14), at(12, 22, 25)],
        [at(12, 8, 5), at(12, 22, 25)],
        const QuietHours(),
      ),
      [at(12, 8, 16), at(12, 14)],
    );
  });

  test('a day with little room keeps the next one and spreads the rest', () {
    final slots = [for (var h = 8; h <= 16; h++) at(12, h)];
    expect(spreadSlots(slots, 3), [at(12, 8), at(12, 12), at(12, 16)]);
    expect(spreadSlots(slots, 1), [at(12, 8)]);
    expect(spreadSlots(slots, 0), isEmpty);
    expect(spreadSlots(slots, 20), slots);
  });

  test('the message says how far along you are', () {
    expect(waterCopy(0, 2500).title, 'Sip some water · 0 of 2.5 L');
    expect(waterCopy(1300, 2500).title, 'Sip some water · 1.3 of 2.5 L');
    expect(waterCopy(1300, 2500).body, '5 glasses to go');
    expect(waterCopy(2400, 2500).body, '1 glass to go');
  });
}
