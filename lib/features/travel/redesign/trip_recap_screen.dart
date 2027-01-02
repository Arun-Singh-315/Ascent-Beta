import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import 'travel_chrome.dart';

enum _RecapTab { highlights, money, share }

/// Pure Apple-white Trip Recap & Safe Share screen (`/travel/recap?id=`):
/// Harbor Navy boarding-pass recap hero + `Highlights | Money | Share` view.
/// **Zero leak guarantee:** never includes PNRs, Government IDs, or private
/// locked document numbers in shared text!
class TripRecapScreen extends ConsumerStatefulWidget {
  const TripRecapScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<TripRecapScreen> createState() => _TripRecapScreenState();
}

class _TripRecapScreenState extends ConsumerState<TripRecapScreen> {
  _RecapTab _tab = _RecapTab.highlights;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final bookings =
        ref.watch(tripBookingsProvider(widget.tripId)).value ?? const [];

    if (trip == null) {
      return const TravelPageShell(
        title: 'Recap',
        body: Center(child: Text('Trip not found.')),
      );
    }

    final dates = tripDisplayDates(trip, bookings);
    final route = tripRouteSummary(it);
    final dest = it.stops.isNotEmpty ? it.stops.first : trip.trip.name;
    final bills = trip.expenses.where((e) => e.kind != 'settlement').toList();
    final total = bills.fold<double>(0, (s, e) => s + e.amount);
    final byCat = <String, double>{};
    for (final b in bills) {
      final cat = (b.category ?? 'other').trim().isEmpty
          ? 'other'
          : b.category!.trim();
      byCat[cat] = (byCat[cat] ?? 0) + b.amount;
    }
    final topCats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final visitedStops = it.events.where((e) => e.isGpsLog).toList();
    final highlightStops = visitedStops.isNotEmpty ? visitedStops : it.events;
    final stays = splitTripBookings(bookings).stays;
    String money(double v) => formatTripMoney(v, currencyCode: it.currencyCode);
    final safeShareText = [
      '${trip.trip.name} (${it.purpose.label})',
      '${dates.primary}${route.isNotEmpty ? ' · $route' : ''}',
      if (it.cityChapters.isNotEmpty)
        'Cities: ${it.cityChapters.map((c) => c.city).join(' → ')}',
      if (stays.isNotEmpty)
        'Stays: ${stays.map((s) => s.row.title).join(', ')}',
      if (highlightStops.isNotEmpty)
        '${visitedStops.isNotEmpty ? 'Visited' : 'Highlights'}: ${highlightStops.take(5).map((e) => e.title).join(', ')}',
      'Shared safely via Ascent (no PNRs, GPS coordinates, bills, or private IDs included).',
    ].join('\n');

    return TravelPageShell(
      eyebrow: 'Trip Recap',
      title: trip.trip.name,
      scrollable: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // Harbor Navy boarding-pass recap hero.
          TravelHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpace.s6,
                  runSpacing: AppSpace.s4,
                  children: [
                    TravelHeroPill(
                      label: it.purpose.label,
                      icon: tripPurposeIcon(it.purpose),
                    ),
                    TravelHeroPill(label: dates.primary),
                  ],
                ),
                const SizedBox(height: AppSpace.s12),
                Text(
                  trip.trip.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.greeting.copyWith(color: tr.heroInk),
                ),
                const SizedBox(height: AppSpace.s12),
                TravelRouteArc(
                  fromLabel: it.startCity.trim().isEmpty
                      ? 'Home'
                      : it.startCity.trim(),
                  toLabel: it.onwardCity.trim().isNotEmpty
                      ? it.onwardCity.trim()
                      : dest,
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s14),
          AscentSegmentedControl<_RecapTab>(
            selected: _tab,
            onChanged: (v) {
              AscentHaptics.selectionClick();
              setState(() => _tab = v);
            },
            segments: const [
              AscentSegment(value: _RecapTab.highlights, label: 'Highlights'),
              AscentSegment(value: _RecapTab.money, label: 'Money'),
              AscentSegment(value: _RecapTab.share, label: 'Share'),
            ],
          ),
          const SizedBox(height: AppSpace.s14),

          TravelWhiteCard(
            padding: const EdgeInsets.all(AppSpace.s16),
            child: switch (_tab) {
              _RecapTab.highlights => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          label: 'Bookings',
                          value:
                              '${bookings.where((b) => !b.cancelled).length}',
                        ),
                      ),
                      Expanded(
                        child: _Stat(
                          label: visitedStops.isNotEmpty
                              ? 'Visited'
                              : it.purpose.scheduleLabel,
                          value: '${highlightStops.length}',
                        ),
                      ),
                      Expanded(
                        child: _Stat(label: 'Spent', value: money(total)),
                      ),
                    ],
                  ),
                  if (highlightStops.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s14),
                    Divider(height: 1, color: tr.line),
                    const SizedBox(height: AppSpace.s10),
                    for (final s in highlightStops.take(5))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(AppIcons.place, size: 15, color: t.action),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.label.copyWith(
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
              _RecapTab.money => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TOTAL SPENT',
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: t.labelSecondary,
                      letterSpacing: 0.9,
                    ),
                  ),
                  Text(
                    money(total),
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.bigNumber,
                    ).copyWith(color: t.label),
                  ),
                  Text(
                    '${bills.length} ${bills.length == 1 ? 'bill' : 'bills'} recorded',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                  if (topCats.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s14),
                    for (final e in topCats.take(5))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    e.key[0].toUpperCase() + e.key.substring(1),
                                    style: AscentTextStyles.label.copyWith(
                                      color: t.label,
                                    ),
                                  ),
                                ),
                                Text(
                                  money(e.value),
                                  style: AscentTextStyles.tabular(
                                    AscentTextStyles.label,
                                  ).copyWith(color: t.labelSecondary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            TravelMiniProgress(
                              value: total == 0 ? 0 : e.value / total,
                              height: 5,
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
              _RecapTab.share => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.shield, color: t.success, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Private IDs, PNRs & bills stay excluded.',
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s12),
                  Container(
                    padding: const EdgeInsets.all(AppSpace.s12),
                    decoration: BoxDecoration(
                      color: tr.wash,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tr.line),
                    ),
                    child: Text(
                      safeShareText,
                      style: AscentTextStyles.body.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.s16),
                  AscentButton.primary(
                    label: 'Share summary',
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(text: safeShareText),
                    ),
                  ),
                ],
              ),
            },
          ),
          const SizedBox(height: AppSpace.s20),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: AscentTextStyles.tabular(
            AscentTextStyles.nowTitle,
          ).copyWith(color: t.label),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      ],
    );
  }
}
