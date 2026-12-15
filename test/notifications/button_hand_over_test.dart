import 'dart:isolate';
import 'dart:ui';

import 'package:ascent/core/notifications/notification_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const name = NotificationService.isolatePortName;
  const tap = NotificationResponse(
    notificationResponseType:
        NotificationResponseType.selectedNotificationAction,
    actionId: 'water_250',
    payload: '/hydration',
  );
  tearDown(() => IsolateNameServer.removePortNameMapping(name));

  test('with no app running the tap is not handed over', () async {
    expect(await NotificationService.handToApp(tap), isFalse);
  });

  test('an app that is gone is noticed, and its name dropped', () async {
    final gone = ReceivePort();
    IsolateNameServer.registerPortWithName(gone.sendPort, name);
    gone.close();
    expect(await NotificationService.handToApp(tap), isFalse);
    expect(IsolateNameServer.lookupPortByName(name), isNull);
  });

  test('the running app takes the tap, once', () async {
    final taken = <(String, String?)>[];
    NotificationService.setNotificationActionHandler(
      (id, payload) => taken.add((id, payload)),
    );
    expect(await NotificationService.handToApp(tap), isTrue);
    expect(taken, [('water_250', '/hydration')]);
  });
}
