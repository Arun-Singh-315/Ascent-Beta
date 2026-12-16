import 'booking_service.dart' show NearbyPlace;
import 'nearby_finder.dart' show metersBetween;

enum TripPace {
  /// Three places a day, with the afternoon's heat left free.
  slow(3, 120),

  /// As many as the light allows.
  full(6, 45);

  const TripPace(this.perDay, this.lunch);
  final int perDay;

  /// Minutes kept for lunch and rest.
  final int lunch;
  static TripPace from(String? s) => s == 'full' ? full : slow;
}

/// The hours of one day that can be used for seeing places.
class DayWindow {
  const DayWindow(this.day, {required this.from, required this.to});
  final DateTime day;

  /// Minutes after midnight.
  final int from, to;
  bool get usable => to - from >= 75;
}

/// A place with its time in the day.
class TimedStop {
  const TimedStop({
    required this.place,
    required this.start,
    required this.minutes,
    required this.travel,
    this.lunchBefore = false,
    this.late = false,
  });
  final NearbyPlace place;
  final int start, minutes;

  /// Minutes of travel before it.
  final int travel;
  final bool lunchBefore;

  /// It ends after dark, or after it's time to leave.
  final bool late;
  int get end => start + minutes;
}

final _long = RegExp(
  r'\b(fort|fortress|palace|museum|sanctuary|national park|zoo|beach|safari|valley|ruins|archaeological)\b',
  caseSensitive: false,
);
final _short = RegExp(
  r'\b(viewpoint|view point|point|statue|memorial|tomb|cenotaph|gate|tower|ghat|kund|shrine|mosque|church)\b',
  caseSensitive: false,
);

/// Good last thing in the day.
final _evening = RegExp(
  r'\b(sunset|beach|viewpoint|view point|ghat|lake|aarti)\b',
  caseSensitive: false,
);

String _what(NearbyPlace p) => '${p.name} ${p.about ?? ''}';

/// How long people usually give a place like this.
int visitMinutes(NearbyPlace p) => _long.hasMatch(_what(p))
    ? 90
    : _short.hasMatch(_what(p))
    ? 40
    : 60;

/// Hill roads and town traffic: slow, plus a few minutes to get going. A
/// short hop is walked.
int hopMinutes(int meters) {
  final road = meters * 1.35;
  final min = road < 1300 ? road / 75 : 6 + road / 1000 / 28 * 60;
  return (min / 5).ceil() * 5;
}

int _hop(double la, double lo, NearbyPlace p) =>
    hopMinutes(metersBetween(la, lo, p.lat, p.lon));

/// Times for [order] as given, from [lat],[lon] (where you stay).
List<TimedStop> timeDay(
  List<NearbyPlace> order,
  DayWindow w, {
  required double lat,
  required double lon,
  TripPace pace = TripPace.slow,
  int? sunset,
}) {
  var t = w.from;
  var la = lat, lo = lon;
  var eaten = w.from >= 14 * 60;
  final dark = sunset ?? 18 * 60;
  final out = <TimedStop>[];
  for (final p in order) {
    final hop = _hop(la, lo, p);
    final len = visitMinutes(p);
    var lunch = false;
    // Lunch around one, before the stop that would run into it.
    if (!eaten && t + hop + len > 13 * 60 + 30) {
      if (t < 12 * 60 + 15) t = 12 * 60 + 15;
      t += pace.lunch;
      eaten = lunch = true;
    }
    t = ((t + hop) / 5).ceil() * 5;
    out.add(
      TimedStop(
        place: p,
        start: t,
        minutes: len,
        travel: hop,
        lunchBefore: lunch,
        // A beach or a ghat is for the sunset itself.
        late:
            t + len > w.to ||
            t + len > dark + (_evening.hasMatch(_what(p)) ? 25 : 0),
      ),
    );
    t += len;
    la = p.lat;
    lo = p.lon;
  }
  return out;
}

/// Puts [places] (best first) into days: near ones together, evening places
/// last, nobody out after dark. What doesn't fit comes back in `left`.
({List<List<TimedStop>> days, List<NearbyPlace> left}) planDays(
  List<NearbyPlace> places,
  List<DayWindow> windows, {
  required double lat,
  required double lon,
  TripPace pace = TripPace.slow,
  Set<String> must = const {},
  int? Function(DateTime day)? sunset,
}) {
  final days = [for (final _ in windows) <NearbyPlace>[]];
  List<TimedStop> time(List<NearbyPlace> o, DayWindow w) => timeDay(
    o,
    w,
    lat: lat,
    lon: lon,
    pace: pace,
    sunset: sunset?.call(w.day),
  );
  int travel(List<TimedStop> s) => s.isEmpty
      ? 0
      : s.fold(0, (a, b) => a + b.travel) +
            _hop(lat, lon, s.last.place); // and back again

  final left = <NearbyPlace>[];
  for (final p in [
    ...places.where((p) => must.contains(p.name)),
    ...places.where((p) => !must.contains(p.name)),
  ]) {
    final wanted = must.contains(p.name);
    var cost = double.infinity;
    (int, List<NearbyPlace>)? best;
    for (final (i, w) in windows.indexed) {
      final have = days[i];
      if (!w.usable || have.length >= pace.perDay + (wanted ? 1 : 0)) continue;
      final before = travel(time(have, w));
      for (var at = 0; at <= have.length; at++) {
        final order = [...have]..insert(at, p);
        final s = time(order, w);
        if (s.any((x) => x.late)) continue;
        var c = (travel(s) - before).toDouble();
        // Spread places over the days instead of filling the first.
        c += have.length * 14;
        for (final (n, x) in s.indexed) {
          if (_evening.hasMatch(_what(x.place)) && n < s.length - 1) c += 12;
        }
        if (c < cost) {
          cost = c;
          best = (i, order);
        }
      }
    }
    if (best == null) {
      left.add(p);
    } else {
      days[best.$1] = best.$2;
    }
  }
  return (
    days: [for (final (i, w) in windows.indexed) time(days[i], w)],
    left: left,
  );
}
