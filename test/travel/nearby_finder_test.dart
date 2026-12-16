import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/nearby_finder.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const at = LocationFix(22.675, 81.759);
  Map<String, dynamic> row(
    String id,
    String name,
    String type, {
    String point = 'Point(81.76 22.68)',
    String? photo,
    int fame = 0,
  }) => {
    'i': {'value': id},
    'name': {'value': name},
    'type': {'value': type},
    'at': {'value': point},
    'fame': {'value': '$fame'},
    if (photo != null) 'photo': {'value': photo},
  };
  List<NearbyPlace> read(List<Map<String, dynamic>> rows) => parseWikidata({
    'results': {'bindings': rows},
  }, at);

  test('keeps places to visit and drops pumps, banks, schools, hotels', () {
    final p = read([
      row('1', 'Karan Temple', 'Hindu temple'),
      row('2', 'Indian Oil Fuel Filling Station SH-22', 'gas station'),
      row('3', 'Capital O 82382 Rock Villa', 'hotel'),
      row('4', 'G.L.P.S. Parakkulam', 'public school'),
      row('5', 'Amarkantak', 'hill station'),
      row('6', 'Jogini', 'waterfall'),
      row('7', 'Manali Vidhan Sabha constituency', 'constituency'),
    ]);
    expect(p.map((x) => x.name), unorderedEquals(['Karan Temple', 'Jogini']));
    expect(p.first.about, 'Hindu temple');
  });

  test('photos come over https; a town after the comma is dropped', () {
    final p = read([
      row(
        '1',
        'Shri Yantra Temple, Amarkantak',
        'Hindu temple',
        photo: 'http://commons.wikimedia.org/wiki/Special:FilePath/A.jpg',
      ),
    ]).single;
    expect(p.name, 'Shri Yantra Temple');
    expect(
      p.photo,
      'https://commons.wikimedia.org/wiki/Special:FilePath/A.jpg?width=330',
    );
  });

  test('two sources for one place make one entry, with the photo', () {
    final all = mergeNearby([
      const NearbyPlace(
        name: 'Karan Temple',
        lat: 22.68,
        lon: 81.76,
        meters: 560,
      ),
      const NearbyPlace(
        name: 'Karan Mandir',
        lat: 22.6801,
        lon: 81.7601,
        meters: 570,
        photo: 'https://x/y.jpg',
      ),
    ]);
    expect(all.single.photo, isNotNull);
  });
}
