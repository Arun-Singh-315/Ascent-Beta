import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_slot_truth.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../booking/add_booking_screen.dart';
import '../v3/metro_ticket_scan_screen.dart';
import 'travel_chrome.dart';

/// Streamlined Bookings & PDFs screen (`/travel/bookings?id=`):
/// - Uses shared [isStaySorted] & [bookingNeedsPdf] truth so it always agrees
///   with Home, Cockpit, and Checklists.
/// - Tapping an empty slot opens [AddBookingScreen] directly (never bounces
///   back through the 4-chapter setup wizard).
/// - One clean `+ Add booking` sheet replaces redundant duplicate cards.
class TripBookingsScreen extends ConsumerWidget {
  const TripBookingsScreen({super.key, required this.tripId});
  final String tripId;

  Future<void> _openAddDirect(
    BuildContext context,
    WidgetRef ref, {
    BookingKind? kind,
    bool startManual = false,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AddBookingScreen(
          tripId: tripId,
          kind: kind,
          startManual: startManual,
        ),
      ),
    );
    ref.invalidate(tripBookingsProvider(tripId));
  }

  Future<void> _openAddMenu(BuildContext context, WidgetRef ref) async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Add booking',
      actions: const [
        AscentAction('pdf', 'Upload PDF, photo or SMS', AppIcons.filePdf),
        AscentAction('manual', 'Enter manually', AppIcons.edit),
        AscentAction('metro', 'Scan metro QR', AppIcons.directionsSubway),
        AscentAction('cab', 'Scan cab receipt', AppIcons.taxi),
        AscentAction('apps', 'Open booking app', AppIcons.arrowOutward),
      ],
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'pdf':
        await _openAddDirect(context, ref);
      case 'manual':
        await _openAddDirect(context, ref, startManual: true);
      case 'metro':
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => MetroTicketScanScreen(
              tripId: tripId,
              initialKind: TripTransitKind.metro,
            ),
          ),
        );
        ref.invalidate(tripBookingsProvider(tripId));
      case 'cab':
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => MetroTicketScanScreen(
              tripId: tripId,
              initialKind: TripTransitKind.cab,
            ),
          ),
        );
        ref.invalidate(tripBookingsProvider(tripId));
      case 'apps':
        context.open('/travel/scan?id=$tripId');
    }
  }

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
    final isOneDay = isSameCalendarDayTrip(
      trip?.trip.startDay,
      trip?.trip.endDay,
    );
    final stayDone = isStaySorted(
      it: it,
      stays: split.stays,
      isOneDay: isOneDay,
    );
    final stayNotNeeded = split.stays.isEmpty && stayDone;
    final sorted =
        (split.arrive != null ? 1 : 0) +
        (stayDone ? 1 : 0) +
        (split.depart != null ? 1 : 0);

    String legMeta(BookingView b) {
      final hasPdf = b.files.isNotEmpty;
      final needsPdf = bookingNeedsPdf(b);
      return [
        fmt.format(b.row.startAt),
        if ((b.row.ref ?? '').trim().isNotEmpty) 'Ref ${b.row.ref!.trim()}',
        if (hasPdf) 'PDF ✓' else if (needsPdf) 'No PDF yet' else 'Saved',
      ].join(' · ');
    }

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Travel',
      title: 'Bookings & PDFs',
      scrollable: true,
      footer: AscentButton.primary(
        key: const ValueKey('bookings_add_btn'),
        label: '+ Add booking',
        onPressed: () => _openAddMenu(context, ref),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // Compact journey progress strip.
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
                        '$sorted of 3 journey slots sorted',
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

          const SizedBox(height: AppSpace.s16),
          const TravelSectionLabel(label: 'Journey timeline'),
          const SizedBox(height: AppSpace.s10),

          _SlotRailCard(
            label: 'ARRIVE',
            icon: AppIcons.train,
            title: split.arrive?.row.title ?? 'Getting to $city',
            subtitle: split.arrive != null
                ? legMeta(split.arrive!)
                : 'Not added yet — tap to add ticket',
            done: split.arrive != null,
            hasPdf: split.arrive?.files.isNotEmpty ?? false,
            needsPdf: split.arrive != null && bookingNeedsPdf(split.arrive!),
            isLast: false,
            onTap: () => split.arrive != null
                ? context.open('/travel/booking?id=${split.arrive!.id}')
                : _openAddDirect(context, ref),
          ),
          if (split.stays.isEmpty)
            _SlotRailCard(
              label: 'STAY',
              icon: AppIcons.hotel,
              title: stayNotNeeded
                  ? stayNotNeededTitle(it: it, isOneDay: isOneDay)
                  : 'Stay in $city',
              subtitle: stayNotNeeded
                  ? 'No hotel PDF needed'
                  : 'Tap to add hotel, or mark own stay',
              done: stayDone,
              hasPdf: false,
              needsPdf: false,
              isLast: false,
              onTap: () => _openAddDirect(
                context,
                ref,
                kind: BookingKind.stay,
                startManual: true,
              ),
              inlineAction: stayNotNeeded
                  ? null
                  : TravelQuickChip(
                      key: const ValueKey('bookings_own_stay_chip'),
                      label: 'Family / host',
                      icon: AppIcons.home,
                      onTap: () async {
                        final notifier = ref.read(
                          tripItineraryProvider(tripId).notifier,
                        );
                        await notifier.toggleStaySkip('own');
                        await notifier.setStepSkipped('stay', skipped: true);
                        AscentHaptics.selectionClick();
                      },
                    ),
            )
          else ...[
            for (final (idx, stay) in split.stays.indexed)
              _SlotRailCard(
                label: split.stays.length > 1 ? 'STAY ${idx + 1}' : 'STAY',
                icon: AppIcons.hotel,
                title: stay.row.title,
                subtitle: legMeta(stay),
                done: true,
                hasPdf: stay.files.isNotEmpty,
                needsPdf: bookingNeedsPdf(stay),
                isLast: false,
                onTap: () => context.open('/travel/booking?id=${stay.id}'),
              ),
            Padding(
              padding: const EdgeInsets.only(left: 34, bottom: AppSpace.s10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TravelQuickChip(
                  label: '+ Add another stay',
                  icon: AppIcons.hotel,
                  onTap: () => _openAddDirect(
                    context,
                    ref,
                    kind: BookingKind.stay,
                    startManual: true,
                  ),
                ),
              ),
            ),
          ],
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
                : 'Not added yet — tap to add return',
            done: split.depart != null,
            hasPdf: split.depart?.files.isNotEmpty ?? false,
            needsPdf: split.depart != null && bookingNeedsPdf(split.depart!),
            isLast: true,
            onTap: () => split.depart != null
                ? context.open('/travel/booking?id=${split.depart!.id}')
                : _openAddDirect(context, ref),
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
    required this.needsPdf,
    required this.isLast,
    required this.onTap,
    this.inlineAction,
  });

  final String label;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final bool hasPdf;
  final bool needsPdf;
  final bool isLast;
  final VoidCallback onTap;
  final Widget? inlineAction;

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
                borderColor: done
                    ? (needsPdf
                          ? t.warning.withValues(alpha: 0.45)
                          : t.success.withValues(alpha: 0.4))
                    : null,
                onTap: onTap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                            label: hasPdf
                                ? 'PDF'
                                : needsPdf
                                ? 'No PDF'
                                : 'Saved',
                            tone: hasPdf
                                ? TravelTagTone.success
                                : needsPdf
                                ? TravelTagTone.warning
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
                    if (inlineAction != null) ...[
                      const SizedBox(height: AppSpace.s8),
                      inlineAction!,
                    ],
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
