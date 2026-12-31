import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_sms.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/add_booking_screen.dart';
import '../v3/metro_ticket_scan_screen.dart';
import 'travel_chrome.dart';

/// Opens [app] on the trip's search when its link carries one, else the app
/// itself, else its website. Returns false if nothing on the phone could.
Future<bool> openBookingApp(
  BuildContext context,
  WidgetRef ref,
  BookingApp app,
) async {
  AscentHaptics.lightImpact();
  final apps = ref.read(openAppsProvider);
  final ok =
      (!app.filled && app.package != null && await apps.launch(app.package!)) ||
      await apps.view(app.uri, package: app.package);
  if (!ok && context.mounted) {
    AscentSnackBar.error(
      context,
      message: 'Couldn’t open ${app.name}. Is there a browser on this phone?',
    );
  }
  return ok;
}

/// Crystal-clear 2-path Booking & Ticket screen (`/travel/scan?id=&kind=&slot=`):
/// - **Path A — Already booked?** Add offline via PDF/photo, Manual entry,
///   Booking SMS paste, or Metro QR / Cab bill scanner.
/// - **Path B — Need to book?** Open trusted apps pre-filled with trip dates
///   and destination via [bookingApps].
class TripScanScreen extends ConsumerStatefulWidget {
  const TripScanScreen({
    super.key,
    required this.tripId,
    this.initialKind,
    this.slotKey,
    this.autoOpenIntake = false,
  });

  final String tripId;
  final String? initialKind;
  final String? slotKey;
  final bool autoOpenIntake;

  @override
  ConsumerState<TripScanScreen> createState() => _TripScanScreenState();
}

class _TripScanScreenState extends ConsumerState<TripScanScreen> {
  late BookFor _bookTab = switch (widget.initialKind) {
    'stay' => BookFor.stay,
    'flight' => BookFor.fly,
    'bus' => BookFor.bus,
    'cab' => BookFor.cab,
    _ => BookFor.train,
  };

  @override
  void initState() {
    super.initState();
    if (widget.autoOpenIntake) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final k = widget.initialKind == null
            ? null
            : BookingKind.from(widget.initialKind);
        _openBookingExtractor(k);
      });
    }
  }

  Future<void> _openBookingExtractor(
    BookingKind? kind, {
    bool startManual = false,
  }) async {
    final beforeCount =
        (ref.read(tripBookingsProvider(widget.tripId)).value ?? const [])
            .where((b) => !b.cancelled)
            .length;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddBookingScreen(
          tripId: widget.tripId,
          kind: kind,
          startManual: startManual,
        ),
      ),
    );
    if (!mounted) return;
    ref.invalidate(tripBookingsProvider(widget.tripId));
    final afterCount =
        (await ref.read(bookingServiceProvider).bookings(tripId: widget.tripId))
            .where((b) => !b.cancelled)
            .length;
    if (!mounted) return;
    if (afterCount > beforeCount) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _openMetroOrCab(TripTransitKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MetroTicketScanScreen(tripId: widget.tripId, initialKind: kind),
      ),
    );
    if (!mounted) return;
    ref.invalidate(tripBookingsProvider(widget.tripId));
  }

  Future<void> _launchBookingApp(BookingApp app) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Open ${app.name}?',
      content:
          app.note ?? 'Leaves Ascent to search availability on ${app.name}.',
      confirmLabel: 'Open app',
    );
    if (ok != true || !mounted) return;
    final opened = await openBookingApp(context, ref, app);
    if (!opened && mounted) {
      AscentSnackBar.error(context, message: 'Could not open ${app.name}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final parsedKind = widget.initialKind == null
        ? null
        : BookingKind.from(widget.initialKind);
    final label = switch (parsedKind) {
      BookingKind.stay => 'hotel voucher',
      BookingKind.flight => 'flight ticket',
      BookingKind.bus => 'bus ticket',
      BookingKind.metro => 'metro ticket',
      BookingKind.cab => 'cab receipt',
      _ => 'ticket or voucher',
    };

    final now = DateTime.now();
    final start = trip?.trip.startDay ?? now.add(const Duration(days: 1));
    final end = trip?.trip.endDay ?? start.add(const Duration(days: 1));
    final dest = it.stops.isNotEmpty ? it.stops.first : (trip?.trip.name ?? '');
    final apps = bookingApps(
      _bookTab,
      place: dest,
      from: it.startCity.trim().isEmpty ? null : it.startCity.trim(),
      start: start,
      end: end,
      india: !it.isInternational,
      people: trip?.people.length ?? 1,
    );

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Bookings',
      title: 'Add or book',
      scrollable: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // ── PATH 1: ALREADY BOOKED? ─────────────────────────────────────────
          const TravelSectionLabel(
            label: 'Already booked? Add offline',
            trailing: TravelTag(
              label: 'Private',
              icon: AppIcons.shield,
              tone: TravelTagTone.success,
            ),
          ),
          const SizedBox(height: AppSpace.s8),

          Container(
            decoration: BoxDecoration(
              color: tr.wash,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: t.action.withValues(alpha: 0.25),
                width: 1.2,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _ViewfinderPainter(
                        color: t.action.withValues(alpha: 0.38),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: t.action,
                              borderRadius: AppGeometry.roundedr12,
                            ),
                            child: Icon(
                              AppIcons.cameraAlt,
                              color: t.onAction,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: AppSpace.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Upload $label',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.label.copyWith(
                                    color: t.label,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'PDF, screenshot or SMS · read offline on device',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.s12),
                      AscentButton.primary(
                        label: 'Upload PDF / Photo / SMS',
                        onPressed: () {
                          AscentHaptics.lightImpact();
                          _openBookingExtractor(parsedKind);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s10),

          // Explicit alternative ways right underneath (crystal clear!).
          TravelWhiteCard(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: [
                TravelCompactRow(
                  icon: AppIcons.edit,
                  title: 'Enter manually',
                  subtitle: 'No PDF? Jump straight to the form',
                  trailingText: 'Form',
                  onTap: () =>
                      _openBookingExtractor(parsedKind, startManual: true),
                ),
                Divider(height: 1, color: tr.line),
                TravelCompactRow(
                  icon: AppIcons.directionsSubway,
                  title: 'Metro QR',
                  subtitle: 'City metro QR pass, PDF or confirmation SMS',
                  trailingText: 'Scan',
                  onTap: () => _openMetroOrCab(TripTransitKind.metro),
                ),
                Divider(height: 1, color: tr.line),
                TravelCompactRow(
                  icon: AppIcons.taxi,
                  title: 'Cab bill',
                  subtitle: 'Ride-share receipt or fare screenshot',
                  trailingText: 'Scan',
                  onTap: () => _openMetroOrCab(TripTransitKind.cab),
                ),
                Divider(height: 1, color: tr.line),
                Builder(
                  builder: (_) {
                    final sms = ref.watch(ticketSmsProvider);
                    final isOn = sms.isOn;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.s14,
                        vertical: AppSpace.s4,
                      ),
                      child: TravelSwitchRow(
                        title: 'Auto-read booking SMS',
                        subtitle:
                            'Spots train, flight & metro confirmations offline',
                        value: isOn,
                        onChanged: (v) async {
                          if (v) {
                            final ok = await sms.turnOn();
                            if (!ok && context.mounted) {
                              AscentSnackBar.show(
                                context,
                                message: 'SMS permission not granted.',
                              );
                            }
                          } else {
                            await sms.turnOff();
                          }
                          ref.invalidate(ticketSmsProvider);
                          if (mounted) setState(() {});
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s20),

          // ── PATH 2: NEED TO BOOK? ──────────────────────────────────────────
          const TravelSectionLabel(label: 'Need to book? Open an app'),
          const SizedBox(height: AppSpace.s8),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (final (kind, label, icon) in const [
                  (BookFor.train, 'Train', AppIcons.train),
                  (BookFor.fly, 'Flight', AppIcons.flight),
                  (BookFor.bus, 'Bus', AppIcons.bus),
                  (BookFor.stay, 'Stay', AppIcons.hotel),
                  (BookFor.cab, 'Cab', AppIcons.taxi),
                ]) ...[
                  if (kind != BookFor.train) const SizedBox(width: 6),
                  TravelQuickChip(
                    label: label,
                    icon: icon,
                    selected: _bookTab == kind,
                    onTap: () => setState(() => _bookTab = kind),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s8),

          TravelWhiteCard(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: [
                for (final (i, app) in apps.indexed) ...[
                  if (i > 0) Divider(height: 1, color: tr.line),
                  TravelCompactRow(
                    icon: AppIcons.arrowOutward,
                    title: app.name,
                    subtitle:
                        app.note ??
                        (app.filled
                            ? 'Pre-fills destination & dates'
                            : 'Opens booking search'),
                    trailingText: 'Open',
                    trailingColor: t.action,
                    onTap: () => _launchBookingApp(app),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: AppSpace.s16),
          TravelWhiteCard(
            tinted: true,
            padding: const EdgeInsets.all(AppSpace.s12),
            child: Row(
              children: [
                Icon(AppIcons.lock, size: 17, color: t.success),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'All uploaded tickets & IDs stay encrypted offline — zero cloud uploads.',
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s24),
        ],
      ),
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  const _ViewfinderPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 8.0;
    const len = 14.0;
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(const Offset(pad, pad + len), const Offset(pad, pad), p);
    canvas.drawLine(const Offset(pad, pad), const Offset(pad + len, pad), p);
    canvas.drawLine(
      Offset(size.width - pad - len, pad),
      Offset(size.width - pad, pad),
      p,
    );
    canvas.drawLine(
      Offset(size.width - pad, pad),
      Offset(size.width - pad, pad + len),
      p,
    );
    canvas.drawLine(
      Offset(pad, size.height - pad - len),
      Offset(pad, size.height - pad),
      p,
    );
    canvas.drawLine(
      Offset(pad, size.height - pad),
      Offset(pad + len, size.height - pad),
      p,
    );
    canvas.drawLine(
      Offset(size.width - pad - len, size.height - pad),
      Offset(size.width - pad, size.height - pad),
      p,
    );
    canvas.drawLine(
      Offset(size.width - pad, size.height - pad - len),
      Offset(size.width - pad, size.height - pad),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _ViewfinderPainter oldDelegate) =>
      oldDelegate.color != color;
}
