import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_screen.dart' show openOriginalTicket;
import '../travel_ui.dart';
import 'travel_v2_widgets.dart';

enum BookingSlotKind { outbound, returnLeg, stay, cabs, passes }

/// Computes which required booking slots are missing and which saved bookings
/// are missing an offline PDF file. Reused by both Bookings v2 and Trip Home.
class TripBookingStatus {
  const TripBookingStatus({
    required this.outbound,
    this.middleLegs = const [],
    required this.returnLeg,
    required this.stay,
    this.allStays = const [],
    required this.cabs,
    required this.passes,
    required this.needsStay,
    required this.missingPdf,
    required this.totalFare,
    required this.pdfCount,
  });

  final BookingView? outbound;
  final List<BookingView> middleLegs;
  final BookingView? returnLeg;
  final BookingView? stay;
  final List<BookingView> allStays;
  final List<BookingView> cabs;
  final List<BookingView> passes;
  final bool needsStay;
  final List<BookingView> missingPdf;
  final double totalFare;
  final int pdfCount;

  int get requiredTotal => needsStay ? 3 : 2;
  int get requiredDone =>
      (outbound != null ? 1 : 0) +
      (returnLeg != null ? 1 : 0) +
      (needsStay && stay != null ? 1 : 0);
  bool get allBooked => requiredDone == requiredTotal;
  bool get hasAnyMissing => !allBooked || missingPdf.isNotEmpty;

  String pendingSummaryLine() {
    final missing = <String>[
      if (outbound == null) 'Outbound',
      if (returnLeg == null) 'Return',
      if (needsStay && stay == null) 'Stay',
    ];
    if (missing.isEmpty && missingPdf.isNotEmpty) {
      return '${missingPdf.length} ticket ${missingPdf.length == 1 ? 'PDF' : 'PDFs'} missing';
    }
    if (missing.isEmpty) return 'All booked';
    return 'Book ${missing.join(' & ')} ASAP';
  }

  /// Calm informative line for Home Header & Travel summaries, e.g.
  /// "1 of 3 booked · Return & Stay pending" or "All booked · 1 PDF missing".
  String conciseStatusLine() {
    final missing = <String>[
      if (outbound == null) 'Outbound',
      if (returnLeg == null) 'Return',
      if (needsStay && stay == null) 'Stay',
    ];
    if (missing.isEmpty && missingPdf.isEmpty) return 'All booked · Ready to go';
    if (missing.isEmpty) {
      return 'All booked · ${missingPdf.length} ${missingPdf.length == 1 ? 'PDF' : 'PDFs'} missing';
    }
    final pdf = missingPdf.isNotEmpty
        ? ' · ${missingPdf.length} ${missingPdf.length == 1 ? 'PDF' : 'PDFs'} missing'
        : '';
    return '$requiredDone of $requiredTotal booked · ${missing.join(' & ')} pending$pdf';
  }

  static TripBookingStatus of(TripView trip, List<BookingView> bookings) {
    final active = bookings.where((b) => !b.cancelled).toList()
      ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
    final journeys = active
        .where(
          (b) =>
              b.kind == BookingKind.train ||
              b.kind == BookingKind.flight ||
              b.kind == BookingKind.bus,
        )
        .toList();
    final stays = active.where((b) => b.kind == BookingKind.stay).toList();
    final cabs = active.where((b) => b.kind == BookingKind.cab).toList();
    final passes = active.where((b) => b.kind == BookingKind.other).toList();

    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final nights = start != null && end != null
        ? end.difference(start).inDays.clamp(0, 365)
        : 0;

    final outbound = journeys.isNotEmpty ? journeys.first : null;
    final returnLeg = journeys.length >= 2 ? journeys.last : null;
    final middleLegs = journeys.length > 2
        ? journeys.sublist(1, journeys.length - 1)
        : const <BookingView>[];
    final stay = stays.isNotEmpty ? stays.first : null;
    final missingPdf = [
      for (final b in active)
        if (b.files.isEmpty &&
            (b.kind == BookingKind.train ||
                b.kind == BookingKind.flight ||
                b.kind == BookingKind.bus ||
                b.kind == BookingKind.stay))
          b,
    ];
    final totalFare = active.fold<double>(
      0,
      (sum, b) => sum + (b.row.price ?? 0),
    );
    final pdfCount = active.fold<int>(0, (sum, b) => sum + b.files.length);

    final flexibleDates = start == null || end == null;
    return TripBookingStatus(
      outbound: outbound,
      middleLegs: middleLegs,
      returnLeg: returnLeg,
      stay: stay,
      allStays: stays,
      cabs: cabs,
      passes: passes,
      // Keep Stay visible even when dates were skipped in Basics.
      needsStay: flexibleDates || nights > 0,
      missingPdf: missingPdf,
      totalFare: totalFare,
      pdfCount: pdfCount,
    );
  }
}

/// Screen 3 of 7 — Guided Bookings (`2 of 4`), zero bottom popups:
/// - Main Bookings page lists clear requirements, warm `Almost booked` nudges
///   when anything is skipped or missing a PDF, and rich `You're all booked`
///   summary with inline `PDF ›`.
/// - Tapping any requirement pushes a calm focused screen (`Book now` /
///   `Already booked` / `Skip`).
/// - Tapping `Book now` pushes a full-page `Where to book?` screen with flat
///   `App` (launches app or falls back to Play Store) & `Web` buttons.
class TripBookingsV2Screen extends ConsumerWidget {
  const TripBookingsV2Screen({super.key, required this.tripId});
  final String tripId;

  String _dateChip(TripView t) {
    final s = t.trip.startDay;
    final e = t.trip.endDay;
    if (s == null) return t.trip.name;
    if (e == null || e == s) {
      return '${t.trip.name} · ${DateFormat('d MMM').format(s)}';
    }
    return s.month == e.month
        ? '${t.trip.name} · ${s.day}–${DateFormat('d MMM').format(e)}'
        : '${t.trip.name} · ${DateFormat('d MMM').format(s)} – ${DateFormat('d MMM').format(e)}';
  }

  void _openSlot(
    BuildContext context,
    TripView trip,
    TripBookingStatus status,
    BookingSlotKind slot,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _SingleBookingScreen(trip: trip, status: status, slot: slot),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final tripAsync = ref.watch(tripProvider(tripId));
    final trip = tripAsync.value;
    final bookings = ref.watch(tripBookingsProvider(tripId)).value ?? const [];
    if (trip == null) {
      if (tripId.isEmpty || (!tripAsync.isLoading && tripAsync.hasValue)) {
        return Scaffold(
          backgroundColor: p.page,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Trip not found',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.cardTitle.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This trip may have been deleted or the link is incomplete.',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.meta.copyWith(color: p.soft),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(AppIcons.arrowBack, size: 16),
                      label: const Text('Go back'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Scaffold(
        backgroundColor: p.page,
        body: const SafeArea(child: Center(child: CircularProgressIndicator())),
      );
    }

    final status = TripBookingStatus.of(trip, bookings);
    final nextSlot = status.outbound == null
        ? BookingSlotKind.outbound
        : status.returnLeg == null
        ? BookingSlotKind.returnLeg
        : (status.needsStay && status.stay == null)
        ? BookingSlotKind.stay
        : null;

    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final nights = start != null && end != null
        ? end.difference(start).inDays.clamp(0, 365)
        : 0;

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: 'Trip',
              onBack: () => Navigator.of(context).maybePop(),
              centerLabel: _dateChip(trip),
              trailingText: '2 of 4',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s8,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status.allBooked && status.missingPdf.isEmpty
                                  ? 'You\'re all booked'
                                  : status.requiredDone == 0
                                  ? 'Bookings'
                                  : 'Almost booked',
                              style: AscentTextStyles.screenTitle.copyWith(
                                color: p.ink,
                                fontSize: 27,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              status.allBooked && status.missingPdf.isEmpty
                                  ? '${trip.trip.name} is locked in — everything works offline.'
                                  : status.requiredDone == 0
                                  ? '${status.requiredTotal} things to lock for this trip. Tap any to begin.'
                                  : '${status.pendingSummaryLine()} so ${trip.trip.name} feels sorted.',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.soft,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (status.requiredDone > 0) ...[
                        const SizedBox(width: 8),
                        TravelV2Button(
                          '+ Add',
                          compact: true,
                          primary: false,
                          onTap: () => context.open(
                            '/travel/add-booking?trip=${trip.id}',
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  if (status.requiredDone > 0) ...[
                    TravelV2Card(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      borderColor: status.allBooked
                          ? p.leaf.withValues(alpha: .48)
                          : p.line,
                      child: Row(
                        children: [
                          _StatCell(
                            value:
                                '${status.requiredDone} / ${status.requiredTotal}',
                            label: 'Booked',
                            highlight: status.allBooked,
                          ),
                          _StatCell(
                            value: status.totalFare > 0
                                ? rupees(status.totalFare)
                                : '—',
                            label: 'Total fare',
                          ),
                          _StatCell(
                            value:
                                '${status.pdfCount} ${status.pdfCount == 1 ? 'PDF' : 'PDFs'}',
                            label: 'Saved offline',
                            last: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Warm Personal Nudge section for skipped bookings / missing PDFs
                  if (status.requiredDone > 0 && status.hasAnyMissing) ...[
                    TravelV2SectionLabel('Needs attention', amber: true),
                    TravelV2Card(
                      borderColor: p.honeyInk.withValues(alpha: .42),
                      child: Column(
                        children: [
                          if (status.outbound == null)
                            _MissingRow(
                              icon: AppIcons.train,
                              title: 'Outbound journey',
                              subtitle: start != null
                                  ? 'Book ASAP for ${DateFormat('EEE d MMM').format(start)}'
                                  : 'Not booked yet',
                              cta: 'Book ›',
                              onTap: () => _openSlot(
                                context,
                                trip,
                                status,
                                BookingSlotKind.outbound,
                              ),
                            ),
                          if (status.returnLeg == null)
                            _MissingRow(
                              icon: AppIcons.train,
                              title: 'Return journey',
                              subtitle: end != null
                                  ? 'Book ASAP for ${DateFormat('EEE d MMM').format(end)}'
                                  : 'Not booked yet',
                              cta: 'Book ›',
                              onTap: () => _openSlot(
                                context,
                                trip,
                                status,
                                BookingSlotKind.returnLeg,
                              ),
                            ),
                          if (status.needsStay && status.stay == null)
                            _MissingRow(
                              icon: AppIcons.hotel,
                              title:
                                  'Stay · $nights ${nights == 1 ? 'night' : 'nights'}',
                              subtitle: start != null && end != null
                                  ? 'Book ASAP for ${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(end)}'
                                  : 'Not booked yet',
                              cta: 'Book ›',
                              onTap: () => _openSlot(
                                context,
                                trip,
                                status,
                                BookingSlotKind.stay,
                              ),
                            ),
                          for (final m in status.missingPdf)
                            _MissingRow(
                              icon: AppIcons.description,
                              title: m.row.title,
                              subtitle: 'Attach PDF to keep offline',
                              cta: 'Attach ›',
                              outlined: true,
                              onTap: () => _attachPdfToBooking(context, ref, m),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Initial Needs Booking checklist when 0 booked
                  if (status.requiredDone == 0) ...[
                    TravelV2SectionLabel(
                      'Needs booking',
                      trailing: '0 of ${status.requiredTotal} done',
                    ),
                    TravelV2Card(
                      child: Column(
                        children: [
                          _ReqRow(
                            icon: AppIcons.train,
                            title: 'Outbound journey',
                            subtitle: start != null
                                ? '${DateFormat('EEE d MMM').format(start)} · ${trip.people.length} going'
                                : '${trip.people.length} travellers',
                            onTap: () => _openSlot(
                              context,
                              trip,
                              status,
                              BookingSlotKind.outbound,
                            ),
                          ),
                          _ReqRow(
                            icon: AppIcons.train,
                            title: 'Return journey',
                            subtitle: end != null
                                ? '${DateFormat('EEE d MMM').format(end)} · ${trip.people.length} going'
                                : '${trip.people.length} travellers',
                            onTap: () => _openSlot(
                              context,
                              trip,
                              status,
                              BookingSlotKind.returnLeg,
                            ),
                          ),
                          if (status.needsStay)
                            _ReqRow(
                              icon: AppIcons.hotel,
                              title:
                                  'Stay · $nights ${nights == 1 ? 'night' : 'nights'}',
                              subtitle: start != null && end != null
                                  ? '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(end)} · ${trip.people.length} guests'
                                  : '${trip.people.length} guests',
                              onTap: () => _openSlot(
                                context,
                                trip,
                                status,
                                BookingSlotKind.stay,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Saved Journey section (boarding-pass style)
                  if (status.outbound != null || status.returnLeg != null) ...[
                    TravelV2SectionLabel(
                      'Journey',
                      trailing:
                          status.outbound != null && status.returnLeg != null
                          ? 'Round trip ✓'
                          : '1 of 2 saved',
                    ),
                    if (status.outbound != null) ...[
                      TravelV2BoardingCard(
                        booking: status.outbound!,
                        badge: 'Outbound · ${status.outbound!.kind.name}',
                        onTap: () => context.open(
                          '/travel/booking?id=${status.outbound!.id}',
                        ),
                        onOpenPdf: status.outbound!.files.isNotEmpty
                            ? () => openOriginalTicket(
                                context,
                                ref,
                                status.outbound!.files.first,
                              )
                            : null,
                      ),
                      const SizedBox(height: 10),
                    ],
                    for (final mid in status.middleLegs) ...[
                      TravelV2BoardingCard(
                        booking: mid,
                        badge: 'Connecting · ${mid.kind.name}',
                        onTap: () => context.open('/travel/booking?id=${mid.id}'),
                        onOpenPdf: mid.files.isNotEmpty
                            ? () => openOriginalTicket(
                                context,
                                ref,
                                mid.files.first,
                              )
                            : null,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (status.returnLeg != null) ...[
                      TravelV2BoardingCard(
                        booking: status.returnLeg!,
                        badge: 'Return · ${status.returnLeg!.kind.name}',
                        onTap: () => context.open(
                          '/travel/booking?id=${status.returnLeg!.id}',
                        ),
                        onOpenPdf: status.returnLeg!.files.isNotEmpty
                            ? () => openOriginalTicket(
                                context,
                                ref,
                                status.returnLeg!.files.first,
                              )
                            : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],

                  // Saved Stays section (multi-city ready!)
                  if (status.allStays.isNotEmpty) ...[
                    TravelV2SectionLabel(
                      status.allStays.length == 1
                          ? 'Stay'
                          : 'Stays (${status.allStays.length})',
                      trailing: 'Confirmed ✓',
                    ),
                    for (final s in status.allStays) ...[
                      TravelV2Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () =>
                              context.open('/travel/booking?id=${s.id}'),
                          child: Padding(
                            padding: const EdgeInsets.all(13),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(color: p.line),
                                  ),
                                  child: Icon(
                                    AppIcons.hotel,
                                    size: 18,
                                    color: p.ink,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.row.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.listRowTitle
                                            .copyWith(
                                              color: p.ink,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Text(
                                        [
                                          if (s.row.ref != null &&
                                              s.row.ref!.isNotEmpty)
                                            '#${s.row.ref}',
                                          DateFormat(
                                            'd MMM',
                                          ).format(s.row.startAt),
                                          if (s.row.toPlace != null &&
                                              s.row.toPlace!.isNotEmpty)
                                            s.row.toPlace!,
                                        ].join(' · '),
                                        style: AscentTextStyles.meta.copyWith(
                                          color: p.soft,
                                          fontSize: 11.8,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (s.files.isNotEmpty)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => openOriginalTicket(
                                      context,
                                      ref,
                                      s.files.first,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: p.leaf),
                                      ),
                                      child: Text(
                                        'PDF ›',
                                        style: AscentTextStyles.meta.copyWith(
                                          color: p.leafInk,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 8),
                  ],

                  // Multi-city quick actions: add extra route legs or city stays
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('bookings_add_leg'),
                          onPressed: () => context.open(
                            '/travel/add-booking?trip=${trip.id}&kind=train',
                          ),
                          icon: const Icon(AppIcons.add, size: 16),
                          label: const Text('Add leg'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('bookings_add_stay'),
                          onPressed: () => context.open(
                            '/travel/add-booking?trip=${trip.id}&kind=stay',
                          ),
                          icon: const Icon(AppIcons.hotel, size: 16),
                          label: const Text('Add stay'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Categorized Documents (Domestic & International ready)
                  _TripDocumentsCard(tripId: trip.id),
                  const SizedBox(height: 16),

                  // Optional extras (Cabs & Passes)
                  TravelV2SectionLabel('Optional extras'),
                  TravelV2Card(
                    child: Column(
                      children: [
                        _SimpleOptRow(
                          icon: AppIcons.taxi,
                          title: 'Cabs & rides',
                          subtitle: status.cabs.isEmpty
                              ? 'Uber, Ola, Rapido'
                              : '${status.cabs.length} saved',
                          onTap: () => _openSlot(
                            context,
                            trip,
                            status,
                            BookingSlotKind.cabs,
                          ),
                        ),
                        Divider(height: 1, color: p.line),
                        _SimpleOptRow(
                          icon: AppIcons.ticket,
                          title: 'Shows & passes',
                          subtitle: status.passes.isEmpty
                              ? 'BookMyShow & entry QR'
                              : '${status.passes.length} saved',
                          onTap: () => _openSlot(
                            context,
                            trip,
                            status,
                            BookingSlotKind.passes,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                12,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (nextSlot != null && status.requiredDone > 0) ...[
                    TextButton(
                      onPressed: () =>
                          context.open('/travel/plan/places?id=${trip.id}'),
                      child: Text(
                        'Skip for now & plan Days anyway ›',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TravelV2Button(
                      nextSlot == BookingSlotKind.stay
                          ? 'Book Stay now ›'
                          : nextSlot == BookingSlotKind.returnLeg
                          ? 'Book Return now ›'
                          : 'Book Outbound now ›',
                      key: const ValueKey('bookings_v2_primary_cta'),
                      onTap: () => _openSlot(context, trip, status, nextSlot),
                    ),
                  ] else if (nextSlot != null) ...[
                    TextButton(
                      key: const ValueKey('bookings_v2_skip_to_days'),
                      onPressed: () =>
                          context.open('/travel/plan/places?id=${trip.id}'),
                      child: Text(
                        'Skip for now & plan Days anyway ›',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TravelV2Button(
                      'Start with ${nextSlot == BookingSlotKind.outbound
                          ? 'Outbound'
                          : nextSlot == BookingSlotKind.returnLeg
                          ? 'Return'
                          : 'Stay'} (1 of ${status.requiredTotal}) ›',
                      key: const ValueKey('bookings_v2_start_queue'),
                      onTap: () => _openSlot(context, trip, status, nextSlot),
                    ),
                  ] else ...[
                    Text(
                      'Nothing pending · synced to Days & Trip Money',
                      textAlign: TextAlign.center,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 11.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TravelV2Button(
                      'Proceed to Days & places ›',
                      key: const ValueKey('bookings_v2_to_days'),
                      accentLeaf: true,
                      onTap: () =>
                          context.open('/travel/plan/places?id=${trip.id}'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Focused screen for ONE booking item (`Book now` / `Already booked` /
/// `Skip` -> persists `LegChoice.later` & advances cleanly / `Not needed`).
class _SingleBookingScreen extends ConsumerWidget {
  const _SingleBookingScreen({
    required this.trip,
    required this.status,
    required this.slot,
  });

  final TripView trip;
  final TripBookingStatus status;
  final BookingSlotKind slot;

  TripLeg? get _leg => switch (slot) {
    BookingSlotKind.outbound => TripLeg.go,
    BookingSlotKind.returnLeg => TripLeg.back,
    BookingSlotKind.stay => TripLeg.stay,
    _ => null,
  };

  BookingSlotKind? _nextSlotAfter() {
    final order = [
      BookingSlotKind.outbound,
      BookingSlotKind.returnLeg,
      if (status.needsStay) BookingSlotKind.stay,
    ];
    final idx = order.indexOf(slot);
    if (idx < 0) return null;
    for (var i = idx + 1; i < order.length; i++) {
      final candidate = order[i];
      final booked = switch (candidate) {
        BookingSlotKind.outbound => status.outbound != null,
        BookingSlotKind.returnLeg => status.returnLeg != null,
        BookingSlotKind.stay => status.stay != null,
        _ => true,
      };
      if (!booked) return candidate;
    }
    return null;
  }

  Future<void> _decideAndAdvance(
    BuildContext context,
    WidgetRef ref,
    LegChoice choice,
  ) async {
    final leg = _leg;
    if (leg != null) {
      await ref.read(tripCheckServiceProvider).choose(trip.id, leg, choice);
    }
    if (!context.mounted) return;
    final next = _nextSlotAfter();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    if (next != null) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              _SingleBookingScreen(trip: trip, status: status, slot: next),
        ),
      );
    } else {
      final msg = choice == LegChoice.own
          ? '$_title marked not needed'
          : '$_title saved to Pending';
      AscentSnackBar.show(context, message: msg);
      await Navigator.of(context).maybePop();
    }
  }

  String get _title => switch (slot) {
    BookingSlotKind.outbound => 'Outbound journey',
    BookingSlotKind.returnLeg => 'Return journey',
    BookingSlotKind.stay => 'Hotel or stay',
    BookingSlotKind.cabs => 'Cabs & rides',
    BookingSlotKind.passes => 'Shows & passes',
  };

  String get _desc => switch (slot) {
    BookingSlotKind.outbound =>
      'Getting to ${trip.trip.name} for the start of your trip.',
    BookingSlotKind.returnLeg =>
      'Heading back home at the end of ${trip.trip.name}.',
    BookingSlotKind.stay => 'A place to rest in ${trip.trip.name}.',
    BookingSlotKind.cabs => 'Station, airport or city rides.',
    BookingSlotKind.passes => 'Events, comedy, concerts & entry QR tickets.',
  };

  String get _addKind => switch (slot) {
    BookingSlotKind.stay => 'stay',
    BookingSlotKind.cabs => 'cab',
    BookingSlotKind.passes => 'event',
    _ => 'train',
  };

  String get _stepLabel => switch (slot) {
    BookingSlotKind.outbound => '1 of ${status.requiredTotal}',
    BookingSlotKind.returnLeg => '2 of ${status.requiredTotal}',
    BookingSlotKind.stay => '3 of ${status.requiredTotal}',
    _ => 'Optional',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final whenText = switch (slot) {
      BookingSlotKind.outbound =>
        start != null
            ? DateFormat('EEE d MMM').format(start)
            : 'Dates flexible',
      BookingSlotKind.returnLeg =>
        end != null ? DateFormat('EEE d MMM').format(end) : 'Dates flexible',
      _ =>
        start != null && end != null
            ? '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(end)}'
            : 'Dates flexible',
    };

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: 'Bookings',
              centerLabel: _stepLabel,
              trailing: TextButton(
                key: const ValueKey('booking_slot_skip_top'),
                onPressed: () =>
                    _decideAndAdvance(context, ref, LegChoice.later),
                child: Text(
                  'Skip',
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s16,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                children: [
                  Text(
                    _title,
                    style: AscentTextStyles.screenTitle.copyWith(
                      color: p.ink,
                      fontSize: 28,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _desc,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TravelV2Card(
                    padding: const EdgeInsets.all(15),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                trip.trip.name,
                                style: AscentTextStyles.cardTitle.copyWith(
                                  color: p.ink,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$whenText · ${trip.people.length} ${trip.people.length == 1 ? 'traveller' : 'travellers'}',
                                style: AscentTextStyles.meta.copyWith(
                                  color: p.soft,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TravelV2Button(
                          'Edit',
                          compact: true,
                          primary: false,
                          onTap: () =>
                              context.open('/travel/v2/basics?id=${trip.id}'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _ChoiceCard(
                    key: const ValueKey('booking_slot_book_now'),
                    icon: AppIcons.openInNew,
                    title: 'Book now',
                    subtitle: 'Open apps or browser pre-filled for this trip.',
                    accent: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => WhereToBookScreen(
                          trip: trip,
                          slot: slot,
                          title: _title,
                          addKind: _addKind,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ChoiceCard(
                    key: const ValueKey('booking_slot_already_booked'),
                    icon: AppIcons.description,
                    title: 'Already booked',
                    subtitle:
                        'Upload ticket PDF, screenshot, paste SMS or enter manually.',
                    onTap: () => context.open(
                      '/travel/add-booking?trip=${trip.id}&kind=$_addKind',
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                12,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TravelV2Button(
                    _nextSlotAfter() != null
                        ? 'Skip for now · next booking ›'
                        : 'Skip for now · back to summary',
                    key: const ValueKey('booking_slot_skip_bottom'),
                    primary: false,
                    onTap: () =>
                        _decideAndAdvance(context, ref, LegChoice.later),
                  ),
                  if (_leg != null) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      key: const ValueKey('booking_slot_not_needed'),
                      onPressed: () =>
                          _decideAndAdvance(context, ref, LegChoice.own),
                      child: Text(
                        'Not needed (own arrangement)',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-page `Where to book?` screen — **zero bottom popups**. Every service
/// shows simple `App` (opens app directly, or automatically opens its Play
/// Store page if missing) and `Web` (opens pre-filled browser).
class WhereToBookScreen extends ConsumerWidget {
  const WhereToBookScreen({
    super.key,
    required this.trip,
    required this.slot,
    required this.title,
    required this.addKind,
  });

  final TripView trip;
  final BookingSlotKind slot;
  final String title;
  final String addKind;

  List<BookingApp> _apps() {
    final start = trip.trip.startDay ?? DateTime.now();
    final end = trip.trip.endDay ?? start;
    final people = trip.people.length;
    final place = trip.trip.name;

    switch (slot) {
      case BookingSlotKind.stay:
        return bookingApps(
          BookFor.stay,
          place: place,
          start: start,
          end: end.isAfter(start) ? end : start.add(const Duration(days: 1)),
          india: true,
          people: people,
        );
      case BookingSlotKind.cabs:
        return bookingApps(
          BookFor.cab,
          place: place,
          start: start,
          end: end,
          india: true,
          people: people,
        );
      case BookingSlotKind.passes:
        return bookingApps(
          BookFor.events,
          place: place,
          start: start,
          end: end,
          india: true,
          people: people,
        );
      case BookingSlotKind.outbound:
      case BookingSlotKind.returnLeg:
        final d = slot == BookingSlotKind.returnLeg ? end : start;
        return [
          ...bookingApps(
            BookFor.train,
            place: place,
            start: d,
            end: d,
            india: true,
            people: people,
          ),
          ...bookingApps(
            BookFor.fly,
            place: place,
            start: d,
            end: d,
            india: true,
            people: people,
          ).take(2),
          ...bookingApps(
            BookFor.bus,
            place: place,
            start: d,
            end: d,
            india: true,
            people: people,
          ).take(1),
        ];
    }
  }

  Future<void> _openApp(
    BuildContext context,
    WidgetRef ref,
    BookingApp app,
  ) async {
    final launcher = ref.read(openAppsProvider);
    final pkg = app.package;
    if (pkg != null && pkg.isNotEmpty) {
      final launched =
          await launcher.view(app.uri, package: pkg) ||
          await launcher.launch(pkg);
      if (launched) return;
      final market = Uri.parse('market://details?id=$pkg');
      final storeWeb = Uri.https('play.google.com', '/store/apps/details', {
        'id': pkg,
      });
      final storeOk =
          await launcher.view(market) || await launcher.view(storeWeb);
      if (!storeOk && context.mounted) {
        AscentSnackBar.show(
          context,
          message: 'Couldn\'t open ${app.name} or Play Store.',
        );
      }
      return;
    }
    await _openWeb(context, ref, app);
  }

  Future<void> _openWeb(
    BuildContext context,
    WidgetRef ref,
    BookingApp app,
  ) async {
    final ok = await ref.read(openAppsProvider).view(app.uri);
    if (!ok && context.mounted) {
      AscentSnackBar.show(context, message: 'No browser found to open.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.travel;
    final apps = _apps();

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: title.split(' ').first,
              centerLabel: trip.trip.name,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s12,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                children: [
                  Text(
                    'Where to book?',
                    style: AscentTextStyles.screenTitle.copyWith(
                      color: p.ink,
                      fontSize: 27,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Choose App (or Play Store if missing) or open Web.',
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 13.2,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TravelV2Card(
                    child: Column(
                      children: [
                        for (final (i, app) in apps.indexed) ...[
                          if (i > 0) Divider(height: 1, color: p.line),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: TravelV2Avatar.colorFor(context, i),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    app.name
                                        .trim()
                                        .substring(
                                          0,
                                          app.name.length >= 2 ? 2 : 1,
                                        )
                                        .toUpperCase(),
                                    style: AscentTextStyles.meta.copyWith(
                                      color: p.card,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        app.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.listRowTitle
                                            .copyWith(
                                              color: p.ink,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      Text(
                                        app.note ??
                                            (app.filled
                                                ? 'Pre-filled for your trip'
                                                : 'Opens ${app.name}'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.meta.copyWith(
                                          color: p.soft,
                                          fontSize: 11.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (app.package != null) ...[
                                  TravelV2Button(
                                    'App',
                                    compact: true,
                                    onTap: () => _openApp(context, ref, app),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                TravelV2Button(
                                  'Web',
                                  compact: true,
                                  primary: app.package == null,
                                  onTap: () => _openWeb(context, ref, app),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TravelV2Card(
                    padding: const EdgeInsets.all(13),
                    backgroundColor: p.card.withValues(alpha: .65),
                    child: Text(
                      'Tip: Tapping App opens it directly if installed — otherwise it opens Play Store automatically so you can install and view.',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                12,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: TravelV2Button(
                'I\'ve booked — upload PDF or enter ›',
                primary: false,
                onTap: () => context.open(
                  '/travel/add-booking?trip=${trip.id}&kind=$addKind',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.value,
    required this.label,
    this.highlight = false,
    this.last = false,
  });

  final String value;
  final String label;
  final bool highlight;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return Expanded(
      child: Container(
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(right: BorderSide(color: p.line)),
              ),
        child: Column(
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.cardTitle.copyWith(
                color: highlight ? p.leafInk : p.ink,
                fontWeight: FontWeight.w700,
                fontSize: 15.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AscentTextStyles.meta.copyWith(
                color: p.soft,
                fontSize: 10.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReqRow extends StatelessWidget {
  const _ReqRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: p.line.withValues(alpha: .6)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: p.page,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.line),
              ),
              child: Icon(icon, size: 18, color: p.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 11.8,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.honeyInk.withValues(alpha: .55)),
              ),
              child: Text(
                'Pending ›',
                style: AscentTextStyles.meta.copyWith(
                  color: p.honeyInk,
                  fontSize: 11.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MissingRow extends StatelessWidget {
  const _MissingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.cta,
    required this.onTap,
    this.outlined = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String cta;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: p.honeyInk.withValues(alpha: .16)),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: p.honeyInk.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.honeyInk.withValues(alpha: .3)),
              ),
              child: Icon(icon, size: 17, color: p.honeyInk),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.8,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.honeyInk,
                      fontSize: 11.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: outlined
                    ? Colors.transparent
                    : p.honeyInk.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: p.honeyInk.withValues(alpha: .65)),
              ),
              child: Text(
                cta,
                style: AscentTextStyles.meta.copyWith(
                  color: p.honeyInk,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SimpleOptRow extends StatelessWidget {
  const _SimpleOptRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: p.page,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.line),
              ),
              child: Icon(icon, size: 17, color: p.soft),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AscentTextStyles.listRowTitle.copyWith(
                      color: p.ink,
                      fontSize: 13.8,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              'Open ›',
              style: AscentTextStyles.meta.copyWith(
                color: p.soft,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelV2Card(
      borderColor: accent ? p.leaf : p.line,
      backgroundColor: accent ? p.leaf.withValues(alpha: .08) : p.card,
      radius: 20,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accent ? p.leaf.withValues(alpha: .14) : p.page,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent ? p.leaf : p.line),
                ),
                child: Icon(icon, size: 21, color: accent ? p.leafInk : p.ink),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: p.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 12.6,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, size: 18, color: p.soft),
            ],
          ),
        ),
      ),
    );
  }
}

/// Directly picks and attaches PDF/photo files to an existing booking that
/// is missing its offline copy (fixes the old dead-end "Attach ›" link).
Future<void> _attachPdfToBooking(
  BuildContext context,
  WidgetRef ref,
  BookingView booking,
) async {
  final src = ref.read(ticketSourceProvider);
  final List<String> paths;
  try {
    paths = await src.pick();
  } on PlatformException {
    if (context.mounted) {
      AscentSnackBar.error(context, message: 'Couldn’t open your files.');
    }
    return;
  }
  if (paths.isEmpty || !context.mounted) return;
  final loaded = <TicketFile>[];
  String? error;
  for (final path in paths) {
    try {
      loaded.add(await src.load(path));
    } on TicketUnreadable catch (e) {
      error = e.reason;
    } catch (_) {
      error = 'One file could not be read.';
    }
  }
  if (!context.mounted) return;
  if (loaded.isEmpty) {
    AscentSnackBar.error(
      context,
      message: error ?? 'Couldn’t attach that file.',
    );
    return;
  }
  final added = await ref
      .read(bookingServiceProvider)
      .attachFiles(booking.id, loaded);
  ref.invalidate(bookingProvider(booking.id));
  ref.invalidate(tripBookingsProvider(booking.row.tripId));
  if (!context.mounted) return;
  if (error != null) {
    AscentSnackBar.show(
      context,
      message: 'Attached $added file${added == 1 ? '' : 's'}. $error',
    );
  } else if (added == 0) {
    AscentSnackBar.show(
      context,
      message: 'That file is already attached.',
    );
  } else {
    AscentSnackBar.show(
      context,
      message: added == 1 ? 'Ticket PDF attached.' : '$added files attached.',
    );
  }
}

/// Categorized Documents card for Domestic and International trips.
/// Guides travellers on every ID/paper needed and jumps straight to Vault.
class _TripDocumentsCard extends StatefulWidget {
  const _TripDocumentsCard({required this.tripId});
  final String tripId;

  @override
  State<_TripDocumentsCard> createState() => _TripDocumentsCardState();
}

class _TripDocumentsCardState extends State<_TripDocumentsCard> {
  bool _international = false;

  static const _domestic = <(IconData, String, String)>[
    (AppIcons.badge, 'ID proof', 'Aadhaar, PAN or Voter ID'),
    (AppIcons.description, 'Tickets & vouchers', 'Saved offline per leg/stay'),
    (AppIcons.taxi, 'Driving licence', 'If renting a bike or car'),
    (AppIcons.checkCircleOutline, 'Permits & insurance', 'Trek / park permits, policy'),
  ];

  static const _intl = <(IconData, String, String)>[
    (AppIcons.badge, 'Passport', 'Valid 6+ months beyond return'),
    (AppIcons.description, 'Visa & e-Visa', 'Printed & offline PDF copy'),
    (AppIcons.flight, 'Return flights & stays', 'Proof for immigration'),
    (AppIcons.checkCircleOutline, 'Travel insurance', 'Medical & baggage policy'),
    (AppIcons.accountBalanceWallet, 'Forex, eSIM & cards', 'International limits enabled'),
    (AppIcons.taxi, 'Vaccination & IDP', 'If required by destination'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final items = _international ? _intl : _domestic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TravelV2SectionLabel(
          'Documents',
          trailing: _international ? 'International' : 'Domestic',
        ),
        TravelV2Card(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _international = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: !_international
                              ? p.leaf.withValues(alpha: 0.12)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: !_international ? p.leaf : p.line,
                          ),
                        ),
                        child: Text(
                          'Domestic',
                          textAlign: TextAlign.center,
                          style: AscentTextStyles.meta.copyWith(
                            color: !_international ? p.leafInk : p.soft,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _international = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: _international
                              ? p.honey.withValues(alpha: 0.16)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _international ? p.honey : p.line,
                          ),
                        ),
                        child: Text(
                          'International',
                          textAlign: TextAlign.center,
                          style: AscentTextStyles.meta.copyWith(
                            color: _international ? p.ink : p.soft,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final (i, item) in items.indexed) ...[
                if (i > 0) Divider(height: 1, color: p.line.withValues(alpha: 0.6)),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Icon(item.$1, size: 17, color: p.soft),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.$2,
                              style: AscentTextStyles.meta.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.$3,
                              style: AscentTextStyles.meta.copyWith(
                                color: p.soft,
                                fontSize: 11.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Divider(height: 1, color: p.line),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => context.open('/vault'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Icon(AppIcons.lock, size: 15, color: p.leafInk),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Open ID & papers in Vault',
                          style: AscentTextStyles.meta.copyWith(
                            color: p.leafInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(AppIcons.chevronRight, size: 16, color: p.soft),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
