import 'package:flutter/material.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_resume.dart';
import '../../../shared/icons/app_icons.dart';
import '../../travel/bill_sheet.dart' show showBillSheet;
import '../../travel/travel_ui.dart' show rupees, tripDates;

/// Rich, bordered Travel card inside the Home header.
class InformativeTravelHeaderCard extends StatelessWidget {
  const InformativeTravelHeaderCard({
    super.key,
    required this.rimColor,
    required this.trip,
    required this.pendingSummary,
    required this.itinerary,
    required this.bookings,
    required this.isLive,
    required this.now,
    required this.onOpen,
    required this.onDismiss,
  });

  final Color rimColor;
  final TripView trip;
  final TripPendingSummary pendingSummary;
  final TripItinerary? itinerary;
  final List<BookingView> bookings;
  final bool isLive;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    final tripDays = trip.trip.startDay == null
        ? 0
        : (trip.trip.endDay == null
              ? 1
              : (calendarDays(trip.trip.startDay!, trip.trip.endDay!) + 1)
                    .clamp(1, 366));
    final count = trip.people.length;
    final isIntl = itinerary?.isInternational ?? false;
    final meta = [
      if (dates != null && dates.isNotEmpty)
        tripDays > 0
            ? '$dates ($tripDays ${tripDays == 1 ? 'day' : 'days'})'
            : dates,
      if (count == 1) 'Just you' else if (count > 1) '$count going',
      if (isIntl) 'Intl',
    ].join(' · ');
    final routeLine =
        itinerary != null &&
            itinerary!.routeCities.length >= 2 &&
            itinerary!.routeLine.toLowerCase() != trip.trip.name.toLowerCase()
        ? itinerary!.routeLine
        : null;
    final billCount = trip.expenses.where((e) => e.kind == 'expense').length;
    final docCount = bookings
        .where((b) => !b.cancelled && isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final pdfCount = bookings
        .where((b) => !b.cancelled && !isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final summaryParts = <String>[
      if (billCount > 0)
        '${rupees(trip.total)} ($billCount ${billCount == 1 ? 'bill' : 'bills'})'
      else
        'No bills yet',
      '$pdfCount ${pdfCount == 1 ? 'PDF' : 'PDFs'}',
      if (docCount > 0) '$docCount ${docCount == 1 ? 'doc' : 'docs'}',
    ];
    final resume = resolveTripResume(
      trip: trip,
      bookings: bookings,
      itinerary: itinerary,
      isLive: isLive,
    );
    final pending = !isLive && !pendingSummary.allClear;
    final badgeText = isLive
        ? 'Live'
        : pending
        ? '${pendingSummary.totalPending} left'
        : 'Ready';
    final badgeColor = isLive
        ? CalmBluePalette.glassStatusLive
        : pending
        ? CalmBluePalette.glassStatusPending
        : CalmBluePalette.glassStatusReady;

    return InkWell(
      key: const ValueKey('home_header_travel_card'),
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: rimColor.withValues(alpha: 0.72), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isLive
                        ? 'TRIP · ${(trip.dayLabel(now) ?? 'LIVE NOW').toUpperCase()}'
                        : 'TRIP · ${(tripWhenShort(trip, now) ?? 'PLANNED').toUpperCase()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 10.2,
                      letterSpacing: 0.85,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: badgeColor.withValues(alpha: 0.45),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    badgeText,
                    style: AscentTextStyles.meta.copyWith(
                      color: badgeColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onDismiss,
                  child: Icon(AppIcons.close, size: 14, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.trip.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: ink,
                          fontSize: 15.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (routeLine != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          routeLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 11.2,
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: ink.withValues(alpha: 0.88),
                            fontSize: 11.8,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  pending ? 'Finish ›' : 'Open ›',
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (!isLive && resume.badges.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                children: [
                  for (final b in resume.badges)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: b.done
                            ? CalmBluePalette.glassStatusReady.withValues(
                                alpha: 0.16,
                              )
                            : b.skipped
                            ? CalmBluePalette.glassHeaderTileIdle
                            : CalmBluePalette.glassStatusPending.withValues(
                                alpha: 0.12,
                              ),
                        borderRadius: BorderRadius.circular(6),
                        border: b.skipped
                            ? Border.all(
                                color: rimColor.withValues(alpha: 0.35),
                                width: 0.8,
                              )
                            : null,
                      ),
                      child: Text(
                        b.done
                            ? '${b.label} ✓'
                            : b.skipped
                            ? '${b.label} · ${b.label == 'Hotel' ? 'Own stay' : 'Skipped'}'
                            : '${b.label} pending',
                        style: AscentTextStyles.meta.copyWith(
                          color: b.done
                              ? CalmBluePalette.glassStatusReady
                              : b.skipped
                              ? soft
                              : CalmBluePalette.glassStatusPending,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Text(
              summaryParts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: soft,
                fontSize: 11.4,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                _TripCardActionPill(
                  icon: AppIcons.add,
                  label: 'Bill',
                  rimColor: rimColor,
                  onTap: () => showBillSheet(context, tripId: trip.id),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.description,
                  label: 'Docs',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/docs?id=${trip.id}'),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.ticket,
                  label: 'Bookings',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/bookings?id=${trip.id}'),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.checklist,
                  label: 'Checklist',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/checklist?id=${trip.id}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TripCardActionPill extends StatelessWidget {
  const _TripCardActionPill({
    required this.icon,
    required this.label,
    required this.rimColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color rimColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6.5, horizontal: 4),
          decoration: BoxDecoration(
            color: CalmBluePalette.glassHeaderTileIdle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: rimColor.withValues(alpha: 0.48),
              width: 0.9,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: ink),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
