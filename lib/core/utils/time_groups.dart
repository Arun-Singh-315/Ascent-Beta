import 'package:intl/intl.dart';

/// [items] by when they happened, newest first: Today, Yesterday, Last 7
/// days, then a month each. A long past stays a few headers, not one a day.
List<({String id, String title, List<T> items})> groupByTime<T>(
  Iterable<T> items,
  DateTime Function(T) at,
  DateTime now,
) {
  final today = DateTime.utc(now.year, now.month, now.day);
  final groups = <String, ({String id, String title, List<T> items})>{};
  for (final x in [...items]..sort((a, b) => at(b).compareTo(at(a)))) {
    final d = at(x);
    final ago = today.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
    final (id, title) = switch (ago) {
      < 0 => ('ahead', 'Coming up'),
      0 => ('today', 'Today'),
      1 => ('yesterday', 'Yesterday'),
      < 7 => ('week', 'Last 7 days'),
      _ => (
        DateFormat('yyyy-MM').format(d),
        DateFormat(d.year == now.year ? 'MMMM' : 'MMMM y').format(d),
      ),
    };
    (groups[id] ??= (id: id, title: title, items: <T>[])).items.add(x);
  }
  return groups.values.toList();
}
