import 'package:flutter_test/flutter_test.dart';
import 'package:ascent/core/notifications/notification_presentation.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

void main() {
  test('a follow-up id pairs with its reminder', () {
    expect(NotificationService.followUpIdOffset, 500000);
    const reminderId = 42;
    expect(reminderId + NotificationService.followUpIdOffset, 500042);
  });

  test('several lines show as a list, one line stays one line', () {
    expect(
      notificationStyleFor(title: '3 medicines now', body: 'Dolo\nIron\nZinc'),
      isA<InboxStyleInformation>(),
    );
    expect(
      notificationStyleFor(title: 'Call mom', body: 'Now · Call or message'),
      isA<BigTextStyleInformation>(),
    );
    expect(notificationLines(['a', 'b', 'c', 'd', 'e', 'f', 'g']), [
      'a',
      'b',
      'c',
      'd',
      '+3 more',
    ]);
  });
}
