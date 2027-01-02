import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/actions/quick_apps.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_slot_truth.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'add_booking_screen.dart';
import 'booking_words.dart';
import '../../../core/travel/travel_links.dart';
import '../redesign/travel_v4_widgets.dart';
import 'travel_look.dart';

/// Opens a booking's stored original PDF/photo directly (used by `PDF ›` chips).
Future<void> openOriginalTicket(
  BuildContext context,
  WidgetRef ref,
  ({String id, String name}) f,
) async {
  final file = await ref.read(bookingServiceProvider).file(f.id);
  if (!context.mounted) return;
  if (file == null) {
    AscentSnackBar.show(context, message: 'That file isn’t on the phone.');
    return;
  }
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => OriginalTicket(file: file)));
}

/// One booking, ready to show: coach, berths and PNR in big letters at the
/// station; the address, phone and dates at the hotel.
class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen>
    with WidgetsBindingObserver {
  Timer? _tick;
  bool _showQrBack = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run();
  }

  void _run() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The countdown sleeps with the screen.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(travelAlertsOnProvider);
      setState(() {});
      _run();
    } else {
      _tick?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _copy(String text, String what) async {
    AscentHaptics.lightImpact();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AscentSnackBar.success(context, message: '$what copied');
  }

  Future<void> _editBooking(BookingView b) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AddBookingScreen(bookingId: b.id, tripId: b.row.tripId),
      ),
    );
    if (!mounted) return;
    ref.invalidate(bookingProvider(b.id));
    ref.invalidate(tripBookingsProvider(b.row.tripId));
  }

  Future<void> _confirmAndDeleteBooking(BookingView b) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Delete "${b.headline}"?',
      content: b.row.expenseId == null
          ? 'Removes this booking from your trip. You can undo right after.'
          : 'Removes this booking and its linked bill. You can undo right after.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final s = ref.read(bookingServiceProvider);
    final page = Navigator.of(context);
    final at = await s.delete(b.id);
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: b.row.expenseId == null
          ? 'Booking deleted'
          : 'Booking and its bill deleted',
      onUndo: () => s.restore(b.id, at),
    );
    page.maybePop();
  }

  Future<void> _more(BookingView b) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: b.headline,
      actions: const [
        AscentAction('edit', 'Edit booking', AppIcons.edit),
        AscentAction(
          'delete',
          'Delete booking',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick == 'edit') {
      await _editBooking(b);
      return;
    }
    await _confirmAndDeleteBooking(b);
  }

  Future<void> _original(({String id, String name}) f) =>
      openOriginalTicket(context, ref, f);

  Future<void> _attachFile(BookingView b) async {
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
    if (!mounted) return;
    if (loaded.isEmpty) {
      AscentSnackBar.error(
        context,
        message: error ?? 'Couldn’t attach that file.',
      );
      return;
    }
    final added = await ref
        .read(bookingServiceProvider)
        .attachFiles(b.id, loaded);
    ref.invalidate(bookingProvider(b.id));
    ref.invalidate(tripBookingsProvider(b.row.tripId));
    if (!mounted) return;
    if (error != null) {
      AscentSnackBar.show(
        context,
        message: 'Attached $added file${added == 1 ? '' : 's'}. $error',
      );
    } else if (added == 0) {
      AscentSnackBar.show(
        context,
        message: 'That file is already attached to this booking.',
      );
    } else {
      AscentSnackBar.show(
        context,
        message: added == 1 ? 'Ticket PDF attached.' : '$added files attached.',
      );
    }
  }

  Future<void> _removeFile(BookingView b, ({String id, String name}) f) async {
    final ok = await showAscentActionMenu<bool>(
      context: context,
      title: f.name,
      actions: const [
        AscentAction(
          true,
          'Remove file',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (ok != true || !mounted) return;
    await ref.read(bookingServiceProvider).removeFile(f.id);
    // If removing the last file from a document booking, mark that doc unchecked
    // so Home, Bookings & Docs immediately reflect the change.
    final note = b.row.note ?? '';
    if (note.startsWith(ascentDocNotePrefix) && b.files.length <= 1) {
      final docKey = note.substring(ascentDocNotePrefix.length);
      await ref
          .read(tripItineraryProvider(b.row.tripId).notifier)
          .setDocStatus(docKey, checked: false);
    }
    ref.invalidate(bookingChangesProvider);
    ref.invalidate(bookingProvider(b.id));
    ref.invalidate(tripBookingsProvider(b.row.tripId));
    ref.invalidate(nextBookingProvider);
    ref.invalidate(tripProvider(b.row.tripId));
    ref.invalidate(tripsProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: 'PDF removed · not saved offline now.',
      actionLabel: 'Attach PDF',
      onAction: () => _attachFile(b),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(bookingProvider(widget.id));
    final b = v.value;
    if (b == null) {
      final loading = v.isLoading;
      return TravelPage(
        onBack: () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).maybePop();
          } else {
            context.go('/travel');
          }
        },
        title: loading
            ? null
            : (v.hasError ? 'Couldn’t load booking' : 'Booking not found'),
        lead: loading
            ? null
            : (v.hasError
                  ? 'Could not load this booking right now.'
                  : 'This booking may have been deleted.'),
        footer: loading
            ? null
            : TravelButton('Go to Travel', onTap: () => context.go('/travel')),
        children: loading
            ? const [
                SizedBox(height: 80),
                Center(child: CircularProgressIndicator()),
              ]
            : const [],
      );
    }
    final trip = ref.watch(tripProvider(b.row.tripId)).value;
    String name(BookingSeatRow s) => s.personId != null && trip != null
        ? trip.nameOf(s.personId)
        : s.name ?? 'Seat ${s.position + 1}';
    final p = context.travel;
    final r = b.row;
    if (isDocBooking(b)) {
      return TravelPage(
        title: r.title,
        lead: 'Saved offline on this phone — no internet needed.',
        actions: [
          TravelRoundButton(
            icon: AppIcons.deleteOutline,
            label: 'Delete',
            onTap: () async {
              final ok = await AscentDialog.confirm(
                context: context,
                title: 'Delete "${r.title}"?',
                content:
                    'Removes this saved document from your trip. You can undo right after.',
                confirmLabel: 'Delete',
                isDestructive: true,
              );
              if (ok != true || !context.mounted) return;
              final s = ref.read(bookingServiceProvider);
              final itNotifier = ref.read(
                tripItineraryProvider(b.row.tripId).notifier,
              );
              final note = b.row.note ?? '';
              final docKey = note.startsWith(ascentDocNotePrefix)
                  ? note.substring(ascentDocNotePrefix.length)
                  : null;
              final at = await s.delete(b.id);
              if (docKey != null) {
                await itNotifier.setDocStatus(docKey, checked: false);
              }
              ref.invalidate(bookingChangesProvider);
              ref.invalidate(tripBookingsProvider(b.row.tripId));
              ref.invalidate(tripProvider(b.row.tripId));
              ref.invalidate(tripsProvider);
              if (!context.mounted) return;
              AscentSnackBar.show(
                context,
                message: 'Document deleted',
                actionLabel: 'Undo',
                onAction: () async {
                  await s.restore(b.id, at);
                  if (docKey != null) {
                    await itNotifier.setDocStatus(docKey, checked: true);
                  }
                },
              );
              Navigator.of(context).maybePop();
            },
          ),
        ],
        footer: TravelButton(
          'Add PDF or photo',
          key: const ValueKey('doc_add_file'),
          onTap: () => _attachFile(b),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: p.leaf.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                b.files.isEmpty
                    ? 'No file attached yet'
                    : '${b.files.length} ${b.files.length == 1 ? 'file' : 'files'} saved offline',
                style: AscentTextStyles.meta.copyWith(
                  color: p.leafInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (b.files.isEmpty)
            TravelNote(
              tone: TravelTone.leaf,
              child: Text(
                'Tap "Add PDF or photo" below to save a copy offline.',
                style: travelBody(context),
              ),
            )
          else
            for (final f in b.files)
              TravelRow(
                leading: const TravelIcon(
                  AppIcons.description,
                  tone: TravelTone.leaf,
                ),
                title: f.name,
                sub: 'Tap to open · remove with trash icon',
                end: IconButton(
                  icon: Icon(AppIcons.deleteOutline, size: 18, color: p.soft),
                  onPressed: () => _removeFile(b, f),
                ),
                onTap: () => _original(f),
              ),
        ],
      );
    }
    final now = DateTime.now();
    // Set, but the phone won't let it ring.
    final silent =
        r.reminderId != null &&
        ref.watch(travelAlertsOnProvider).value == false;
    final count = bookingCountdown(b, now);
    final stay = b.kind == BookingKind.stay;
    final seats = b.seats.where((s) => BookingView.seatOf(s).label != null);
    final coaches = {
      for (final s in seats)
        if (s.coach != null) s.coach!,
    };
    final rail = b.kind == BookingKind.train || b.kind == BookingKind.flight;
    return TravelPage(
      actions: [
        TravelRoundButton(
          icon: AppIcons.iosShare,
          label: 'Share',
          onTap: () => showShareMenu(
            context,
            bookingShareText(b, (id) => trip?.nameOf(id) ?? 'Someone'),
            title: 'Share booking',
          ),
        ),
        TravelRoundButton(
          icon: AppIcons.moreHoriz,
          label: 'More',
          onTap: () => _more(b),
        ),
      ],
      footer: stay
          ? TravelButtons([
              if (r.phone != null)
                TravelButton(
                  'Call',
                  icon: AppIcons.phoneCall,
                  look: TravelButtonLook.honey,
                  onTap: () => callNumber(context, ref, r.phone!),
                ),
              TravelButton(
                'Take me there',
                key: const ValueKey('booking_maps'),
                onTap: () => openMaps(context, ref, to: r.address ?? r.title),
              ),
            ])
          : b.kind.moves
          ? TravelButton(
              b.kind == BookingKind.cab
                  ? 'See the way on Maps'
                  : 'Take me to ${b.kind == BookingKind.flight
                        ? 'the airport'
                        : b.kind == BookingKind.train
                        ? 'the station'
                        : 'the bus'}',
              key: const ValueKey('booking_maps'),
              onTap: () => openMaps(
                context,
                ref,
                from: b.kind == BookingKind.cab ? r.fromPlace : null,
                to: b.kind == BookingKind.cab
                    ? r.toPlace
                    : r.address ??
                          '${r.fromPlace ?? ''} ${b.kind == BookingKind.flight
                              ? 'airport'
                              : b.kind == BookingKind.train
                              ? 'railway station'
                              : 'bus stand'}',
              ),
            )
          : null,
      children: [
        // ONE unified, executive Apple Wallet 3D flip Boarding-Pass / Voucher card.
        WalletFlipPass(
          flipped: _showQrBack,
          front: Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.line),
              boxShadow: Theme.of(context).brightness == Brightness.dark
                  ? null
                  : [
                      BoxShadow(
                        color: p.ink.withValues(alpha: 0.045),
                        blurRadius: 12,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Signature Harbor Navy boarding-pass header
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [p.heroTop, p.heroBottom],
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.heroPill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          bookingIcon(b.kind),
                          size: 20,
                          color: p.heroInk,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              b.kind.label.toUpperCase(),
                              style: AscentTextStyles.eyebrow.copyWith(
                                color: p.heroMuted,
                                fontSize: 10.5,
                                letterSpacing: 0.9,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Semantics(
                              header: true,
                              child: Text(
                                stay || !b.kind.moves
                                    ? r.title
                                    : [
                                            if (r.number != null) r.number!,
                                            if (r.title != b.kind.label &&
                                                !(r.number != null &&
                                                    r.title.contains(
                                                      r.number!,
                                                    )))
                                              r.title,
                                          ]
                                          .join(' · ')
                                          .replaceFirst(
                                            RegExp(r'^$'),
                                            b.kind.label,
                                          ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.cardTitle.copyWith(
                                  color: p.heroInk,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: p.heroPill,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: p.heroInk.withValues(alpha: 0.2),
                              ),
                            ),
                            child: Text(
                              b.status == BookingStatus.waiting
                                  ? '$count · WL'
                                  : count,
                              style: AscentTextStyles.meta.copyWith(
                                color: p.heroInk,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Material(
                            color: p.heroPill,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              key: const ValueKey('wallet_flip_front_btn'),
                              onTap: () {
                                AscentHaptics.selectionClick();
                                setState(() => _showQrBack = true);
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      AppIcons.swapHoriz,
                                      size: 13,
                                      color: p.heroInk,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Pass QR',
                                      style: AscentTextStyles.meta.copyWith(
                                        color: p.heroInk,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.line),
                // Route / Check-in–out row
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: _Times(b),
                ),
                // Signature Apple Wallet-style dashed perforation divider with side notches
                if (r.ref != null ||
                    (b.kind == BookingKind.train && coaches.length == 1) ||
                    (r.note != null &&
                        !r.note!.startsWith(ascentDocNotePrefix)) ||
                    (r.price != null && r.price! > 0) ||
                    (stay && r.phone != null)) ...[
                  _TicketPerforation(notchColor: p.page, lineColor: p.line),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Wrap(
                      spacing: 20,
                      runSpacing: 12,
                      children: [
                        if (r.ref != null)
                          _DetailField(
                            key: const ValueKey('booking_ref'),
                            label: rail ? 'PNR' : 'BOOKING REF',
                            value: rail && r.ref!.length == 10
                                ? '${r.ref!.substring(0, 3)} ${r.ref!.substring(3, 6)} ${r.ref!.substring(6)}'
                                : r.ref!,
                            trailing: Icon(
                              AppIcons.copy,
                              size: 14,
                              color: p.leafInk,
                            ),
                            onTap: () =>
                                _copy(r.ref!, rail ? 'PNR' : 'Booking number'),
                          ),
                        if (b.kind == BookingKind.train && coaches.length == 1)
                          _DetailField(
                            label: 'COACH',
                            value: coaches.single,
                            valueKey: const ValueKey('booking_coach'),
                          ),
                        if (r.note != null &&
                            !r.note!.startsWith(ascentDocNotePrefix))
                          _DetailField(
                            label: stay ? 'ROOMS' : 'CLASS',
                            value: r.note!,
                          ),
                        if (r.price != null && r.price! > 0)
                          _DetailField(
                            label: 'FARE',
                            value:
                                '₹${r.price!.toStringAsFixed(r.price! % 1 == 0 ? 0 : 2)}',
                            trailing: Icon(
                              AppIcons.edit,
                              size: 13.5,
                              color: p.leafInk,
                            ),
                            onTap: () => _editBooking(b),
                          ),
                        if (stay && r.phone != null)
                          _DetailField(
                            label: 'PHONE',
                            value: r.phone!,
                            trailing: Icon(
                              AppIcons.copy,
                              size: 14,
                              color: p.leafInk,
                            ),
                            onTap: () => _copy(r.phone!, 'Phone'),
                          ),
                      ],
                    ),
                  ),
                ],
                // Compact passenger & seat rows inside the same card
                if (b.kind.moves && seats.isNotEmpty) ...[
                  Divider(height: 1, color: p.line),
                  Padding(
                    key: const ValueKey('booking_seats'),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PASSENGERS',
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: p.soft,
                            fontSize: 10.5,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final (i, s) in seats.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name(s),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.body.copyWith(
                                    color: p.ink,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: s.status == 'confirmed'
                                      ? p.skyTint
                                      : p.clayTint,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  BookingView.seatOf(s).label!,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: s.status == 'confirmed'
                                        ? p.skyInk
                                        : p.clay,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                // Boarding point / hotel address inside the same card
                if (r.address != null) ...[
                  Divider(height: 1, color: p.line),
                  InkWell(
                    onTap: () => _copy(r.address!, 'Address'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(AppIcons.place, size: 16, color: p.soft),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stay ? 'ADDRESS' : 'BOARDING AT',
                                  style: AscentTextStyles.eyebrow.copyWith(
                                    color: p.soft,
                                    fontSize: 10.5,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  r.address!,
                                  style: AscentTextStyles.body.copyWith(
                                    color: p.ink,
                                    fontSize: 14,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(AppIcons.copy, size: 15, color: p.leafInk),
                        ],
                      ),
                    ),
                  ),
                ],
                // ONE unified ticket / voucher files home right inside the card.
                // Uses shared bookingNeedsPdf(b) so informal/host/address-only
                // stays never falsely show a red PDF missing error!
                Divider(height: 1, color: p.line),
                if (bookingNeedsPdf(b))
                  InkWell(
                    key: const ValueKey('booking_pdf_missing_alert'),
                    onTap: () => _attachFile(b),
                    child: Container(
                      color: p.clayTint,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.filePdf, size: 18, color: p.clay),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'No offline PDF yet · tap to attach',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.clay,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Icon(AppIcons.chevronRight, size: 18, color: p.clay),
                        ],
                      ),
                    ),
                  )
                else ...[
                  for (final (i, f) in b.files.indexed) ...[
                    if (i > 0) Divider(height: 1, color: p.line),
                    InkWell(
                      key: ValueKey('original_${f.id}'),
                      onTap: () => _original(f),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(AppIcons.filePdf, size: 18, color: p.leafInk),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    f.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.body.copyWith(
                                      color: p.ink,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'Saved offline · tap to open',
                                    style: AscentTextStyles.meta.copyWith(
                                      color: p.soft,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                AppIcons.deleteOutline,
                                size: 17,
                                color: p.soft,
                              ),
                              tooltip: 'Remove file',
                              onPressed: () => _removeFile(b, f),
                            ),
                            Icon(
                              AppIcons.chevronRight,
                              size: 18,
                              color: p.soft,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (b.files.isNotEmpty) Divider(height: 1, color: p.line),
                  InkWell(
                    key: const ValueKey('booking_attach_pdf'),
                    onTap: () => _attachFile(b),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.add, size: 18, color: p.leafInk),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              b.files.isEmpty
                                  ? 'Attach PDF or photo (optional)'
                                  : 'Attach another PDF or photo',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.leafInk,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Icon(AppIcons.chevronRight, size: 18, color: p.soft),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          back: WalletPassQrBack(
            title: r.number != null ? '${r.number!} · ${r.title}' : r.title,
            subtitle: [
              if ((r.fromPlace ?? '').isNotEmpty &&
                  (r.toPlace ?? '').isNotEmpty)
                '${r.fromPlace} → ${r.toPlace}'
              else
                b.kind.label,
              count,
            ].join(' · '),
            qrPayload: [
              b.kind.label.toUpperCase(),
              if (r.number != null) r.number!,
              r.title,
              if ((r.fromPlace ?? '').isNotEmpty &&
                  (r.toPlace ?? '').isNotEmpty)
                '${r.fromPlace}->${r.toPlace}',
              if (r.ref != null) 'REF:${r.ref}',
              if (coaches.length == 1) 'COACH:${coaches.single}',
              if (seats.isNotEmpty)
                'SEAT:${seats.map((s) => BookingView.seatOf(s).label ?? '').where((s) => s.isNotEmpty).join(",")}',
            ].join(' | '),
            refLabel: rail ? 'PNR' : 'Ref',
            refValue: r.ref,
            onCopyRef: r.ref == null
                ? null
                : () => _copy(r.ref!, rail ? 'PNR' : 'Booking number'),
            onShareSafe: () => showShareMenu(
              context,
              bookingShareText(b, (id) => trip?.nameOf(id) ?? 'Someone'),
              title: 'Share booking',
            ),
            onFlipBack: () => setState(() => _showQrBack = false),
            onOpenPdf: () =>
                b.files.isNotEmpty ? _original(b.files.first) : _attachFile(b),
            pdfButtonLabel: b.files.isNotEmpty
                ? 'Open Ticket PDF'
                : 'Attach Ticket PDF',
            metaChips: [
              if (coaches.length == 1) ('Coach', coaches.single),
              if (seats.isNotEmpty)
                (
                  'Seats',
                  seats
                      .map((s) => BookingView.seatOf(s).label ?? '')
                      .where((s) => s.isNotEmpty)
                      .join(', '),
                ),
              if (r.ref != null)
                (
                  rail ? 'PNR' : 'Ref',
                  rail && r.ref!.length == 10
                      ? '${r.ref!.substring(0, 3)} ${r.ref!.substring(3, 6)} ${r.ref!.substring(6)}'
                      : r.ref!,
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Real-life Quick Live Adjust bar: delay / cancel-restore / IDs in 1 tap.
        Row(
          spacing: 8,
          children: [
            if (b.kind.moves && !b.cancelled)
              Expanded(
                child: TravelButton(
                  '+30m delay',
                  key: const ValueKey('booking_delay_30m'),
                  icon: AppIcons.schedule,
                  look: TravelButtonLook.plain,
                  onTap: () async {
                    final svc = ref.read(bookingServiceProvider);
                    final prev = await svc.shiftBookingTime(b.id, 30);
                    if (prev == null || !context.mounted) return;
                    ref.invalidate(bookingProvider(b.id));
                    ref.invalidate(tripBookingsProvider(b.row.tripId));
                    AscentHaptics.lightImpact();
                    AscentSnackBar.undo(
                      context,
                      message: 'Shifted departure by +30 min',
                      onUndo: () async {
                        await svc.setBookingTimes(
                          b.id,
                          startAt: prev.startAt,
                          endAt: prev.endAt,
                        );
                        ref.invalidate(bookingProvider(b.id));
                        ref.invalidate(tripBookingsProvider(b.row.tripId));
                      },
                    );
                  },
                ),
              ),
            Expanded(
              child: TravelButton(
                b.cancelled ? 'Restore' : 'Cancel leg',
                key: const ValueKey('booking_toggle_cancelled'),
                icon: b.cancelled ? AppIcons.check : AppIcons.close,
                look: TravelButtonLook.plain,
                onTap: () async {
                  final svc = ref.read(bookingServiceProvider);
                  final nextStatus = b.cancelled
                      ? BookingStatus.confirmed
                      : BookingStatus.cancelled;
                  final prevStatus = await svc.setBookingStatus(
                    b.id,
                    nextStatus,
                  );
                  if (prevStatus == null || !context.mounted) return;
                  ref.invalidate(bookingProvider(b.id));
                  ref.invalidate(tripBookingsProvider(b.row.tripId));
                  AscentHaptics.mediumImpact();
                  AscentSnackBar.undo(
                    context,
                    message: nextStatus == BookingStatus.cancelled
                        ? 'Marked cancelled'
                        : 'Restored booking',
                    onUndo: () async {
                      final back = BookingStatus.values.firstWhere(
                        (s) => s.name == prevStatus,
                        orElse: () => BookingStatus.confirmed,
                      );
                      await svc.setBookingStatus(b.id, back);
                      ref.invalidate(bookingProvider(b.id));
                      ref.invalidate(tripBookingsProvider(b.row.tripId));
                    },
                  );
                },
              ),
            ),
            Expanded(
              child: TravelButton(
                'Edit',
                key: const ValueKey('booking_edit'),
                icon: AppIcons.edit,
                look: TravelButtonLook.plain,
                onTap: () => _editBooking(b),
              ),
            ),
          ],
        ),
        if (b.kind.moves && !b.cancelled && b.until.isAfter(now)) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Book a ride',
                style: AscentTextStyles.caption.copyWith(color: p.soft),
              ),
              for (final app in rideQuickApps)
                TravelChip(
                  app.name,
                  on: false,
                  onTap: () =>
                      openQuickApp(context, ref.read(openAppsProvider), app),
                ),
            ],
          ),
        ],
        if ((b.kind == BookingKind.train &&
                r.ref != null &&
                b.until.isAfter(now) &&
                !b.cancelled) ||
            ((BookingService.remindAt(r, now) != null ||
                    r.reminderId != null) &&
                !b.cancelled)) ...[
          const SizedBox(height: 12),
          // Contextual utility card (shown ONLY when an actionable item exists).
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (b.kind == BookingKind.train &&
                    r.ref != null &&
                    b.until.isAfter(now) &&
                    !b.cancelled)
                  _CardActionRow(
                    key: const ValueKey('booking_pnr_status'),
                    icon: AppIcons.sync,
                    label: b.status == BookingStatus.waiting
                        ? 'Check waitlist status'
                        : 'Check live PNR status',
                    sub: 'Copies PNR & opens Indian Railways',
                    onTap: () async {
                      await _copy(r.ref!, 'PNR');
                      await ref
                          .read(openAppsProvider)
                          .view(
                            Uri.parse(
                              'https://www.indianrail.gov.in/enquiry/PNR/PnrEnquiry.html?locale=en',
                            ),
                          );
                    },
                  ),
                if (b.kind == BookingKind.train &&
                    r.ref != null &&
                    b.until.isAfter(now) &&
                    !b.cancelled &&
                    (BookingService.remindAt(r, now) != null ||
                        r.reminderId != null))
                  Divider(height: 1, indent: 46, color: p.line),
                if ((BookingService.remindAt(r, now) != null ||
                        r.reminderId != null) &&
                    !b.cancelled)
                  InkWell(
                    key: const ValueKey('booking_remind'),
                    onTap: () async {
                      final turnOn = r.reminderId == null || silent;
                      if (r.reminderId == null || !silent) {
                        await ref
                            .read(bookingServiceProvider)
                            .setReminder(b.id, on: turnOn);
                      }
                      if (!turnOn || !context.mounted) return;
                      final ok = await ref.read(travelAskAlertsProvider)();
                      if (!context.mounted) return;
                      ref.invalidate(travelAlertsOnProvider);
                      if (!ok && context.mounted) {
                        AscentSnackBar.show(
                          context,
                          message:
                              'Allow notifications for Ascent in your phone’s '
                              'settings, then it can ring.',
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Icon(AppIcons.schedule, size: 19, color: p.leafInk),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Reminder alert',
                                  style: AscentTextStyles.body.copyWith(
                                    color: p.ink,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  silent
                                      ? 'Notifications off · tap to enable'
                                      : switch (BookingService.remindAt(
                                          r,
                                          now,
                                        )) {
                                          final at? =>
                                            '${bookingDay(at)}, ${bookingTime(at, BookingKind.stay)}',
                                          _ => 'Already sent',
                                        },
                                  style: AscentTextStyles.meta.copyWith(
                                    color: p.soft,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            r.reminderId != null && !silent
                                ? AppIcons.notificationsActive
                                : AppIcons.notificationsOff,
                            size: 18,
                            color: r.reminderId != null && !silent
                                ? p.leafInk
                                : p.soft,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TicketPerforation extends StatelessWidget {
  const _TicketPerforation({required this.notchColor, required this.lineColor});
  final Color notchColor;
  final Color lineColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 18,
    child: CustomPaint(
      painter: _PerforationPainter(
        notchColor: notchColor,
        lineColor: lineColor,
      ),
    ),
  );
}

class _PerforationPainter extends CustomPainter {
  const _PerforationPainter({
    required this.notchColor,
    required this.lineColor,
  });
  final Color notchColor;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const notchR = 8.0;
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.1;
    var x = notchR + 8;
    final endX = size.width - notchR - 8;
    while (x < endX) {
      canvas.drawLine(
        Offset(x, cy),
        Offset((x + 5).clamp(x, endX), cy),
        linePaint,
      );
      x += 10;
    }
    final notchPaint = Paint()..color = notchColor;
    canvas
      ..drawCircle(Offset(0, cy), notchR, notchPaint)
      ..drawCircle(Offset(size.width, cy), notchR, notchPaint)
      ..drawArc(
        Rect.fromCircle(center: Offset(0, cy), radius: notchR),
        -1.57,
        3.14,
        false,
        linePaint..style = PaintingStyle.stroke,
      )
      ..drawArc(
        Rect.fromCircle(center: Offset(size.width, cy), radius: notchR),
        1.57,
        3.14,
        false,
        linePaint,
      );
  }

  @override
  bool shouldRepaint(covariant _PerforationPainter old) =>
      old.notchColor != notchColor || old.lineColor != lineColor;
}

class _DetailField extends StatelessWidget {
  const _DetailField({
    super.key,
    required this.label,
    required this.value,
    this.valueKey,
    this.trailing,
    this.onTap,
  });
  final String label;
  final String value;
  final Key? valueKey;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AscentTextStyles.eyebrow.copyWith(
            color: p.soft,
            fontSize: 10.2,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              key: valueKey,
              style: AscentTextStyles.tabular(AscentTextStyles.body).copyWith(
                color: p.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
      ],
    );
    if (onTap == null) return body;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
        child: body,
      ),
    );
  }
}

class _CardActionRow extends StatelessWidget {
  const _CardActionRow({
    super.key,
    required this.icon,
    required this.label,
    this.sub,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String? sub;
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
            Icon(icon, size: 19, color: p.leafInk),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AscentTextStyles.body.copyWith(
                      color: p.ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (sub != null)
                    Text(
                      sub!,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: p.soft),
          ],
        ),
      ),
    );
  }
}

/// The two ends: leave and reach, or check in and check out.
class _Times extends StatelessWidget {
  const _Times(this.b);
  final BookingView b;

  @override
  Widget build(BuildContext context) {
    final r = b.row;
    final stay = b.kind == BookingKind.stay;
    Widget side(
      String what,
      DateTime? at,
      bool timed,
      String? place,
      bool end,
    ) => Expanded(
      child: Column(
        crossAxisAlignment: end
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(what, style: travelSmall(context)),
          Text(
            at == null
                ? '–'
                : timed
                ? bookingTime(at, b.kind)
                : bookingDay(at),
            textAlign: end ? TextAlign.end : TextAlign.start,
            style: travelHead(context, size: 24),
          ),
          Text(
            [if (at != null && timed) bookingDay(at), ?place].join('\n'),
            textAlign: end ? TextAlign.end : TextAlign.start,
            style: travelSmall(context),
          ),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        side(
          stay
              ? 'Check in'
              : b.kind.moves
              ? 'Leaves'
              : 'Starts',
          r.startAt,
          r.startTimed,
          b.kind.moves ? r.fromPlace : null,
          false,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 25, 10, 0),
          child: Icon(
            AppIcons.arrowForward,
            size: 20,
            color: context.travel.soft,
          ),
        ),
        side(
          stay
              ? 'Check out'
              : b.kind.moves
              ? 'Reaches'
              : 'Ends',
          r.endAt,
          r.endTimed,
          b.kind.moves ? r.toPlace : null,
          true,
        ),
      ],
    );
  }
}

/// The ticket exactly as it was handed over: pinch to zoom.
class OriginalTicket extends StatefulWidget {
  const OriginalTicket({super.key, required this.file});
  final TicketFile file;
  @override
  State<OriginalTicket> createState() => _OriginalTicketState();
}

class _OriginalTicketState extends State<OriginalTicket> {
  File? _temp;
  bool _failed = false;
  bool _openedExternally = false;
  bool get _pdf {
    final b = widget.file.bytes;
    return b.length >= 4 && String.fromCharCodes(b.take(4)) == '%PDF';
  }

  @override
  void initState() {
    super.initState();
    if (_pdf) _write();
  }

  /// The PDF viewer needs a file; it lives in private cache while open.
  Future<void> _write() async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File(
        p.join(dir.path, 'ticket-${DateTime.now().microsecondsSinceEpoch}.pdf'),
      );
      await f.writeAsBytes(widget.file.bytes, flush: true);
      if (mounted) setState(() => _temp = f);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    if (!_openedExternally) {
      _temp?.delete().ignore();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.travel.wash,
    body: SafeArea(
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 8),
              TravelRoundButton(
                icon: AppIcons.arrowBack,
                label: 'Back',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Text(
                  widget.file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: travelStrong(context),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
          Expanded(
            child: !_pdf
                ? InteractiveViewer(
                    maxScale: 6,
                    child: Center(
                      child: Image.memory(
                        widget.file.bytes,
                        errorBuilder: (_, _, _) => Text(
                          'This picture can’t be shown.',
                          style: travelBody(context),
                        ),
                      ),
                    ),
                  )
                : _failed
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'This PDF may have a password. Open it in your PDF app.',
                            textAlign: TextAlign.center,
                            style: travelBody(context),
                          ),
                          if (_temp != null) ...[
                            const SizedBox(height: 16),
                            TravelButton(
                              'Open in another app',
                              onTap: () async {
                                final res = await OpenFilex.open(_temp!.path);
                                if (res.type == ResultType.done) {
                                  _openedExternally = true;
                                } else if (context.mounted) {
                                  AscentSnackBar.error(
                                    context,
                                    message: 'No PDF app found on this phone.',
                                  );
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : _temp == null
                ? const Center(child: CircularProgressIndicator())
                : PDFView(
                    filePath: _temp!.path,
                    onError: (_) {
                      if (mounted) setState(() => _failed = true);
                    },
                    onPageError: (_, _) {
                      if (mounted) setState(() => _failed = true);
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
