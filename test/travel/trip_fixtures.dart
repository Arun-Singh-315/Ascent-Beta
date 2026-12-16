import 'package:ascent/core/travel/booking_service.dart' show NearbyPlace;
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_scout.dart';

/// Amarkantak, roughly as it is, for tests that need no network.
const amarkantak = PlacePick(
  name: 'Amarkantak',
  about: 'Hill station in Madhya Pradesh, India',
  lat: 22.675,
  lon: 81.759,
  india: true,
);
const jabalpur = PlacePick(
  name: 'Jabalpur',
  lat: 23.17,
  lon: 79.95,
  india: true,
);

NearbyPlace _p(String n, double la, double lo, String about, int m) =>
    NearbyPlace(name: n, lat: la, lon: lo, meters: m, about: about);

final sights = [
  _p('Narmada temple', 22.675, 81.759, 'Temple', 200),
  _p('Kapildhara Falls', 22.70, 81.71, 'Waterfall in India', 5700),
  _p('Kalachuri temples', 22.674, 81.758, 'Temples', 300),
  _p('Shri Yantra temple', 22.68, 81.765, 'Temple', 900),
  _p('Sonmuda viewpoint', 22.665, 81.775, 'Viewpoint', 2000),
  _p('Dudhdhara Falls', 22.703, 81.705, 'Waterfall in India', 6100),
];

class FakeScout implements TripScout {
  bool offline = false;
  int looks = 0;

  @override
  Future<List<PlacePick>> suggest(String text) async {
    if (offline) throw const SearchOffline();
    return [
      for (final p in [amarkantak, jabalpur])
        if (p.name.toLowerCase().startsWith(text.trim().toLowerCase())) p,
    ];
  }

  @override
  Future<PlacePick?> locate(String text) async =>
      (await suggest(text)).firstOrNull;

  @override
  Future<List<PlacePick>> around(PlacePick from) async => [amarkantak];

  @override
  Future<(String?, String?)> story(String name, double lat, double lon) async =>
      ('$name is a quiet place where the river falls into a deep gorge.', null);

  @override
  Stream<TripFacts> scout(
    PlacePick to, {
    required PlacePick? from,
    required DateTime start,
    required int days,
    TripFacts known = const TripFacts(),
  }) async* {
    looks++;
    if (offline) {
      yield known.copyWith(missed: const {'way', 'weather', 'story', 'places'});
      return;
    }
    yield TripFacts(
      story: 'A pilgrim town where the Narmada begins.',
      flyKm: from == null ? null : 190,
      station: const HubStop(
        code: 'PND',
        name: 'Pendra Road',
        km: 17,
        road: Road(28, 45),
      ),
      fromStation: from == null
          ? null
          : const HubStop(code: 'JBP', name: 'Jabalpur', km: 2),
      drive: from == null ? null : const Road(228, 250),
      weather: [
        for (var d = 0; d < days; d++)
          DayWeather(
            day: DateTime(start.year, start.month, start.day + d),
            high: 22,
            low: 9,
            rain: d == 1 ? 4 : 0,
            sunrise: 396,
            sunset: 1041,
          ),
      ],
      places: sights,
    );
  }
}
