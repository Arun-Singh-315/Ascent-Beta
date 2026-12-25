import '../../shared/widgets/icon_tile.dart';
import '../../app/theme/shared_control_tokens.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/brand_palette.dart';
import '../../app/theme/glass_theme.dart';

/// Travel's tint: the calm action blue (Plan pillar).
Color travelTint(BuildContext context) =>
    BrandPalette.pillarTint('travel', dark: context.glass.isDark);

final _inrFormat = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// "₹1,250", whole rupees (shares like ₹3,483.34 read as ₹3,483); "–"
/// for nothing.
String rupees(double? v) {
  if (v == null || v.abs() < 0.5) return '–';
  return _inrFormat.format(v.round());
}

IconData visitIcon(String? kind) => switch (kind) {
  'food' => AppIcons.restaurant,
  'nature' => AppIcons.beachAccess,
  'stay' => AppIcons.hotel,
  'sight' => AppIcons.accountBalance,
  'shop' => AppIcons.shoppingBag,
  'transit' => AppIcons.directionsTransit,
  _ => AppIcons.place,
};

/// The icon for a bill category.
IconData billIcon(String? category) => switch (category) {
  'food' => AppIcons.restaurant,
  'drinks' => AppIcons.localDrink,
  'stay' => AppIcons.hotel,
  'transport' => AppIcons.directionsTransit,
  'tickets' => AppIcons.tour,
  'shopping' => AppIcons.shoppingBag,
  _ => AppIcons.receiptLong,
};

/// A tinted tile with the visit's icon, coloured by kind of place.
class VisitTile extends StatelessWidget {
  const VisitTile({super.key, this.kind, this.size = 34});
  final String? kind;
  final double size;

  @override
  Widget build(BuildContext context) => IconTile(
    icon: visitIcon(kind),
    tint: KindTints.of(kind, dark: context.glass.isDark),
    size: size,
  );
}

/// "Fri 27 Nov – Tue 1 Dec", "from Fri 27 Nov", or null without dates.
String? tripDates(DateTime? start, DateTime? end) {
  if (start == null) return null;
  final f = DateFormat('EEE d MMM');
  if (end == null) return 'from ${f.format(start)}';
  if (end == start) return f.format(start);
  return '${f.format(start)} – ${f.format(end)}';
}
