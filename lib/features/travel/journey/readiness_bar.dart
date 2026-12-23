import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../plan/book_box.dart';
import 'trip_readiness.dart';

/// Compact 4-stage momentum strip: shows exact completion percentage, stage
/// pills (`1. Basics · 2. Book · 3. Days · 4. Ready`), and what's left.
class TripReadinessBar extends StatelessWidget {
  const TripReadinessBar({super.key, required this.readiness, this.onStageTap});

  final TripReadiness readiness;
  final ValueChanged<TravelStage>? onStageTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final doneStages = readiness.stagesDone.values.where((v) => v).length;
    return Column(
      key: const ValueKey('trip_readiness_bar'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Trip readiness',
                style: AscentTextStyles.meta.copyWith(color: p.soft),
              ),
            ),
            Text(
              '$doneStages of 4 · ${readiness.percent}% complete',
              key: const ValueKey('trip_readiness_stat'),
              style: AscentTextStyles.meta.copyWith(
                color: readiness.isReady ? p.leafInk : p.honeyInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 6,
            value: (readiness.percent / 100).clamp(0.0, 1.0),
            backgroundColor: p.line,
            valueColor: AlwaysStoppedAnimation<Color>(
              readiness.isReady ? p.leaf : p.honey,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < TravelStage.values.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _StagePill(
                  index: i + 1,
                  stage: TravelStage.values[i],
                  done: readiness.stagesDone[TravelStage.values[i]] == true,
                  active: readiness.currentStage == TravelStage.values[i],
                  onTap: onStageTap == null
                      ? null
                      : () => onStageTap!(TravelStage.values[i]),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _StagePill extends StatelessWidget {
  const _StagePill({
    required this.index,
    required this.stage,
    required this.done,
    required this.active,
    this.onTap,
  });

  final int index;
  final TravelStage stage;
  final bool done;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final border = done
        ? p.leaf
        : active
        ? p.honey
        : p.line;
    final fg = done
        ? p.leafInk
        : active
        ? p.honeyInk
        : p.soft;
    final bg = done
        ? p.leaf.withValues(alpha: .12)
        : active
        ? p.honey.withValues(alpha: .10)
        : Colors.transparent;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Text(
          '$index. ${stage.label}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ),
    );
  }
}

/// One-tap launcher sheet to jump straight into pre-filled booking apps
/// (ConfirmTkt, IRCTC, ixigo, Google Flights, MakeMyTrip, Booking.com,
/// Airbnb, redBus, Uber, Ola, BookMyShow) without losing your trip context.
Future<void> showTravelAppsSheet(
  BuildContext context, {
  required String place,
  DateTime? start,
  DateTime? end,
  int people = 1,
}) {
  final now = DateTime.now();
  final s = start ?? now.add(const Duration(days: 7));
  final e = end ?? s.add(const Duration(days: 2));
  final sections = <(String, IconData, BookFor)>[
    ('Trains', AppIcons.train, BookFor.train),
    ('Flights', AppIcons.flight, BookFor.fly),
    ('Stays & Hotels', AppIcons.hotel, BookFor.stay),
    ('Events & Shows (BookMyShow)', AppIcons.ticket, BookFor.events),
    ('Buses', AppIcons.bus, BookFor.bus),
    ('Local Cabs', AppIcons.taxi, BookFor.cab),
  ];

  return showAscentSheet<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final p = ctx.travel;
        return Padding(
          key: const ValueKey('travel_apps_sheet'),
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s12,
            AppSpace.s16,
            AppSpace.s20,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            place.trim().isEmpty
                                ? 'Book in apps'
                                : 'Book for $place',
                            style: AscentTextStyles.nowTitle.copyWith(
                              color: p.ink,
                            ),
                          ),
                          Text(
                            'Opens directly in the app or pre-filled search',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.soft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(AppIcons.close, color: p.soft),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final (title, icon, kind) in sections) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 4),
                          child: Row(
                            children: [
                              Icon(icon, size: 15, color: p.soft),
                              const SizedBox(width: 6),
                              Text(
                                title.toUpperCase(),
                                style: AscentTextStyles.eyebrow.copyWith(
                                  color: p.soft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final app in bookingApps(
                          kind,
                          place: place.trim().isEmpty ? 'Delhi' : place.trim(),
                          start: s,
                          end: e,
                          india: true,
                          people: people,
                        ))
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              AscentHaptics.selectionClick();
                              Navigator.of(ctx).pop();
                              await openBookingApp(context, ref, app);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 4,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          app.name,
                                          style: AscentTextStyles.row.copyWith(
                                            color: p.ink,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (app.note != null)
                                          Text(
                                            app.note!,
                                            style: AscentTextStyles.meta
                                                .copyWith(color: p.soft),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    AppIcons.openInNew,
                                    size: 16,
                                    color: p.leafInk,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Divider(height: 1, color: p.line),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
