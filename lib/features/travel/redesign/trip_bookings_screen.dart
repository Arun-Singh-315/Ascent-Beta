import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import 'travel_chrome.dart';

/// Pure Apple-white Bookings & PDFs screen (`/travel/bookings?id=`):
/// Connected vertical route timeline (`Arrive → Stay → Depart`) + readiness bar.
class TripBookingsScreen extends ConsumerWidget {
  const TripBookingsScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final tr = context.travel;
    final trip = ref.watch(tripProvider(tripId)).value;
    final it = ref.watch(tripItineraryProvider(tripId));
    final bookings = ref.watch(tripBookingsProvider(tripId)).value ?? const [];
    final split = splitTripBookings(bookings);
    final city = it.stops.isNotEmpty
        ? it.stops.first
        : (trip?.trip.name ?? 'trip');
    final fmt = DateFormat('d MMM · h:mm a');
    final isOneDay =
        trip?.trip.startDay != null &&
        trip?.trip.endDay != null &&
        trip!.trip.startDay!.year == trip.trip.endDay!.year &&
        trip.trip.startDay!.month == trip.trip.endDay!.month &&
        trip.trip.startDay!.day == trip.trip.endDay!.day;
    final activeChapter = it.activeCityChapter;
    final stayNotNeeded =
        it.skippedStays.contains('own') ||
        (activeChapter != null && !activeChapter.needsStay) ||
        (isOneDay && split.stays.isEmpty);
    final stayDone = split.stays.isNotEmpty || stayNotNeeded;
    final sorted =
        (split.arrive != null ? 1 : 0) +
        (stayDone ? 1 : 0) +
        (split.depart != null ? 1 : 0);

    String legMeta(BookingView b) {
      final hasPdf = b.files.isNotEmpty;
      return [
        fmt.format(b.row.startAt),
        if (hasPdf) 'PDF saved offline' else 'No PDF attached',
      ].join(' · ');
    }

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Travel',
      title: 'Bookings & PDFs',
      scrollable: true,
      footer: AscentButton.primary(
        label: '+ Scan or add booking',
        onPressed: () => context.open('/travel/scan?id=$tripId'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // Journey progress hero strip.
          TravelWhiteCard(
            tinted: true,
            padding: const EdgeInsets.all(AppSpace.s14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$sorted of 3 journey slots ready',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.label.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    TravelTag(
                      label: sorted == 3 ? 'All set' : '${3 - sorted} left',
                      tone: sorted == 3
                          ? TravelTagTone.success
                          : TravelTagTone.warning,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                TravelMiniProgress(
                  value: sorted / 3,
                  color: sorted == 3 ? t.success : t.action,
                  height: 6,
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s12),

          // Crystal-clear 2-path action strip (`Already booked` vs `Need to book`).
          Row(
            children: [
              Expanded(
                child: TravelWhiteCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s10,
                    vertical: AppSpace.s10,
                  ),
                  onTap: () => context.open('/travel/scan?id=$tripId'),
                  child: Row(
                    children: [
                      Icon(AppIcons.filePdf, size: 17, color: t.action),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Upload / manual',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.s8),
              Expanded(
                child: TravelWhiteCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s10,
                    vertical: AppSpace.s10,
                  ),
                  onTap: () async {
                    final ok = await AscentDialog.confirm(
                      context: context,
                      title: 'Browse booking apps?',
                      content:
                          'See trusted apps pre-filled with your trip dates and destination.',
                      confirmLabel: 'Show apps',
                    );
                    if (ok == true && context.mounted) {
                      context.open('/travel/scan?id=$tripId');
                    }
                  },
                  child: Row(
                    children: [
                      Icon(AppIcons.arrowOutward, size: 17, color: t.action),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Need to book?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: AppSpace.s16),
          const TravelSectionLabel(label: 'Route timeline'),
          const SizedBox(height: AppSpace.s10),

          _SlotRailCard(
            label: 'ARRIVE',
            icon: AppIcons.train,
            title: split.arrive?.row.title ?? 'Getting to $city',
            subtitle: split.arrive != null
                ? legMeta(split.arrive!)
                : 'Not added yet — tap to upload or scan',
            done: split.arrive != null,
            hasPdf: split.arrive?.files.isNotEmpty ?? false,
            isLast: false,
            onTap: () => split.arrive != null
                ? context.open('/travel/booking?id=${split.arrive!.id}')
                : context.open('/travel/new?id=$tripId&step=arrive'),
          ),
          if (split.stays.isEmpty)
            _SlotRailCard(
              label: 'STAY',
              icon: AppIcons.hotel,
              title: stayNotNeeded
                  ? (isOneDay
                        ? 'Day trip · No stay needed'
                        : 'Staying with family / host')
                  : 'Stay in $city',
              subtitle: stayNotNeeded
                  ? 'No hotel booking required'
                  : 'Not added yet — tap to add one or more stays',
              done: stayDone,
              hasPdf: false,
              isLast: false,
              onTap: () => context.open('/travel/new?id=$tripId&step=stay'),
            )
          else
            for (final (idx, stay) in split.stays.indexed)
              _SlotRailCard(
                label: split.stays.length > 1 ? 'STAY ${idx + 1}' : 'STAY',
                icon: AppIcons.hotel,
                title: stay.row.title,
                subtitle: legMeta(stay),
                done: true,
                hasPdf: stay.files.isNotEmpty,
                isLast: false,
                onTap: () => context.open('/travel/booking?id=${stay.id}'),
              ),
          _SlotRailCard(
            label: it.onwardCity.trim().isNotEmpty ? 'ONWARD' : 'DEPART',
            icon: AppIcons.flight,
            title:
                split.depart?.row.title ??
                (it.onwardCity.trim().isNotEmpty
                    ? 'Onward to ${it.onwardCity.trim()}'
                    : 'Leaving $city'),
            subtitle: split.depart != null
                ? legMeta(split.depart!)
                : 'Not added yet — tap to upload or scan',
            done: split.depart != null,
            hasPdf: split.depart?.files.isNotEmpty ?? false,
            isLast: true,
            onTap: () => split.depart != null
                ? context.open('/travel/booking?id=${split.depart!.id}')
                : context.open('/travel/new?id=$tripId&step=depart'),
          ),

          if (split.extras.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s18),
            const TravelSectionLabel(label: 'More legs & rides'),
            const SizedBox(height: AppSpace.s8),
            TravelWhiteCard(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
              child: Column(
                children: [
                  for (final (i, b) in split.extras.indexed) ...[
                    if (i > 0) Divider(height: 1, color: tr.line),
                    TravelCompactRow(
                      icon: AppIcons.directionsSubway,
                      title: b.row.title,
                      subtitle: legMeta(b),
                      trailingText: 'Open',
                      onTap: () => context.open('/travel/booking?id=${b.id}'),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s20),
        ],
      ),
    );
  }
}

class _SlotRailCard extends StatelessWidget {
  const _SlotRailCard({
    required this.label,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.hasPdf,
    required this.isLast,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final bool hasPdf;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                const SizedBox(height: 16),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? t.success : tr.card,
                    border: Border.all(
                      color: done ? t.success : t.action,
                      width: 2.2,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: done ? t.success.withValues(alpha: 0.4) : tr.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.s10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpace.s10),
              child: TravelWhiteCard(
                padding: const EdgeInsets.all(AppSpace.s14),
                borderColor: done ? t.success.withValues(alpha: 0.4) : null,
                onTap: onTap,
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: done
                            ? t.success.withValues(alpha: 0.12)
                            : t.actionTint,
                        borderRadius: AppGeometry.roundedr12,
                      ),
                      child: Icon(
                        done ? AppIcons.checkCircle : icon,
                        color: done ? t.success : t.action,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: done ? t.success : t.action,
                              letterSpacing: 0.9,
                            ),
                          ),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.label.copyWith(
                              color: t.label,
                            ),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (done) ...[
                      const SizedBox(width: AppSpace.s6),
                      TravelTag(
                        label: hasPdf ? 'PDF' : 'Saved',
                        tone: hasPdf
                            ? TravelTagTone.success
                            : TravelTagTone.neutral,
                      ),
                    ] else
                      Icon(
                        AppIcons.chevronRight,
                        color: t.labelTertiary,
                        size: 20,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
