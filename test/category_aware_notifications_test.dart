import 'package:flutter_test/flutter_test.dart';
import 'package:ascent/core/notifications/boost_notification_copy.dart';

void main() {
  final all = [
    for (final t in [
      'Pay SIP for Mutual Fund',
      'Electricity Bill Due',
      'Take BP medicine',
      'Call Mom',
      'Study Spring Boot architecture',
    ]) ...[
      BoostNotificationCopy.forScheduledTask(t),
      BoostNotificationCopy.forMissingYouFollowUp(t),
    ],
    BoostNotificationCopy.forMiddayCheck(),
    BoostNotificationCopy.forEveningStreakGuardian(),
    BoostNotificationCopy.forTestBoost(),
  ];

  test('every message is short facts: no emoji, no pep talk', () {
    for (final m in all) {
      expect(m.body.length, lessThanOrEqualTo(40), reason: m.body);
      for (final text in [m.title, m.body, m.summary]) {
        expect(text.toLowerCase(), isNot(contains('bro')));
        expect(text, isNot(contains('Tap')));
        expect(text.runes.any((r) => r > 0x2100 && r != 0x2026), isFalse,
            reason: text);
      }
    }
  });

  test('the title is the thing, the area follows what it is about', () {
    expect(BoostNotificationCopy.forScheduledTask('Electricity Bill Due').title,
        'Electricity Bill Due');
    expect(BoostNotificationCopy.forScheduledTask('Pay EMI on time').summary,
        'Money');
    expect(BoostNotificationCopy.forScheduledTask('Thyroid tablet').summary,
        'Care');
    expect(BoostNotificationCopy.forScheduledTask('Call Mom').summary, 'People');
    expect(BoostNotificationCopy.forScheduledTask('Solve 3 LeetCode').summary,
        'Things');
  });

  test('follow-ups say it is still open', () {
    expect(BoostNotificationCopy.forMissingYouFollowUp('HDFC SIP').title,
        'Still due: HDFC SIP');
    expect(BoostNotificationCopy.forMissingYouFollowUp('BP Medicine').title,
        'Still not taken: BP Medicine');
  });
}
