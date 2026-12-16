import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/nearby_finder.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const at = LocationFix(22.675, 81.759);
  Map<String, dynamic> row(
    String id,
    String name,
    String about, [
    int fame = 0,
  ]) => {
    'title': id,
    'entityterms': {
      'label': [name],
      if (about.isNotEmpty) 'description': [about],
    },
    'coordinates': [
      {'lat': 22.68, 'lon': 81.76},
    ],
    'pageprops': {'wb-sitelinks': '$fame'},
  };
  Map<String, NearbyPlace> read(List<Map<String, dynamic>> rows) =>
      parseWikidata({
        'query': {
          'pages': {for (final (i, r) in rows.indexed) '$i': r},
        },
      }, at);

  // Wordings as Wikidata has them, December 2026.
  test('keeps places to visit and drops everything else nearby', () {
    final p = read([
      row(
        'Q1',
        'Karan Temple',
        '11th century triayatana Hindu temple in Amarkantak',
      ),
      row('Q2', 'Bhrigu Lake', 'lake in India'),
      row('Q3', 'Fort Aguada', 'seventeenth-century Portuguese fort in Goa'),
      row('Q4', 'Solang Valley', 'located 14 km northwest of Manali (India)'),
      row(
        'Q5',
        'Orchha Chhatris, Bundelkhand',
        'Hindu funerary monuments site near Betwa river',
      ),
      row('Q6', 'Varkala Beach', 'cliff beach in Trivandrum, Kerala, India'),
      row(
        'N1',
        'Indian Oil Fuel Filling Station SH-22',
        'fuel station of IndianOil',
      ),
      row('N2', 'Fort View', 'hotel in Manali, India'),
      row('N3', 'Orchha railway station', 'railway station in India'),
      row('N4', 'Anjuna', 'village in Goa, India'),
      row('N5', 'Temple Road School', 'school in India'),
      row('N6', 'Battle of Goa', '1638 naval battle'),
      row('N7', 'Manali', 'town of Himachal Pradesh, India'),
      row('N8', 'Chapora River', 'river in India'),
    ]);
    expect(p.keys, unorderedEquals(['Q1', 'Q2', 'Q3', 'Q4', 'Q5', 'Q6']));
    expect(p['Q5']!.name, 'Orchha Chhatris');
    expect(p['Q2']!.about, 'Lake in India');
  });

  test('a place with no English name is left out, not shown as a blank', () {
    final r = row('Q1', 'x', 'waterfall in India');
    (r['entityterms'] as Map).remove('label');
    expect(read([r]), isEmpty);
  });

  test('where there are many, the best known ones are kept', () {
    final p = read([
      for (var i = 0; i < 40; i++) row('Q$i', 'Temple $i', 'temple', i),
    ]);
    expect(p.length, 24);
    expect(p.keys.first, 'Q39');
    expect(p.containsKey('Q3'), isFalse);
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
