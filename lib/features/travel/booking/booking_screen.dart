import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'booking_words.dart';
import 'bookings_screen.dart';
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

  Future<void> _more(BookingView b) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: b.headline,
      actions: const [
        AscentAction('edit', 'Change', AppIcons.edit),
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
      context.open('/travel/add-booking?id=${b.id}');
      return;
    }
    final s = ref.read(bookingServiceProvider);
    final at = await s.delete(b.id);
    if (!mounted) return;
    final page = Navigator.of(context);
    AscentSnackBar.undo(
      context,
      message: b.row.expenseId == null
          ? 'Booking deleted'
          : 'Booking and its bill deleted',
      onUndo: () => s.restore(b.id, at),
    );
    page.maybePop();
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
    ref.invalidate(bookingProvider(b.id));
    ref.invalidate(tripBookingsProvider(b.row.tripId));
    if (mounted) {
      AscentSnackBar.show(context, message: 'Removed attached file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(bookingProvider(widget.id));
    final b = v.value;
    if (b == null) {
      return TravelPage(
        title: v.isLoading ? null : 'This booking was deleted',
        children: const [],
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
              final s = ref.read(bookingServiceProvider);
              final at = await s.delete(b.id);
              ref.invalidate(tripBookingsProvider(b.row.tripId));
              if (!context.mounted) return;
              AscentSnackBar.show(
                context,
                message: 'Document deleted',
                actionLabel: 'Undo',
                onAction: () => s.restore(b.id, at),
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
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: b.status == BookingStatus.confirmed
                  ? p.honeyTint
                  : p.clayTint,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              b.status == BookingStatus.waiting
                  ? '$count, still waiting'
                  : count,
              style: AscentTextStyles.button.copyWith(
                color: b.status == BookingStatus.confirmed
                    ? p.honeyInk
                    : p.clay,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (b.kind == BookingKind.train && coaches.length == 1)
          _Big(
            left: 'Coach',
            leftValue: coaches.single,
            right: r.title.contains('${r.number}') || r.number == null
                ? r.title
                : r.title == 'Train'
                ? ''
                : r.title,
            rightValue: r.number ?? '',
          )
        else
          Semantics(
            header: true,
            child: Text(
              stay || !b.kind.moves
                  ? r.title
                  : [r.number, if (r.title != b.kind.label) r.title]
                        .whereType<String>()
                        .toSet()
                        .join(' ')
                        .replaceFirst(RegExp(r'^$'), b.kind.label),
              style: travelTitle(context),
            ),
          ),
        const SizedBox(height: 14),
        _Times(b),
        if (b.kind.moves && seats.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('booking_seats'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            decoration: BoxDecoration(
              color: p.skyTint,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: 8,
              runSpacing: 14,
              children: [
                for (final (i, s) in seats.indexed)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 62),
                    child: Column(
                      children: [
                        TravelFace(name(s), i),
                        const SizedBox(height: 5),
                        Text(
                          coaches.length == 1 && s.status == 'confirmed'
                              ? s.seat ?? '–'
                              : BookingView.seatOf(s).label!,
                          style: travelHead(context, size: 23).copyWith(
                            color: s.status == 'confirmed' ? p.skyInk : p.clay,
                          ),
                        ),
                        Text(name(s), style: travelSmall(context)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        if (r.ref != null)
          TravelRow(
            key: const ValueKey('booking_ref'),
            label: rail ? 'PNR' : 'Booking number',
            title: rail && r.ref!.length == 10
                ? '${r.ref!.substring(0, 3)} ${r.ref!.substring(3, 6)} ${r.ref!.substring(6)}'
                : r.ref!,
            end: TravelChip(
              'Copy',
              onTap: () => _copy(r.ref!, rail ? 'PNR' : 'Booking number'),
            ),
          ),
        if (b.kind == BookingKind.train &&
            r.ref != null &&
            b.until.isAfter(now) &&
            !b.cancelled)
          TravelRow(
            key: const ValueKey('booking_pnr_status'),
            leading: const TravelIcon(AppIcons.sync, tone: TravelTone.clay),
            title: b.status == BookingStatus.waiting
                ? 'Has the waiting list cleared?'
                : 'Check coach and berth again',
            sub: 'Copies the PNR and opens Indian Railways',
            end: const TravelArrow(),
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
        if (r.address != null)
          TravelRow(
            leading: const TravelIcon(AppIcons.place, tone: TravelTone.leaf),
            label: stay ? 'Address' : 'Where to board',
            title: r.address!,
            end: TravelChip('Copy', onTap: () => _copy(r.address!, 'Address')),
          ),
        if (stay)
          TravelRow(
            key: const ValueKey('booking_nearby'),
            leading: const TravelIcon(AppIcons.mapFold, tone: TravelTone.honey),
            title: 'What’s nearby',
            sub: 'Places to see, food, medicine, ATM',
            end: const TravelArrow(),
            onTap: () => context.open('/travel/nearby?booking=${b.id}'),
          ),
        for (final f in b.files)
          TravelRow(
            key: ValueKey('original_${f.id}'),
            leading: const TravelIcon(
              AppIcons.description,
              tone: TravelTone.leaf,
            ),
            title: 'Original ticket',
            sub: f.name,
            end: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(
                    AppIcons.moreHoriz,
                    size: 18,
                    color: p.soft,
                  ),
                  tooltip: 'File options',
                  onPressed: () => _removeFile(b, f),
                ),
                const TravelArrow(),
              ],
            ),
            onTap: () => _original(f),
          ),
        TravelRow(
          key: const ValueKey('booking_attach_pdf'),
          leading: TravelIcon(
            AppIcons.filePdf,
            tone: b.files.isEmpty ? TravelTone.clay : TravelTone.honey,
          ),
          title: b.files.isEmpty
              ? 'Attach ticket PDF or photo'
              : 'Attach another file',
          sub: b.files.isEmpty
              ? 'Keep it offline · PDF, JPG, PNG (max 12 MB)'
              : 'Add boarding pass or updated copy',
          end: const TravelArrow(),
          onTap: () => _attachFile(b),
        ),
        if (b.until.isAfter(now) && !b.cancelled)
          TravelRow(
            leading: const TravelIcon(AppIcons.badge, tone: TravelTone.honey),
            title: 'Your ID',
            sub: 'Kept locked in Vault',
            end: const TravelArrow(),
            onTap: () => context.open('/vault'),
          ),
        if (BookingService.remindAt(r, now) != null || r.reminderId != null)
          if (!b.cancelled)
            TravelRow(
              key: const ValueKey('booking_remind'),
              leading: const TravelIcon(
                AppIcons.schedule,
                tone: TravelTone.sky,
              ),
              title: 'Remind me',
              sub: silent
                  ? 'Notifications are off, so it can’t ring. Tap to allow.'
                  : switch (BookingService.remindAt(r, now)) {
                      final at? =>
                        '${bookingDay(at)}, ${bookingTime(at, BookingKind.stay)}',
                      _ => 'Already rung',
                    },
              end: TravelTick(r.reminderId != null && !silent),
              onTap: () async {
                final turnOn = r.reminderId == null || silent;
                if (r.reminderId == null || !silent) {
                  await ref
                      .read(bookingServiceProvider)
                      .setReminder(b.id, on: turnOn);
                }
                if (!turnOn) return;
                final ok = await ref.read(travelAskAlertsProvider)();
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
            ),
        if (r.note != null && !r.note!.startsWith(ascentDocNotePrefix))
          TravelRow(
            label: stay ? 'Rooms' : 'Class',
            title: r.note!,
            line: false,
          ),
      ],
    );
  }
}

class _Big extends StatelessWidget {
  const _Big({
    required this.left,
    required this.leftValue,
    required this.right,
    required this.rightValue,
  });
  final String left, leftValue, right, rightValue;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .42,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(left, style: travelSmall(context)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                leftValue,
                key: const ValueKey('booking_coach'),
                style: travelTitle(
                  context,
                ).copyWith(fontSize: 82, height: 1, letterSpacing: -2),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('Train', style: travelSmall(context)),
            Text(rightValue, style: travelTitle(context)),
            if (right.isNotEmpty)
              Text(
                right,
                textAlign: TextAlign.end,
                style: travelSmall(context),
              ),
          ],
        ),
      ),
    ],
  );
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
        p.join(
          dir.path,
          'ticket-${DateTime.now().microsecondsSinceEpoch}.pdf',
        ),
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
                              onTap: () {
                                _openedExternally = true;
                                OpenFilex.open(_temp!.path);
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : _temp == null
                ? const SizedBox.shrink()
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
