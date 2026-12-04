import 'dart:io';

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/shared_control_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_story.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/icon_tile.dart';
import 'travel_ui.dart';
import '../../shared/share/share_out.dart';

/// The end-of-trip story: how long, how many places, what it cost (in all
/// and per person), where the money went, a few photos and whether
/// everyone is even. Share it as text or close.
Future<void> showTripSummary(BuildContext context, TripView trip) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TripSummary(trip: trip),
      ),
    );

class TripSummary extends ConsumerWidget {
  const TripSummary({super.key, required this.trip});
  final TripView trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = context.glass.isDark;
    final photos = ref.watch(tripPhotosProvider(trip.id)).value ?? const [];
    final s = tripStats(trip, photos: photos.length);
    final settle = trip.settlements;
    final tint = travelTint(context);
    Widget stat(String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: AscentTextStyles.heroNumber.copyWith(
                  color: t.label,
                  fontSize: 30,
                ),
              ),
            ),
            Text(
              label,
              style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AscentButton.icon(
                  key: const ValueKey('summary_close'),
                  icon: AppIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  IconTile(icon: AppIcons.flightTakeoff, tint: tint, size: 64),
                  const SizedBox(height: AppSpace.s16),
                  Text(
                    trip.trip.name,
                    key: const ValueKey('summary_title'),
                    style: AscentTextStyles.greeting.copyWith(
                      color: t.label,
                      fontSize: 32,
                    ),
                  ),
                  if (tripDates(trip.trip.startDay, trip.trip.endDay)
                      case final d?)
                    Text(
                      d,
                      style: AscentTextStyles.row.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  const SizedBox(height: AppSpace.s20),
                  Row(
                    children: [
                      stat('${s.days}', s.days == 1 ? 'day' : 'days'),
                      const SizedBox(width: 10),
                      stat('${s.places}', s.places == 1 ? 'place' : 'places'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      stat(rupees(s.total), 'spent'),
                      const SizedBox(width: 10),
                      stat(rupees(s.perPerson), 'per person'),
                    ],
                  ),
                  if (s.topCategory != null) ...[
                    const SizedBox(height: AppSpace.s16),
                    Row(
                      children: [
                        IconTile(
                          icon: billIcon(s.topCategory!.name),
                          tint: KindTints.of(s.topCategory!.name, dark: dark),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Most went on ${s.topCategory!.label.toLowerCase()}',
                            style: AscentTextStyles.row.copyWith(
                              color: t.label,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (photos.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s20),
                    GridView.count(
                      crossAxisCount: 3,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        for (final p in photos.take(6))
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(p.path),
                              fit: BoxFit.cover,
                              cacheWidth: 360,
                              errorBuilder: (_, _, _) =>
                                  Container(color: t.recessed),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (trip.people.length > 1) ...[
                    const SizedBox(height: AppSpace.s20),
                    Container(
                      key: const ValueKey('summary_settle'),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: (settle.isEmpty ? t.success : t.warning)
                            .withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            settle.isEmpty
                                ? 'Everyone is even.'
                                : 'To settle up',
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          for (final x in settle)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${trip.nameOf(x.from)} pays '
                                '${x.to == trip.me?.id ? 'you' : trip.nameOf(x.to)} ${rupees(x.amount)}',
                                style: AscentTextStyles.row.copyWith(
                                  color: t.label,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AscentButton.outlined(
                      key: const ValueKey('summary_done'),
                      label: 'Done',
                      expanded: true,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: AscentButton.primary(
                      key: const ValueKey('summary_share'),
                      label: 'Share',
                      icon: AppIcons.iosShare,
                      expanded: true,
                      onPressed: () => showShareMenu(
                        context,
                        tripSummaryText(trip),
                        title: 'Share trip',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
