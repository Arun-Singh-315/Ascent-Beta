import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/travel_vault_bridge.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_ready.dart';
import '../../../core/travel/trip_resume.dart';
import '../../vault/models/vault_item_model.dart';
import '../../vault/providers/vault_providers.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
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
    final passes = active
        .where((b) => b.kind == BookingKind.other && !isDocBooking(b))
        .toList();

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

/// Common Bookings, Hotels & Documents hub shared by BOTH Domestic and
/// International trips. Structured cleanly as 3 calm tabs:
/// - `Tickets` (every route leg in exact order + optional cabs/passes)
/// - `Hotels` (each city stay tracked independently, incl. return visits)
/// - `Docs` (Domestic ID/permits OR International Passport/Visa/essentials)
class TripBookingsV2Screen extends ConsumerStatefulWidget {
  const TripBookingsV2Screen({
    super.key,
    required this.tripId,
    this.initialTab = 0,
    this.focusSlot,
  });
  final String tripId;
  final int initialTab;
  final String? focusSlot;

  @override
  ConsumerState<TripBookingsV2Screen> createState() =>
      _TripBookingsV2ScreenState();
}

class _TripBookingsV2ScreenState extends ConsumerState<TripBookingsV2Screen> {
  late int _tab; // 0 = Tickets, 1 = Hotels, 2 = Docs
  final _docCtrl = TextEditingController();
  bool _addingDoc = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
  }

  @override
  void dispose() {
    _docCtrl.dispose();
    super.dispose();
  }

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

  Future<void> _attachDocFile(TripDocItem doc) async {
    final src = ref.read(ticketSourceProvider);
    final List<String> paths;
    try {
      paths = await src.pick();
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Couldn’t open your files.');
      }
      return;
    }
    if (paths.isEmpty || !mounted) return;
    final loaded = <TicketFile>[];
    String? err;
    for (final path in paths) {
      try {
        loaded.add(await src.load(path));
      } on TicketUnreadable catch (e) {
        err = e.reason;
      } catch (_) {
        err = 'One file could not be read.';
      }
    }
    if (!mounted) return;
    if (loaded.isEmpty) {
      AscentSnackBar.error(context, message: err ?? 'Couldn’t attach file.');
      return;
    }
    await ref
        .read(bookingServiceProvider)
        .attachTripDocument(
          tripId: widget.tripId,
          docKey: doc.key,
          title: doc.title,
          files: loaded,
        );
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .setDocStatus(doc.key, checked: true, skipped: false);
    ref.invalidate(tripBookingsProvider(widget.tripId));
    if (mounted) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(context, message: '${doc.title} saved offline.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final tripAsync = ref.watch(tripProvider(widget.tripId));
    final trip = tripAsync.value;
    final bookings =
        ref.watch(tripBookingsProvider(widget.tripId)).value ?? const [];
    if (trip == null) {
      if (widget.tripId.isEmpty ||
          (!tripAsync.isLoading && tripAsync.hasValue)) {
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
    final it = ref.watch(tripItineraryProvider(trip.id));
    final notifier = ref.read(tripItineraryProvider(trip.id).notifier);
    final stats = it.readiness(bookings);
    final isIntl = it.isInternational;
    final legs = it.expectedLegs;
    final stays = it.staySlots;
    final matchedLegs = matchLegs(legs, bookings, links: it.legLinks);
    final matchedStays = matchStays(stays, bookings, links: it.stayLinks);

    final legLabel = legs.isNotEmpty
        ? 'Tickets (${stats.legsDone}/${stats.legsTotal})'
        : 'Tickets';
    final stayLabel = stays.isNotEmpty
        ? 'Hotels (${stats.staysDone}/${stats.staysTotal})'
        : 'Hotels';
    final docLabel = 'Docs (${stats.docsDone}/${stats.docsTotal})';

    final resume = resolveTripResume(
      trip: trip,
      bookings: bookings,
      itinerary: it,
    );

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: 'Travel',
              onBack: () {
                if (!resume.isComplete) {
                  AscentSnackBar.show(
                    context,
                    message:
                        'Saved progress (${resume.doneCount}/${resume.totalCount}) · Next: ${resume.nextTitle}',
                  );
                }
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).maybePop();
                } else {
                  context.open('/travel');
                }
              },
              centerLabel: _dateChip(trip),
              trailingText: isIntl ? 'Intl' : 'Domestic',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                AppSpace.s8,
                AppSpace.s20,
                10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tickets, Hotels & Docs',
                              style: AscentTextStyles.screenTitle.copyWith(
                                color: p.ink,
                                fontSize: 24,
                                height: 1.12,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    it.hasRoute
                                        ? it.routeLine
                                        : 'Single-city trip',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: p.soft,
                                      fontSize: 12.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  key: const ValueKey('bookings_edit_route'),
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => context.open(
                                    '/travel/v2/basics?id=${trip.id}&stage=1',
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      it.hasRoute ? 'Edit' : '+ Stops',
                                      style: AscentTextStyles.meta.copyWith(
                                        color: p.leafInk,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TravelV2Button(
                        '+ Upload',
                        compact: true,
                        primary: false,
                        onTap: () => context.open(
                          '/travel/add-booking?trip=${trip.id}',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Guided horizontal step tracker + dynamic "what's next" banner
                  _GuidedStepBanner(
                    resume: resume,
                    onOpenStep: (targetTab, kindHint) {
                      if (targetTab != null && targetTab != _tab) {
                        setState(() => _tab = targetTab);
                      }
                      if (resume.step == TripResumeStep.intlPrep) {
                        context.open(
                          '/travel/v2/intl-prep?id=${trip.id}&from=bookings',
                        );
                      } else if (resume.step == TripResumeStep.outbound ||
                          resume.step == TripResumeStep.returnLeg) {
                        context.open(
                          '/travel/add-booking?trip=${trip.id}&kind=train',
                        );
                      } else if (resume.step == TripResumeStep.hotels) {
                        setState(() => _tab = 1);
                      } else if (resume.step == TripResumeStep.docs) {
                        setState(() => _tab = 2);
                      } else {
                        context.open('/travel/trip?id=${trip.id}');
                      }
                    },
                    onOpenOverview: () =>
                        context.open('/travel/trip?id=${trip.id}'),
                  ),
                  const SizedBox(height: 12),
                  // Clean compact stats strip
                  TravelV2Card(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    borderColor: stats.allReady && status.missingPdf.isEmpty
                        ? p.leaf.withValues(alpha: .48)
                        : p.line,
                    child: Row(
                      children: [
                        _StatCell(
                          value: legs.isNotEmpty
                              ? '${stats.legsDone}/${stats.legsTotal}'
                              : '${status.requiredDone}/${status.requiredTotal}',
                          label: legs.isNotEmpty ? 'Tickets' : 'Booked',
                          highlight: legs.isNotEmpty
                              ? stats.legsDone >= stats.legsTotal
                              : status.allBooked,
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
                          label: 'Offline',
                          last: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 3-tab common switcher: Tickets | Hotels | Docs
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.line),
                    ),
                    child: Row(
                      children: [
                        for (final (idx, label) in [
                          (0, legLabel),
                          (1, stayLabel),
                          (2, docLabel),
                        ])
                          Expanded(
                            child: InkWell(
                              key: ValueKey('bookings_tab_$idx'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() => _tab = idx);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: _tab == idx
                                      ? p.leaf.withValues(alpha: 0.14)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: _tab == idx
                                        ? p.leaf.withValues(alpha: 0.7)
                                        : Colors.transparent,
                                  ),
                                ),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: _tab == idx ? p.leafInk : p.soft,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  4,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                children: switch (_tab) {
                  0 => _buildTicketsTab(
                    context,
                    trip,
                    status,
                    it,
                    notifier,
                    legs,
                    matchedLegs,
                  ),
                  1 => _buildHotelsTab(
                    context,
                    trip,
                    status,
                    it,
                    notifier,
                    stays,
                    matchedStays,
                  ),
                  _ => _buildDocsTab(context, trip, bookings, it, notifier),
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                10,
                AppSpace.s20,
                14,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    status.missingPdf.isNotEmpty
                        ? '${status.missingPdf.length} ticket ${status.missingPdf.length == 1 ? 'PDF' : 'PDFs'} missing · plan Days anytime'
                        : '${it.readinessLine(bookings)} · offline ready',
                    textAlign: TextAlign.center,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 11.6,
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTicketsTab(
    BuildContext context,
    TripView trip,
    TripBookingStatus status,
    TripItinerary it,
    TripItineraryNotifier notifier,
    List<TripLegSlot> legs,
    Map<String, BookingView> matchedLegs,
  ) {
    final p = context.travel;
    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final matchedIds = {for (final b in matchedLegs.values) b.id};
    final allTransports = [
      if (status.outbound != null) status.outbound!,
      ...status.middleLegs,
      if (status.returnLeg != null &&
          status.returnLeg!.id != status.outbound?.id)
        status.returnLeg!,
    ];
    final extraTransports = allTransports
        .where((b) => !matchedIds.contains(b.id))
        .toList();

    return [
      if (status.missingPdf.isNotEmpty) ...[
        TravelV2SectionLabel('Missing PDFs', amber: true),
        TravelV2Card(
          borderColor: p.honeyInk.withValues(alpha: .42),
          child: Column(
            children: [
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
        const SizedBox(height: 14),
      ],
      if (legs.isNotEmpty) ...[
        TravelV2SectionLabel(
          'Journey legs',
          trailing: '${legs.length} planned',
        ),
        for (final (i, leg) in legs.indexed) ...[
          Builder(
            builder: (_) {
              final b = matchedLegs[leg.key];
              final skipped = it.skippedLegs.contains(leg.key);
              if (b != null) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TravelV2BoardingCard(
                    booking: b,
                    badge: 'Leg ${i + 1} · ${b.kind.name}',
                    onTap: () => context.open('/travel/booking?id=${b.id}'),
                    onOpenPdf: b.files.isNotEmpty
                        ? () => openOriginalTicket(context, ref, b.files.first)
                        : null,
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: TravelV2Card(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        skipped
                            ? AppIcons.removeCircleOutline
                            : (it.isInternational
                                  ? AppIcons.flight
                                  : AppIcons.train),
                        size: 19,
                        color: skipped ? p.soft : p.honeyInk,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Leg ${i + 1} · ${leg.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: skipped ? p.soft : p.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.4,
                                decoration: skipped
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              skipped
                                  ? 'Own transport / skipped'
                                  : 'Not booked yet',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.soft,
                                fontSize: 11.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _TabChipAction(
                        label: skipped ? 'Undo' : 'Skip',
                        border: p.line,
                        ink: p.soft,
                        onTap: () => notifier.toggleLegSkip(leg.key),
                      ),
                      if (!skipped) ...[
                        const SizedBox(width: 6),
                        _TabChipAction(
                          label: 'Add ›',
                          border: p.leaf,
                          ink: p.leafInk,
                          onTap: () async {
                            final kind = it.isInternational ? 'flight' : 'train';
                            final pick = await showAscentActionMenu<String>(
                              context: context,
                              title: 'Leg ${i + 1} · ${leg.label}',
                              actions: [
                                const AscentAction(
                                  'upload',
                                  'Upload ticket PDF or enter manually',
                                  AppIcons.description,
                                ),
                                const AscentAction(
                                  'book',
                                  'Book in app / browser',
                                  AppIcons.openInNew,
                                ),
                                if (extraTransports.isNotEmpty)
                                  const AscentAction(
                                    'link',
                                    'Link a saved ticket',
                                    AppIcons.ticket,
                                  ),
                              ],
                            );
                            if (!context.mounted || pick == null) return;
                            if (pick == 'upload') {
                              context.open(
                                '/travel/add-booking?trip=${trip.id}&kind=$kind',
                              );
                            } else if (pick == 'book') {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => WhereToBookScreen(
                                    trip: trip,
                                    slot: i == legs.length - 1
                                        ? BookingSlotKind.returnLeg
                                        : BookingSlotKind.outbound,
                                    title: leg.label,
                                    addKind: kind,
                                    isInternational: it.isInternational,
                                    placeOverride: leg.to,
                                  ),
                                ),
                              );
                            } else if (pick == 'link') {
                              final chosenId =
                                  await showAscentActionMenu<String>(
                                    context: context,
                                    title: 'Link ticket to ${leg.label}',
                                    actions: [
                                      for (final eb in extraTransports)
                                        AscentAction(
                                          eb.id,
                                          '${eb.headline} · ${DateFormat('d MMM').format(eb.row.startAt)}',
                                          AppIcons.ticket,
                                        ),
                                    ],
                                  );
                              if (chosenId != null) {
                                await notifier.linkLeg(leg.key, chosenId);
                              }
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ],
        if (extraTransports.isNotEmpty) ...[
          const SizedBox(height: 6),
          TravelV2SectionLabel('Other saved tickets'),
          for (final b in extraTransports) ...[
            TravelV2BoardingCard(
              booking: b,
              badge: b.kind.name,
              onTap: () => context.open('/travel/booking?id=${b.id}'),
              onOpenPdf: b.files.isNotEmpty
                  ? () => openOriginalTicket(context, ref, b.files.first)
                  : null,
            ),
            if (legs.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    final target = await showAscentActionMenu<String>(
                      context: context,
                      title: 'Assign "${b.headline}" to leg',
                      actions: [
                        for (final (li, l) in legs.indexed)
                          AscentAction(
                            l.key,
                            'Leg ${li + 1} · ${l.label}',
                            AppIcons.train,
                          ),
                      ],
                    );
                    if (target != null) {
                      await notifier.linkLeg(target, b.id);
                    }
                  },
                  child: const Text('Link to leg ›'),
                ),
              ),
            const SizedBox(height: 6),
          ],
        ],
      ] else ...[
        TravelV2SectionLabel('Main tickets'),
        if (status.outbound != null) ...[
          TravelV2BoardingCard(
            booking: status.outbound!,
            badge: 'Outbound · ${status.outbound!.kind.name}',
            onTap: () =>
                context.open('/travel/booking?id=${status.outbound!.id}'),
            onOpenPdf: status.outbound!.files.isNotEmpty
                ? () => openOriginalTicket(
                    context,
                    ref,
                    status.outbound!.files.first,
                  )
                : null,
          ),
          const SizedBox(height: 10),
        ] else ...[
          TravelV2Card(
            child: _ReqRow(
              icon: it.isInternational ? AppIcons.flight : AppIcons.train,
              title: 'Outbound journey',
              subtitle: start != null
                  ? DateFormat('EEE d MMM').format(start)
                  : 'Upload PDF or book in app',
              onTap: () =>
                  _openSlot(context, trip, status, BookingSlotKind.outbound),
            ),
          ),
          const SizedBox(height: 8),
        ],
        for (final mid in status.middleLegs) ...[
          TravelV2BoardingCard(
            booking: mid,
            badge: 'Connecting · ${mid.kind.name}',
            onTap: () => context.open('/travel/booking?id=${mid.id}'),
            onOpenPdf: mid.files.isNotEmpty
                ? () => openOriginalTicket(context, ref, mid.files.first)
                : null,
          ),
          const SizedBox(height: 10),
        ],
        if (status.returnLeg != null &&
            status.returnLeg!.id != status.outbound?.id) ...[
          TravelV2BoardingCard(
            booking: status.returnLeg!,
            badge: 'Return · ${status.returnLeg!.kind.name}',
            onTap: () =>
                context.open('/travel/booking?id=${status.returnLeg!.id}'),
            onOpenPdf: status.returnLeg!.files.isNotEmpty
                ? () => openOriginalTicket(
                    context,
                    ref,
                    status.returnLeg!.files.first,
                  )
                : null,
          ),
          const SizedBox(height: 10),
        ] else ...[
          TravelV2Card(
            child: _ReqRow(
              icon: it.isInternational ? AppIcons.flight : AppIcons.train,
              title: 'Return journey',
              subtitle: end != null
                  ? DateFormat('EEE d MMM').format(end)
                  : 'Upload PDF or book in app',
              onTap: () =>
                  _openSlot(context, trip, status, BookingSlotKind.returnLeg),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
      const SizedBox(height: 12),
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
              onTap: () =>
                  _openSlot(context, trip, status, BookingSlotKind.cabs),
            ),
            Divider(height: 1, color: p.line),
            _SimpleOptRow(
              icon: AppIcons.ticket,
              title: 'Shows & passes',
              subtitle: status.passes.isEmpty
                  ? 'Entry QR & event tickets'
                  : '${status.passes.length} saved',
              onTap: () =>
                  _openSlot(context, trip, status, BookingSlotKind.passes),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildHotelsTab(
    BuildContext context,
    TripView trip,
    TripBookingStatus status,
    TripItinerary it,
    TripItineraryNotifier notifier,
    List<TripStaySlot> stays,
    Map<String, BookingView> matchedStays,
  ) {
    final p = context.travel;
    final matchedIds = {for (final b in matchedStays.values) b.id};
    final extraStays = status.allStays
        .where((s) => !matchedIds.contains(s.id))
        .toList();

    Widget stayCard(BookingView s, String label) => TravelV2Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.open('/travel/booking?id=${s.id}'),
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
                child: Icon(AppIcons.hotel, size: 18, color: p.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.leafInk,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      s.row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.listRowTitle.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        if (s.row.ref != null && s.row.ref!.isNotEmpty)
                          '#${s.row.ref}',
                        DateFormat('d MMM').format(s.row.startAt),
                        if (s.row.toPlace != null && s.row.toPlace!.isNotEmpty)
                          s.row.toPlace!,
                      ].join(' · '),
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 11.6,
                      ),
                    ),
                  ],
                ),
              ),
              if (s.files.isNotEmpty)
                _TabChipAction(
                  label: 'PDF ›',
                  border: p.leaf,
                  ink: p.leafInk,
                  onTap: () => openOriginalTicket(context, ref, s.files.first),
                ),
            ],
          ),
        ),
      ),
    );

    return [
      if (stays.isNotEmpty) ...[
        TravelV2SectionLabel(
          'Stays by stop',
          trailing: '${stays.length} planned',
        ),
        for (final slot in stays) ...[
          Builder(
            builder: (_) {
              final b = matchedStays[slot.key];
              final skipped = it.skippedStays.contains(slot.key);
              final label = slot.isReturnStop
                  ? '${slot.city} (return stay)'
                  : slot.city;
              if (b != null) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: stayCard(b, label),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: TravelV2Card(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        skipped
                            ? AppIcons.removeCircleOutline
                            : AppIcons.hotel,
                        size: 19,
                        color: skipped ? p.soft : p.honeyInk,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: skipped ? p.soft : p.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                decoration: skipped
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              skipped
                                  ? 'Own stay / skipped'
                                  : 'No hotel booked yet',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.soft,
                                fontSize: 11.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _TabChipAction(
                        label: skipped ? 'Undo' : 'Skip',
                        border: p.line,
                        ink: p.soft,
                        onTap: () => notifier.toggleStaySkip(slot.key),
                      ),
                      if (!skipped) ...[
                        const SizedBox(width: 6),
                        _TabChipAction(
                          label: 'Add ›',
                          border: p.leaf,
                          ink: p.leafInk,
                          onTap: () async {
                            final pick = await showAscentActionMenu<String>(
                              context: context,
                              title: label,
                              actions: [
                                const AscentAction(
                                  'upload',
                                  'Upload voucher PDF or enter manually',
                                  AppIcons.description,
                                ),
                                const AscentAction(
                                  'book',
                                  'Book hotel in app / browser',
                                  AppIcons.openInNew,
                                ),
                                if (extraStays.isNotEmpty)
                                  const AscentAction(
                                    'link',
                                    'Link a saved hotel',
                                    AppIcons.hotel,
                                  ),
                              ],
                            );
                            if (!context.mounted || pick == null) return;
                            if (pick == 'upload') {
                              context.open(
                                '/travel/add-booking?trip=${trip.id}&kind=stay',
                              );
                            } else if (pick == 'book') {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => WhereToBookScreen(
                                    trip: trip,
                                    slot: BookingSlotKind.stay,
                                    title: label,
                                    addKind: 'stay',
                                    isInternational: it.isInternational,
                                    placeOverride: slot.city,
                                  ),
                                ),
                              );
                            } else if (pick == 'link') {
                              final chosenId =
                                  await showAscentActionMenu<String>(
                                    context: context,
                                    title: 'Link hotel to $label',
                                    actions: [
                                      for (final es in extraStays)
                                        AscentAction(
                                          es.id,
                                          '${es.row.title} · ${DateFormat('d MMM').format(es.row.startAt)}',
                                          AppIcons.hotel,
                                        ),
                                    ],
                                  );
                              if (chosenId != null) {
                                await notifier.linkStay(slot.key, chosenId);
                              }
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ] else ...[
        TravelV2SectionLabel('Hotel / stay'),
        if (status.allStays.isEmpty)
          TravelV2Card(
            child: _ReqRow(
              icon: AppIcons.hotel,
              title: 'Add a hotel or stay',
              subtitle: 'Upload voucher PDF or book in app',
              onTap: () =>
                  _openSlot(context, trip, status, BookingSlotKind.stay),
            ),
          ),
      ],
      if (extraStays.isNotEmpty) ...[
        if (stays.isNotEmpty) ...[
          const SizedBox(height: 6),
          TravelV2SectionLabel('Other saved hotels'),
        ],
        for (final s in extraStays) ...[
          stayCard(s, s.row.toPlace ?? 'Stay'),
          if (stays.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  final target = await showAscentActionMenu<String>(
                    context: context,
                    title: 'Assign "${s.row.title}" to stop',
                    actions: [
                      for (final st in stays)
                        AscentAction(
                          st.key,
                          st.isReturnStop
                              ? '${st.city} (return stay)'
                              : st.city,
                          AppIcons.hotel,
                        ),
                    ],
                  );
                  if (target != null) {
                    await notifier.linkStay(target, s.id);
                  }
                },
                child: const Text('Link to stop ›'),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ],
    ];
  }

  List<Widget> _buildDocsTab(
    BuildContext context,
    TripView trip,
    List<BookingView> bookings,
    TripItinerary it,
    TripItineraryNotifier notifier,
  ) {
    final p = context.travel;
    final docs = it.docs;
    final vaultItems =
        ref.watch(vaultItemsStreamProvider).value ?? const <VaultItem>[];
    final returnRef = trip.trip.endDay ?? trip.trip.startDay ?? DateTime.now();
    final validity = it.passportValidity(returnRef);
    final countryInfo = it.isInternational
        ? it.countryInfo(trip.trip.name)
        : null;
    final emergency = it.resolvedEmergencyNumber(trip.trip.name);

    return [
      if (it.isInternational) ...[
        TravelV2Card(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          borderColor: validity == PassportValidity.expired ||
                  validity == PassportValidity.underSixMonths
              ? p.honeyInk.withValues(alpha: 0.7)
              : p.honey.withValues(alpha: 0.55),
          child: InkWell(
            onTap: () => context.open(
              '/travel/v2/intl-prep?id=${trip.id}&from=bookings',
            ),
            child: Row(
              children: [
                Icon(AppIcons.flight, size: 18, color: p.ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Passport & Visa wizard',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [
                          'Visa: ${it.visaState.label}',
                          if (validity == PassportValidity.expired)
                            'Passport EXPIRED'
                          else if (validity == PassportValidity.underSixMonths)
                            'Passport < 6 mo'
                          else if (it.passportExpiry != null)
                            'Exp ${DateFormat('MMM yy').format(it.passportExpiry!)}',
                        ].join(' · '),
                        style: AscentTextStyles.meta.copyWith(
                          color: validity == PassportValidity.expired ||
                                  validity == PassportValidity.underSixMonths
                              ? p.honeyInk
                              : p.soft,
                          fontSize: 11.6,
                          fontWeight: validity == PassportValidity.expired ||
                                  validity == PassportValidity.underSixMonths
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  'Edit ›',
                  style: AscentTextStyles.meta.copyWith(
                    color: p.leafInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (countryInfo != null) ...[
          const SizedBox(height: 10),
          TravelV2Card(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${countryInfo.country} · ${countryInfo.currency}',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.6,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => ref
                          .read(openAppsProvider)
                          .view(Uri(scheme: 'tel', path: emergency)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.honeyInk),
                        ),
                        child: Text(
                          'Call $emergency',
                          style: AscentTextStyles.meta.copyWith(
                            color: p.honeyInk,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${countryInfo.timezoneNote} · ${countryInfo.visaHint}',
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontSize: 11.4,
                    height: 1.32,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
      ],
      TravelV2SectionLabel(
        it.isInternational ? 'International documents' : 'Domestic documents',
        trailing: 'Stored offline',
      ),
      TravelV2Card(
        child: Column(
          children: [
            for (final (i, doc) in docs.indexed) ...[
              if (i > 0) Divider(height: 1, color: p.line.withValues(alpha: .65)),
              Builder(
                builder: (_) {
                  final b = matchDocBooking(doc.key, bookings);
                  final hasFile = b?.files.isNotEmpty ?? false;
                  final linkedVaultId = it.vaultDocLinks[doc.key];
                  final inVault = linkedVaultId != null;
                  final vaultMatches =
                      !hasFile && !inVault
                      ? matchingVaultItems(doc, vaultItems)
                      : const <VaultItem>[];
                  final visaReady = doc.key == 'visa' && it.visaState.isReady;
                  final checked =
                      hasFile ||
                      inVault ||
                      visaReady ||
                      it.checkedDocs.contains(doc.key);
                  final skipped = !checked && it.skippedDocs.contains(doc.key);
                  return InkWell(
                    onTap: b != null
                        ? () => context.open('/travel/booking?id=${b.id}')
                        : inVault
                        ? () => openLinkedVaultItem(context, ref, linkedVaultId)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              if (hasFile) {
                                context.open('/travel/booking?id=${b!.id}');
                                return;
                              }
                              if (inVault) {
                                openLinkedVaultItem(
                                  context,
                                  ref,
                                  linkedVaultId,
                                );
                                return;
                              }
                              AscentHaptics.selectionClick();
                              notifier.toggleDocChecked(doc.key);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                checked
                                    ? AppIcons.checkCircle
                                    : skipped
                                    ? AppIcons.removeCircleOutline
                                    : AppIcons.radioButtonUnchecked,
                                size: 20,
                                color: checked
                                    ? p.leafInk
                                    : skipped
                                    ? p.soft
                                    : p.line,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  doc.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: skipped ? p.soft : p.ink,
                                    fontWeight: FontWeight.w600,
                                    decoration: skipped
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                Text(
                                  hasFile
                                      ? b!.files.length > 1
                                            ? '${b.files.first.name} +${b.files.length - 1}'
                                            : b.files.first.name
                                      : inVault
                                      ? 'Linked from Vault'
                                      : skipped
                                      ? 'Not needed for this trip'
                                      : vaultMatches.isNotEmpty
                                      ? 'Found in Vault: ${vaultMatches.first.title}'
                                      : doc.key == 'visa' &&
                                            it.visaState != VisaState.unknown
                                      ? it.visaState.label
                                      : doc.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: hasFile ||
                                            inVault ||
                                            vaultMatches.isNotEmpty
                                        ? p.leafInk
                                        : p.soft,
                                    fontSize: 11.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (hasFile) ...[
                            if (inVault) ...[
                              _TabChipAction(
                                label: 'Vault',
                                border: p.line,
                                ink: p.soft,
                                onTap: () => openLinkedVaultItem(
                                  context,
                                  ref,
                                  linkedVaultId,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            _TabChipAction(
                              label: 'PDF ›',
                              border: p.leaf,
                              ink: p.leafInk,
                              onTap: () => openOriginalTicket(
                                context,
                                ref,
                                b!.files.first,
                              ),
                            ),
                          ] else if (inVault)
                            _TabChipAction(
                              label: 'Vault ›',
                              border: p.leaf,
                              ink: p.leafInk,
                              onTap: () => openLinkedVaultItem(
                                context,
                                ref,
                                linkedVaultId,
                              ),
                            )
                          else ...[
                            if (doc.isCustom) ...[
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () =>
                                    notifier.removeCustomDoc(doc.title),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    AppIcons.close,
                                    size: 14,
                                    color: p.soft,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (!checked)
                              _TabChipAction(
                                label: skipped ? 'Undo' : 'Skip',
                                border: p.line,
                                ink: p.soft,
                                onTap: () => notifier.toggleDocSkipped(doc.key),
                              ),
                            if (!skipped) ...[
                              const SizedBox(width: 6),
                              _TabChipAction(
                                label: vaultMatches.isNotEmpty
                                    ? 'Use Vault'
                                    : 'Add ›',
                                border: p.leaf,
                                ink: p.leafInk,
                                onTap: () async {
                                  final pick =
                                      await showAscentActionMenu<String>(
                                        context: context,
                                        title: doc.title,
                                        actions: [
                                          AscentAction(
                                            'vault',
                                            vaultMatches.isNotEmpty
                                                ? 'Pull from Vault (${vaultMatches.first.title})'
                                                : 'Pick from Vault',
                                            AppIcons.lock,
                                          ),
                                          const AscentAction(
                                            'upload',
                                            'Upload PDF or photo from phone',
                                            AppIcons.description,
                                          ),
                                        ],
                                      );
                                  if (!context.mounted || pick == null) return;
                                  if (pick == 'vault') {
                                    await pickAndLinkFromVault(
                                      context: context,
                                      ref: ref,
                                      tripId: trip.id,
                                      doc: doc,
                                    );
                                  } else {
                                    await _attachDocFile(doc);
                                  }
                                },
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            Divider(height: 1, color: p.line),
            if (_addingDoc)
              Padding(
                padding: const EdgeInsets.all(11),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _docCtrl,
                        autofocus: true,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'e.g. Trek permit, Invitation letter',
                          hintStyle: AscentTextStyles.meta.copyWith(
                            color: p.soft,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.line),
                          ),
                        ),
                        onSubmitted: (v) {
                          if (v.trim().isNotEmpty) notifier.addCustomDoc(v);
                          _docCtrl.clear();
                          setState(() => _addingDoc = false);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        if (_docCtrl.text.trim().isNotEmpty) {
                          notifier.addCustomDoc(_docCtrl.text);
                        }
                        _docCtrl.clear();
                        setState(() => _addingDoc = false);
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _addingDoc = true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(AppIcons.add, size: 16, color: p.leafInk),
                            const SizedBox(width: 6),
                            Text(
                              'Add document',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.leafInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => context.open('/vault'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      child: Text(
                        'Open Vault ›',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ];
  }
}

class _TabChipAction extends StatelessWidget {
  const _TabChipAction({
    required this.label,
    required this.border,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final Color border;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: AscentTextStyles.meta.copyWith(
          color: ink,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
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

  String _addKindFor(bool isIntl) => switch (slot) {
    BookingSlotKind.stay => 'stay',
    BookingSlotKind.cabs => 'cab',
    BookingSlotKind.passes => 'other',
    _ => isIntl ? 'flight' : 'train',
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
    final isIntl = ref.watch(tripItineraryProvider(trip.id)).isInternational;
    final addKind = _addKindFor(isIntl);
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
                          addKind: addKind,
                          isInternational: isIntl,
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
                      '/travel/add-booking?trip=${trip.id}&kind=$addKind',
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
    this.isInternational = false,
    this.placeOverride,
  });

  final TripView trip;
  final BookingSlotKind slot;
  final String title;
  final String addKind;
  final bool isInternational;
  final String? placeOverride;

  List<BookingApp> _apps() {
    final start = trip.trip.startDay ?? DateTime.now();
    final end = trip.trip.endDay ?? start;
    final people = trip.people.length;
    final place = (placeOverride?.trim().isNotEmpty ?? false)
        ? placeOverride!.trim()
        : trip.trip.name;
    final india = !isInternational;

    switch (slot) {
      case BookingSlotKind.stay:
        return bookingApps(
          BookFor.stay,
          place: place,
          start: start,
          end: end.isAfter(start) ? end : start.add(const Duration(days: 1)),
          india: india,
          people: people,
        );
      case BookingSlotKind.cabs:
        return bookingApps(
          BookFor.cab,
          place: place,
          start: start,
          end: end,
          india: india,
          people: people,
        );
      case BookingSlotKind.passes:
        return bookingApps(
          BookFor.events,
          place: place,
          start: start,
          end: end,
          india: india,
          people: people,
        );
      case BookingSlotKind.outbound:
      case BookingSlotKind.returnLeg:
        final d = slot == BookingSlotKind.returnLeg ? end : start;
        if (isInternational) {
          return bookingApps(
            BookFor.fly,
            place: place,
            start: d,
            end: d,
            india: false,
            people: people,
          );
        }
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

/// Guided progress strip + dynamic next-step CTA inside `TripBookingsV2Screen`.
/// Automatically changes as soon as a ticket/stay/doc is saved so the user
/// always sees what is DONE, what is NEXT, and can jump straight to it.
class _GuidedStepBanner extends StatelessWidget {
  const _GuidedStepBanner({
    required this.resume,
    required this.onOpenStep,
    required this.onOpenOverview,
  });

  final TripResumeState resume;
  final void Function(int? tab, String? kindHint) onOpenStep;
  final VoidCallback onOpenOverview;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return TravelV2Card(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderColor: resume.isComplete
          ? p.leaf.withValues(alpha: 0.55)
          : p.ink.withValues(alpha: 0.16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step badges row
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final b in resume.badges)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: b.done
                        ? p.leaf.withValues(alpha: 0.14)
                        : p.page,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: b.done
                          ? p.leaf.withValues(alpha: 0.45)
                          : p.line,
                    ),
                  ),
                  child: Text(
                    b.done ? '${b.label} ✓' : b.label,
                    style: AscentTextStyles.meta.copyWith(
                      color: b.done ? p.leafInk : p.soft,
                      fontSize: 11.2,
                      fontWeight: b.done ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      resume.isComplete
                          ? 'Everything is booked'
                          : 'Next · ${resume.nextTitle}',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.ink,
                        fontSize: 13.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      resume.isComplete
                          ? 'Ready for your trip overview.'
                          : '${resume.doneCount} of ${resume.totalCount} steps done · saved offline',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 11.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TravelV2Button(
                resume.isComplete ? 'Open trip →' : '${resume.nextActionLabel} →',
                key: const ValueKey('bookings_next_step_cta'),
                compact: true,
                primary: true,
                onTap: resume.isComplete
                    ? onOpenOverview
                    : () => onOpenStep(
                        switch (resume.step) {
                          TripResumeStep.hotels => 1,
                          TripResumeStep.docs => 2,
                          _ => 0,
                        },
                        resume.step == TripResumeStep.returnLeg
                            ? 'return'
                            : 'outbound',
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
