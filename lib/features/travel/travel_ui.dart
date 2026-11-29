import '../../shared/widgets/icon_tile.dart';
import '../../app/theme/shared_control_tokens.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/brand_palette.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/text_styles.dart';

/// Travel's tint: the calm action blue (Plan pillar).
Color travelTint(BuildContext context) =>
    BrandPalette.pillarTint('travel', dark: context.glass.isDark);

/// "₹1,250", whole rupees (shares like ₹3,483.34 read as ₹3,483); "–"
/// for nothing.
String rupees(double? v) {
  if (v == null || v.abs() < 0.5) return '–';
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  ).format(v.round());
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

/// Overlapping initials for the people on a trip, then their names.
class PeopleRow extends StatelessWidget {
  const PeopleRow({super.key, required this.names});
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shown = names.take(4).toList();
    return Row(
      children: [
        SizedBox(
          width: 22.0 * shown.length + 8,
          height: 30,
          child: Stack(
            children: [
              for (final (i, n) in shown.indexed)
                Positioned(
                  left: i * 22.0,
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Color.lerp(t.actionTint, t.water, i * .18),
                      shape: BoxShape.circle,
                      border: Border.all(color: t.canvas, width: 2),
                    ),
                    child: Text(
                      n.isEmpty ? '?' : n[0].toUpperCase(),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.action,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            names.join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: t.labelSecondary,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }
}

/// A number with its label on a soft tile ("₹4,700 spent").
class TravelStat extends StatelessWidget {
  const TravelStat({
    super.key,
    required this.value,
    required this.label,
    required this.color,
  });
  final String value, label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AscentTextStyles.value.copyWith(color: color),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: context.tokens.labelSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}
