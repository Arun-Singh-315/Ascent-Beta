import 'package:ascent/core/travel/nearby_finder.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Needs internet. Real towns through the phone's own address lookup and the
/// live place sources.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final a in [
    'Near Kalyan Ashram, Amarkantak, Madhya Pradesh 484886',
    'Mall Road, Manali, Himachal Pradesh',
    'Calangute, Goa',
    'North Cliff, Varkala, Kerala',
    'Orchha, Madhya Pradesh',
    'Montmartre, Paris',
  ]) {
    testWidgets('finds places near $a', (t) async {
      final r = await t.runAsync(() => OnlineNearbyFinder().find(a));
      debugPrint(
        '$a: ${r!.places.length}, ${r.places.where((p) => p.photo != null).length} with photos: '
        '${r.places.map((p) => '${p.name} (${p.away})').join('; ')}',
      );
      expect(r.places.length, greaterThan(3));
      // The open sources limit bursts; one person asks for one town.
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 12)));
    });
  }

  testWidgets('an address that does not exist says so', (t) async {
    Object? e;
    await t.runAsync(() async {
      try {
        await OnlineNearbyFinder().find('Qwxzv Plmtr Bhjkq');
      } catch (x) {
        e = x;
      }
    });
    expect(e, isA<PlaceNotFound>());
  });
}
