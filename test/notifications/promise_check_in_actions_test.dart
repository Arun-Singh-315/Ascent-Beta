import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/notifications/notification_service.dart';

void main() {
  test('check-in payload carries the promise and round-trips', () {
    final payload = NotificationService.promiseCheckInPayload('a1-b2 c3');
    expect(NotificationService.promiseIdFromPayload(payload), 'a1-b2 c3');
  });

  test('no promise id means the plain Promises page', () {
    expect(NotificationService.promiseCheckInPayload(null), '/promises');
    expect(NotificationService.promiseIdFromPayload('/promises'), isNull);
    expect(
      NotificationService.promiseIdFromPayload('/things?promise=x'),
      isNull,
    );
    expect(NotificationService.promiseIdFromPayload(null), isNull);
  });

  test('tapping the notification body still opens Promises', () {
    final payload = NotificationService.promiseCheckInPayload('p1');
    expect(
      NotificationService.destinationForPayload(payload),
      startsWith('/promises'),
    );
  });
}
