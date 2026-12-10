/// Fair bill splitting for trips: by diet, drinks, nights or custom amounts.
/// Pure functions, so the bill screen can preview the split live and tests
/// can pin every rule. Amounts are worked in paise and always add up exactly.
library;

/// What a bill was for. Picks the default split and the icon colour.
enum BillCategory {
  food('Food'),
  drinks('Drinks'),
  stay('Stay'),
  transport('Transport'),
  tickets('Tickets'),
  shopping('Shopping'),
  other('Other');

  const BillCategory(this.label);
  final String label;

  static BillCategory? from(String? v) =>
      BillCategory.values.where((c) => c.name == v).firstOrNull;
}

/// How a bill is shared.
enum SplitMode {
  equal('Equally'),
  diet('By diet'),
  drinks('Drinkers only'),
  nights('By nights'),
  custom('Custom');

  const SplitMode(this.label);
  final String label;

  static SplitMode? from(String? v) =>
      SplitMode.values.where((m) => m.name == v).firstOrNull;
}

/// Food preference on a trip.
enum Diet {
  veg('Veg'),
  nonveg('Non-veg'),
  jain('Jain'),
  vegan('Vegan');

  const Diet(this.label);
  final String label;

  /// Eats from the veg part only (veg, Jain and vegan).
  bool get vegOnly => this != Diet.nonveg;

  static Diet? from(String? v) =>
      Diet.values.where((d) => d.name == v).firstOrNull;
}

/// One person sharing a bill.
class SplitPerson {
  const SplitPerson(this.id, {this.diet, this.drinks = false, this.nights});
  final String id;

  /// Null means not asked; counted as eating anything.
  final Diet? diet;
  final bool drinks;
  final int? nights;

  bool get vegOnly => diet?.vegOnly ?? false;
}

int _paise(double v) => (v * 100).round();
double _rupees(int p) => p / 100;

/// Splits [paise] by [weights] (largest remainder), so parts add up.
List<int> _byWeight(int paise, List<num> weights) {
  final total = weights.fold<num>(0, (a, b) => a + b);
  if (weights.isEmpty) return const [];
  if (total <= 0) return _byWeight(paise, List.filled(weights.length, 1));
  final raw = [for (final w in weights) paise * w / total];
  final out = [for (final r in raw) r.floor()];
  var left = paise - out.fold<int>(0, (a, b) => a + b);
  final order = List.generate(weights.length, (i) => i)
    ..sort((a, b) => (raw[b] - out[b]).compareTo(raw[a] - out[a]));
  for (var k = 0; left > 0; k = (k + 1) % order.length, left--) {
    out[order[k]]++;
  }
  return out;
}

Map<String, int> _even(int paise, List<SplitPerson> people) {
  final parts = _byWeight(paise, List.filled(people.length, 1));
  return {for (var i = 0; i < people.length; i++) people[i].id: parts[i]};
}

/// Each person's share of [amount], in rupees, adding up exactly.
///
/// * equal: everyone the same.
/// * diet: [vegPart] is shared by everyone; the rest only by people who eat
///   non-veg. With no non-veg eaters (or no veg part) it is equal.
/// * drinks: only people who drink; equal if nobody is marked.
/// * nights: by nights stayed ([tripNights] when a person has none).
/// * custom: the fixed amounts in [custom]; whatever is left is shared
///   equally by everyone else. Throws if the fixed amounts are too much.
Map<String, double> computeSplit({
  required double amount,
  required List<SplitPerson> people,
  SplitMode mode = SplitMode.equal,
  double? vegPart,
  Map<String, double> custom = const {},
  int? tripNights,
}) {
  if (people.isEmpty) return const {};
  final total = _paise(amount);
  Map<String, int> out;
  switch (mode) {
    case SplitMode.equal:
      out = _even(total, people);
    case SplitMode.diet:
      final veg = vegPart == null ? null : _paise(vegPart).clamp(0, total);
      final meat = people.where((p) => !p.vegOnly).toList();
      if (veg == null || meat.isEmpty || meat.length == people.length) {
        out = _even(total, people);
        break;
      }
      final a = _even(veg, people);
      final b = _even(total - veg, meat);
      out = {for (final p in people) p.id: (a[p.id] ?? 0) + (b[p.id] ?? 0)};
    case SplitMode.drinks:
      final drinkers = people.where((p) => p.drinks).toList();
      out = drinkers.isEmpty ? _even(total, people) : _even(total, drinkers);
      for (final p in people) {
        out.putIfAbsent(p.id, () => 0);
      }
    case SplitMode.nights:
      final w = [for (final p in people) p.nights ?? tripNights ?? 1];
      final parts = _byWeight(total, w);
      out = {for (var i = 0; i < people.length; i++) people[i].id: parts[i]};
    case SplitMode.custom:
      final fixed = <String, int>{
        for (final e in custom.entries)
          if (people.any((p) => p.id == e.key)) e.key: _paise(e.value),
      };
      final used = fixed.values.fold<int>(0, (a, b) => a + b);
      if (used > total) {
        throw ArgumentError('The amounts add up to more than the bill.');
      }
      final rest = people.where((p) => !fixed.containsKey(p.id)).toList();
      if (rest.isEmpty && used != total) {
        throw ArgumentError('The amounts must add up to the bill.');
      }
      out = {...fixed, ..._even(total - used, rest)};
  }
  return {for (final p in people) p.id: _rupees(out[p.id] ?? 0)};
}

/// The split a new bill starts with, from its category and the people.
SplitMode defaultSplitMode(BillCategory? category, List<SplitPerson> people) {
  switch (category) {
    case BillCategory.food:
      final mixed =
          people.any((p) => p.vegOnly) && people.any((p) => !p.vegOnly);
      return mixed ? SplitMode.diet : SplitMode.equal;
    case BillCategory.drinks:
      return people.any((p) => p.drinks) ? SplitMode.drinks : SplitMode.equal;
    case BillCategory.stay:
      return people.any((p) => p.nights != null)
          ? SplitMode.nights
          : SplitMode.equal;
    default:
      return SplitMode.equal;
  }
}

/// Guesses a bill's category from its title ("Shack lunch" is food).
BillCategory? guessBillCategory(String title) {
  final t = title.toLowerCase();
  bool any(List<String> w) => w.any(t.contains);
  if (any(['beer', 'wine', 'bar', 'pub', 'drinks', 'cocktail', 'alcohol'])) {
    return BillCategory.drinks;
  }
  if (any([
    'lunch',
    'dinner',
    'breakfast',
    'food',
    'cafe',
    'café',
    'coffee',
    'restaurant',
    'snack',
    'meal',
    'shack',
    'dhaba',
    'pizza',
    'biryani',
  ])) {
    return BillCategory.food;
  }
  if (any(['hotel', 'stay', 'room', 'airbnb', 'hostel', 'resort', 'villa'])) {
    return BillCategory.stay;
  }
  if (any([
    'cab',
    'taxi',
    'uber',
    'ola',
    'scooter',
    'bike',
    'fuel',
    'petrol',
    'bus',
    'train',
    'flight',
    'auto',
    'ferry',
    'toll',
    'parking',
  ])) {
    return BillCategory.transport;
  }
  if (any(['ticket', 'entry', 'pass', 'museum', 'show', 'tour'])) {
    return BillCategory.tickets;
  }
  if (any(['shop', 'souvenir', 'market', 'gift', 'mall'])) {
    return BillCategory.shopping;
  }
  return null;
}
