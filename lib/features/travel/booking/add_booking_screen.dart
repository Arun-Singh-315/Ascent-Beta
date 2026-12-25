import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_sms.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/travel_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../travel_ui.dart' show rupees;
import '../journey/trip_journey.dart';
import '../journey/trip_overview.dart';
import 'booking_words.dart';
import 'ticket_found.dart';
import 'travel_look.dart';

enum _Stage { hand, reading, check, form }

/// One ticket on its way in.
class _Item {
  _Item({this.path, this.text});
  final String? path;
  String? text;
  TicketFile? file;
  TicketDraft draft = const TicketDraft();
  String? problem;
  TicketLocked? locked;
  BookingView? existing;
  bool done = false;
  bool get readable => problem == null && locked == null && !draft.isEmpty;
}

/// Spot ticket messages, on or off, where tickets are handed over.
class _SmsSwitch extends ConsumerWidget {
  const _SmsSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(ticketSmsProvider).isOn;
    return Semantics(
      toggled: on,
      child: PhotoGlass(
        key: const ValueKey('ticket_sms'),
        onTap: () => setTicketSms(context, ref, on: !on),
        child: Row(
          children: [
            const Icon(AppIcons.chatText, color: TravelPalette.onPhoto),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spot ticket messages',
                    style: travelStrong(
                      context,
                    ).copyWith(color: TravelPalette.onPhoto),
                  ),
                  Text(
                    on
                        ? 'On. I ask before adding one'
                        : 'A booking SMS comes, I ask if it’s for your trip',
                    style: AscentTextStyles.meta.copyWith(
                      color: TravelPalette.onPhoto,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            TravelTick(on),
          ],
        ),
      ),
    );
  }
}

/// Already booked? Hand over tickets (photos, PDFs, an SMS, or shared from
/// another app) or type one line; check once; the trip builds itself.
class AddBookingScreen extends ConsumerStatefulWidget {
  const AddBookingScreen({
    super.key,
    this.tripId,
    this.bookingId,
    this.kind,
    this.next = false,
  });

  /// Part of planning a trip: saving goes on to the next question.
  final bool next;

  /// The trip to add to; null finds or makes one.
  final String? tripId;

  /// Edits this booking instead.
  final String? bookingId;
  final BookingKind? kind;

  @override
  ConsumerState<AddBookingScreen> createState() => _AddBookingScreenState();
}

class _AddBookingScreenState extends ConsumerState<AddBookingScreen> {
  _Stage _stage = _Stage.hand;
  var _items = <_Item>[];
  int _at = 0;
  TicketDraft _draft = const TicketDraft();
  bool _typedOnly = false, _saving = false;
  bool _bill = true, _remind = true;
  String? _tripId, _paidBy, _lastTrip;
  bool _newTrip = false;

  /// The message this was spotted in, so it isn't offered again.
  String? _sms;

  /// The booking already saved with this ticket's number.
  BookingView? _same;

  /// Files kept when the user switches to manual entry after a failed or
  /// locked PDF read, so the original PDF is still attached on save.
  List<TicketFile> _keptFiles = const [];

  /// Names to choose from when none on the ticket is known to be you.
  List<String> _who = const [];
  String? _me;
  final _line = TextEditingController();

  /// Fields the person set by hand: typing the line again never undoes them.
  final _hand = <String, TicketDraft Function(TicketDraft)>{};
  TicketDraft _base = const TicketDraft();

  @override
  void initState() {
    super.initState();
    _tripId = widget.tripId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    if (widget.bookingId != null) {
      final b = await ref
          .read(bookingServiceProvider)
          .booking(widget.bookingId!);
      if (!mounted || b == null) return;
      setState(() {
        _base = _draft = b.toDraft();
        _tripId = b.row.tripId;
        _typedOnly = true;
        _bill = false;
        _remind = b.row.reminderId != null;
        _stage = _Stage.form;
      });
      return;
    }
    final shared = ref.read(sharedTicketsProvider.notifier).take();
    if (shared != null) {
      _sms = shared.sms;
      await _take([
        for (final f in shared.files) _Item(path: f),
        if (shared.text != null) _Item(text: shared.text),
      ]);
    }
    // Always keep _Stage.hand visible so Upload PDF / Screenshot / Paste SMS /
    // Manual entry are all reachable. widget.kind acts purely as a hint for
    // parsing and manual entry defaults.
  }

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  // ── Hand over and read ─────────────────────────────────────────────────

  Future<void> _pick() async {
    try {
      final p = await ref.read(ticketSourceProvider).pick();
      if (mounted && p.isNotEmpty) {
        await _take([for (final x in p) _Item(path: x)]);
      }
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Couldn’t open your files.');
      }
    }
  }

  Future<void> _photo() async {
    try {
      final p = await ref.read(ticketSourceProvider).camera();
      if (mounted && p != null) await _take([_Item(path: p)]);
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Couldn’t open the camera.');
      }
    }
  }

  Future<void> _paste() async {
    final t = (await ref.read(ticketSourceProvider).clipboard())?.trim() ?? '';
    if (!mounted) return;
    if (t.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'Nothing copied yet. Copy the booking SMS first.',
      );
      return;
    }
    await _take([_Item(text: t)]);
  }

  Future<void> _take(List<_Item> items) async {
    setState(() {
      _items = items.take(12).toList();
      _at = 0;
      _typedOnly = false;
      _stage = _Stage.reading;
    });
    for (final i in _items) {
      await _read(i);
      if (!mounted) return;
      setState(() => i.done = true);
    }
    _join();
    // They already said yes to this one: straight to its details.
    if (_sms != null && _good.length == 1) return _check(0);
    setState(() {});
  }

  Future<void> _read(_Item i, {String? password}) async {
    final src = ref.read(ticketSourceProvider);
    final s = ref.read(bookingServiceProvider);
    i
      ..problem = null
      ..locked = null;
    try {
      if (i.path != null) {
        i.file ??= await src.load(i.path!);
        i.existing = await s.byFile(i.file!.hash);
        i.text = await src.read(i.path!, password: password);
      }
      i.draft = const TicketParser().parse(
        i.text ?? '',
        now: DateTime.now(),
        hint: widget.kind,
        photo: i.path != null,
      );
      if (i.draft.isEmpty) i.problem = 'No booking details found in this one.';
    } on TicketLocked catch (e) {
      i.locked = e;
    } on TicketUnreadable catch (e) {
      i.problem = e.reason;
    } catch (_) {
      i.problem = 'This one could not be read.';
    }
  }

  /// Two photos of one ticket become one booking.
  void _join() {
    final out = <_Item>[];
    for (final i in _items) {
      final twin = i.draft.ref == null
          ? null
          : out
                .where(
                  (o) =>
                      o.readable &&
                      i.readable &&
                      o.draft.ref == i.draft.ref &&
                      o.draft.kind == i.draft.kind &&
                      (o.draft.number == i.draft.number ||
                          i.draft.number == null),
                )
                .firstOrNull;
      if (twin == null) {
        out.add(i);
      } else {
        twin.draft = _over(twin.draft, i.draft, keep: true);
      }
    }
    _items = out;
  }

  Future<void> _unlock(_Item i) async {
    final pass = await _askText(
      context,
      title: 'Password for this PDF',
      hint: 'Often your date of birth or phone number',
      hidden: true,
    );
    if (pass == null || pass.isEmpty || !mounted) return;
    setState(() => i.done = false);
    await _read(i, password: pass);
    if (mounted) setState(() => i.done = true);
  }

  // ── Check and type ─────────────────────────────────────────────────────

  List<_Item> get _good => _items.where((i) => i.readable).toList();

  Future<void> _check(int at) async {
    final i = _good[at];
    setState(() {
      _at = at;
      _base = _draft = i.draft;
      _hand.clear();
      _line.clear();
      _bill = (i.draft.price ?? 0) > 0;
      _remind = true;
      _who = const [];
      _me = null;
      _same = null;
      _stage = _Stage.check;
    });
    await _findTrip();
    final who = await ref.read(bookingServiceProvider).whoIsMe(_draft);
    if (mounted) setState(() => _who = who);
  }

  /// Shows which trip this will join.
  Future<void> _findTrip() async {
    final s = ref.read(bookingServiceProvider);
    final same = widget.bookingId == null ? await s.sameAs(_draft) : null;
    // The same PNR again, maybe from another file: this updates it.
    if (mounted) setState(() => _same = same);
    if (_tripId != null || _newTrip) return;
    final t = same?.row.tripId ?? (await s.tripFor(_draft))?.id;
    if (mounted && t != null) setState(() => _tripId = t);
  }

  void _type([BookingKind? kind, List<TicketFile> keep = const []]) =>
      setState(() {
        _keptFiles = keep;
        _items = [];
        _typedOnly = true;
        _hand.clear();
        _base = _draft = TicketDraft(
          kind: kind ?? widget.kind ?? BookingKind.train,
        );
        _line.clear();
        _bill = true;
        _remind = true;
        _stage = _Stage.form;
      });

  static TicketDraft _over(TicketDraft a, TicketDraft b, {bool keep = false}) {
    T? f<T>(T? x, T? y) => keep ? x ?? y : y ?? x;
    final startB = keep ? a.start == null : b.start != null;
    final endB = keep ? a.end == null : b.end != null;
    return a.copyWith(
      title: () => f(a.title, b.title),
      number: () => f(a.number, b.number),
      ref: () => f(a.ref, b.ref),
      start: () => f(a.start, b.start),
      startTimed: startB ? b.startTimed : a.startTimed,
      end: () => f(a.end, b.end),
      endTimed: endB ? b.endTimed : a.endTimed,
      from: () => f(a.from, b.from),
      to: () => f(a.to, b.to),
      address: () => f(a.address, b.address),
      phone: () => f(a.phone, b.phone),
      price: () => f(a.price, b.price),
      note: () => f(a.note, b.note),
      seats: keep
          ? (a.seats.length >= b.seats.length ? a.seats : b.seats)
          : (b.seats.isEmpty ? a.seats : b.seats),
    );
  }

  void _lineChanged(String v) {
    final auto = const TicketParser().parse(
      v,
      now: DateTime.now(),
      typed: true,
    );
    // The words pick the kind ("bus delhi to manali") unless it was chosen.
    final kind = _hand.containsKey('kind') || auto.kind == BookingKind.other
        ? _draft.kind
        : auto.kind;
    final read = kind == auto.kind
        ? auto
        : const TicketParser().parse(
            v,
            now: DateTime.now(),
            hint: kind,
            typed: true,
          );
    _apply(_over(_base.copyWith(kind: kind), read).copyWith(kind: kind));
  }

  void _apply(TicketDraft d) {
    for (final f in _hand.values) {
      d = f(d);
    }
    setState(() => _draft = d);
  }

  void _set(String key, TicketDraft Function(TicketDraft) change) {
    _hand[key] = change;
    setState(() => _draft = change(_draft));
  }

  Future<void> _save() async {
    if (_saving) return;
    final s = ref.read(bookingServiceProvider);
    final item = _typedOnly ? null : _good[_at];
    final files = <TicketFile>[?item?.file, ..._keptFiles];
    setState(() => _saving = true);
    try {
      final r = await s.save(
        _draft,
        editing: widget.bookingId,
        tripId: _newTrip ? null : _tripId,
        newTrip: _newTrip,
        files: files,
        addBill: _bill && widget.bookingId == null,
        paidBy: _paidBy,
        remind: _remind,
        me: _me,
      );
      if (_sms case final sms?) {
        await ref.read(ticketSmsProvider).done(sms);
        ref.invalidate(foundTicketProvider);
      }
      // Days already planned fit around the real times.
      if (r.tripId case final trip) {
        await ref.read(tripPlanServiceProvider).refit(trip);
      }
      if (_me case final me?) {
        await rememberMyTicketName(ref.read(sharedPreferencesProvider), me);
      }
      if (widget.bookingId != null && !_remind) {
        await s.setReminder(r.id, on: false);
      }
      if (_remind && !await ref.read(travelAskAlertsProvider)() && mounted) {
        AscentSnackBar.show(
          context,
          message: 'Saved. Notifications are off, so it can’t ring yet.',
        );
      }
      if (!mounted) return;
      _lastTrip = r.tripId;
      if (widget.bookingId != null) {
        Navigator.of(context).pop(true);
        return;
      }
      // The rest of this batch belongs with it unless its dates say no.
      if (!_typedOnly && _at + 1 < _good.length) {
        _saving = false;
        _newTrip = false;
        _tripId = widget.tripId;
        await _check(_at + 1);
        return;
      }
      _finish();
    } on ArgumentError catch (e) {
      if (mounted) AscentSnackBar.error(context, message: '${e.message}');
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Couldn’t save that. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _finish() {
    final trip = _lastTrip;
    if (trip == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final here = '/travel/v2/bookings?trip=$trip';
    if (widget.next && trip == widget.tripId) {
      openGuide(
        context,
        trip,
        _draft.kind == BookingKind.stay ? TripStep.stay : TripStep.way,
      );
      return;
    }
    if (trip == widget.tripId && Navigator.of(context).canPop()) {
      if (_sms != null) {
        final router = GoRouter.of(context);
        AscentSnackBar.show(
          context,
          message: 'Added to your trip',
          duration: const Duration(seconds: 6),
          actionLabel: 'See it',
          onAction: () => router.push(here),
        );
      }
      // Opened from this trip's bookings: go back to them.
      Navigator.of(context).pop(true);
    } else {
      GoRouter.of(context).pushReplacement(here);
    }
  }

  void _back() {
    switch (_stage) {
      case _Stage.hand:
        Navigator.of(context).maybePop();
      case _Stage.form when widget.bookingId != null:
        Navigator.of(context).maybePop();
      case _Stage.form when !_typedOnly:
        setState(() => _stage = _Stage.check);
      case _Stage.check when _at > 0:
        // Earlier tickets are already saved.
        _finish();
      default:
        setState(() => _stage = _Stage.hand);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: _stage == _Stage.hand || widget.bookingId != null,
      onPopInvokedWithResult: (did, _) {
        if (!did) _back();
      },
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: still ? 0 : 280),
        switchInCurve: Curves.easeOutCubic,
        child: KeyedSubtree(
          key: ValueKey('$_stage$_at'),
          child: switch (_stage) {
            _Stage.hand => _handOver(context),
            _Stage.reading => _reading(context),
            _Stage.check => _checking(context),
            _Stage.form => _form(context),
          },
        ),
      ),
    );
  }

  // ── Hand over ──────────────────────────────────────────────────────────

  Widget _handOver(BuildContext context) {
    final white = AscentTextStyles.row.copyWith(color: TravelPalette.onPhoto);
    Widget choice({
      required Key key,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      bool dashed = false,
    }) => PhotoGlass(
      key: key,
      dashed: dashed,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: TravelPalette.onPhoto.withValues(alpha: .35),
              ),
            ),
            child: Icon(icon, color: TravelPalette.onPhoto, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: travelStrong(
                    context,
                  ).copyWith(color: TravelPalette.onPhoto),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AscentTextStyles.meta.copyWith(
                    color: TravelPalette.onPhoto.withValues(alpha: .82),
                  ),
                ),
              ],
            ),
          ),
          Icon(
            AppIcons.chevronRight,
            color: TravelPalette.onPhoto.withValues(alpha: .7),
            size: 20,
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: TravelPalette.dark.page,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/travel/arch.jpg',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            excludeFromSemantics: true,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  TravelPalette.photoShadeTop,
                  TravelPalette.photoShadeNone,
                  TravelPalette.photoShade,
                ],
                stops: [0, .22, .66],
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TravelRoundButton(
                            icon: AppIcons.arrowBack,
                            label: 'Back',
                            onPhoto: true,
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(AppSpace.s20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                widget.kind == BookingKind.stay
                                    ? 'Add your stay'
                                    : 'Add a ticket',
                                style: travelTitle(
                                  context,
                                  color: TravelPalette.onPhoto,
                                ).copyWith(fontSize: 32),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Train, flight, bus, hotel or event. Everything is read on this phone.',
                              style: white,
                            ),
                            const SizedBox(height: 18),
                            choice(
                              key: const ValueKey('ticket_pick'),
                              icon: AppIcons.filePdf,
                              title: 'Upload PDF or Screenshot',
                              subtitle:
                                  'PDF, JPG, PNG · max 12 MB · locked PDFs supported',
                              onTap: _pick,
                            ),
                            const SizedBox(height: 10),
                            choice(
                              key: const ValueKey('ticket_paste'),
                              icon: AppIcons.chatText,
                              title: 'Paste SMS / PNR text',
                              subtitle:
                                  'Copy a booking message & tap to auto-fill',
                              onTap: _paste,
                            ),
                            const SizedBox(height: 10),
                            choice(
                              key: const ValueKey('ticket_type'),
                              icon: AppIcons.edit,
                              title: 'Fill details manually',
                              subtitle: 'Type one line or fill the short form',
                              onTap: _type,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: PhotoGlass(
                                    key: const ValueKey('ticket_camera'),
                                    onTap: _photo,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                      horizontal: 12,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          AppIcons.cameraAlt,
                                          color: TravelPalette.onPhoto,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            'Take photo of ticket',
                                            textAlign: TextAlign.center,
                                            style: AscentTextStyles.button
                                                .copyWith(
                                                  color: TravelPalette.onPhoto,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const _SmsSwitch(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Reading ────────────────────────────────────────────────────────────

  Widget _reading(BuildContext context) {
    final busy = _items.any((i) => !i.done);
    final good = _good.length;
    final n = _items.length;
    return TravelPage(
      onBack: _back,
      title: busy
          ? (n == 1 ? 'Reading your ticket' : 'Reading $n tickets')
          : good == 0
          ? _items.any((i) => i.locked?.canAsk ?? false)
                ? 'This one is locked'
                : 'I couldn’t read ${n == 1 ? 'this one' : 'these'}'
          : good == 1
          ? 'Found one booking'
          : 'Found $good bookings',
      lead: busy || good > 0
          ? 'On this phone. Nothing is uploaded.'
          : _items.any((i) => i.locked?.canAsk ?? false)
          ? 'Banks and booking sites often use your birth date or phone number.'
          : 'A sharper photo, the PDF, or one typed line will do it.',
      footer: busy
          ? null
          : good > 0
          ? TravelButton(
              good == 1 ? 'See what I found' : 'Check them one by one',
              key: const ValueKey('ticket_check'),
              onTap: () => _check(0),
            )
          : TravelButtons([
              TravelButton(
                'Try another',
                look: TravelButtonLook.honey,
                onTap: () => setState(() => _stage = _Stage.hand),
              ),
              TravelButton(
                _items.any((i) => i.file != null)
                    ? 'Keep file & fill'
                    : 'Type it',
                key: const ValueKey('ticket_type_instead'),
                onTap: () => _type(
                  widget.kind,
                  [for (final i in _items) ?i.file],
                ),
              ),
            ]),
      children: [
        for (final i in _items)
          TravelRow(
            leading: TravelIcon(
              i.done && i.readable
                  ? bookingIcon(i.draft.kind)
                  : i.locked != null
                  ? AppIcons.lock
                  : i.path == null
                  ? AppIcons.chatText
                  : AppIcons.ticket,
              tone: !i.done
                  ? TravelTone.honey
                  : i.readable
                  ? bookingTone(i.draft.kind)
                  : TravelTone.clay,
            ),
            title: !i.done
                ? 'Reading…'
                : i.readable
                ? _found(i.draft)
                : i.locked != null
                ? (i.locked!.wrong
                      ? 'That password didn’t open it'
                      : 'This PDF has a password')
                : 'Not read',
            sub: !i.done
                ? null
                : i.existing != null
                ? 'You added this one before. Saving updates it.'
                : i.readable
                ? _foundSub(i.draft)
                : i.locked != null
                ? (i.locked!.canAsk
                      ? 'Tap to enter it. It isn’t kept.'
                      : 'Open it in its app and share a screenshot instead.')
                : i.problem,
            onTap: i.locked?.canAsk ?? false ? () => _unlock(i) : null,
            end: !i.done
                ? SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: context.travel.leafInk,
                    ),
                  )
                : i.readable
                ? const TravelTick(true)
                : i.locked?.canAsk ?? false
                ? const TravelArrow()
                : null,
          ),
      ],
    );
  }

  static String _found(TicketDraft d) => switch (d.kind) {
    BookingKind.stay => d.title ?? 'A hotel booking',
    BookingKind.other => d.title ?? 'A booking',
    _ =>
      '${d.kind.label}${d.number == null ? '' : ' ${d.number}'}'
          '${d.to == null ? '' : ' to ${d.to}'}',
  };
  static String? _foundSub(TicketDraft d) => [
    if (d.start != null) bookingDay(d.start!),
    if (d.seats.length > 1) '${d.seats.length} people',
    if (d.ref != null) d.ref!,
  ].join(', ').nullIfEmpty;

  // ── Check ──────────────────────────────────────────────────────────────

  Widget _checking(BuildContext context) {
    final d = _draft;
    final good = _good;
    final update = _same != null || good[_at].existing != null;
    final blockers = <String>[
      ...d.missing,
      if (d.priceOr != null) 'confirm price',
      if (_who.isNotEmpty && _me == null) 'pick who is you',
    ];
    final canSave = blockers.isEmpty;
    return TravelPage(
      onBack: _back,
      title: 'Is this right?',
      lead: good.length > 1 || update
          ? [
              if (good.length > 1) '${_at + 1} of ${good.length}',
              if (update) 'You added this before. Saving updates it.',
            ].join(' · ')
          : null,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!canSave) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Required before saving: ${blockers.join(', ')}.',
                key: const ValueKey('ticket_save_blockers'),
                textAlign: TextAlign.center,
                style: travelSmall(
                  context,
                ).copyWith(color: context.travel.clay),
              ),
            ),
          ],
          TravelButtons([
            TravelButton(
              'Edit',
              key: const ValueKey('ticket_edit'),
              look: TravelButtonLook.honey,
              onTap: () => setState(() => _stage = _Stage.form),
            ),
            TravelButton(
              'Save booking',
              key: const ValueKey('ticket_save'),
              busy: _saving,
              onTap: canSave ? _save : null,
            ),
          ]),
        ],
      ),
      children: [
        TicketCard(draft: d),
        if (d.missing.isNotEmpty || _seatsMissing(d)) ...[
          const SizedBox(height: 14),
          TravelNote(
            key: const ValueKey('ticket_missing'),
            tone: TravelTone.clay,
            onTap: () => setState(() => _stage = _Stage.form),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    d.missing.isNotEmpty
                        ? 'I couldn’t read ${d.missing.join(' and ')}. Tap to add it.'
                        : 'I couldn’t read every seat. Tap to add them.',
                    style: travelStrong(
                      context,
                    ).copyWith(color: context.travel.clay),
                  ),
                ),
                const TravelArrow(),
              ],
            ),
          ),
        ],
        if (_who.isNotEmpty) ...[
          const SizedBox(height: 14),
          TravelNote(
            key: const ValueKey('ticket_who'),
            tone: TravelTone.honey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Which one is you?',
                  style: travelStrong(
                    context,
                  ).copyWith(color: context.travel.honeyInk),
                ),
                Text(
                  'So your share of the bills is right. I’ll remember it.',
                  style: travelSmall(
                    context,
                  ).copyWith(color: context.travel.honeyInk),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final n in _who)
                      TravelChip(
                        n,
                        key: ValueKey('who_$n'),
                        on: _me == n,
                        onTap: () => setState(() => _me = _me == n ? null : n),
                      ),
                    TravelChip(
                      'Not on it',
                      key: const ValueKey('who_none'),
                      onTap: () => setState(() {
                        _me = null;
                        _who = const [];
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (d.priceOr case final other?) ...[
          const SizedBox(height: 14),
          TravelNote(
            key: const ValueKey('ticket_price_check'),
            tone: TravelTone.clay,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Which is the right amount?',
                  style: travelStrong(
                    context,
                  ).copyWith(color: context.travel.clay),
                ),
                Text(
                  'The ₹ sign in the picture looks like a 7.',
                  style: travelSmall(
                    context,
                  ).copyWith(color: context.travel.clay),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final v in [d.price!, other])
                      TravelChip(
                        rupees(v),
                        key: ValueKey('price_${v.toStringAsFixed(0)}'),
                        onTap: () => _set(
                          'price',
                          (x) =>
                              x.copyWith(price: () => v, priceOr: () => null),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        ..._options(context),
      ],
    );
  }

  static bool _seatsMissing(TicketDraft d) =>
      d.kind == BookingKind.train &&
      d.status == BookingStatus.confirmed &&
      d.seats.any((s) => s.label == null);

  /// Which trip, the bill and the reminder.
  List<Widget> _options(BuildContext context) {
    final trips = ref.watch(tripsProvider).value ?? const <TripView>[];
    final trip = trips.where((t) => t.id == _tripId).firstOrNull;
    final d = _draft;
    final many = trip != null && trip.people.length > 1 && !_newTrip;
    final payer = trip?.nameOf(_paidBy ?? trip.me?.id) ?? 'You';
    // An update keeps the bill it already has.
    final billed = widget.bookingId != null || _same?.row.expenseId != null;
    return [
      if (widget.bookingId == null)
        TravelRow(
          key: const ValueKey('ticket_trip'),
          leading: const TravelIcon(AppIcons.luggage, tone: TravelTone.honey),
          title: trip != null && !_newTrip
              ? trip.trip.name
              : d.missing.isEmpty
              ? 'New trip: ${BookingService.tripNameFor(d)}'
              : 'A new trip',
          sub: trip != null && !_newTrip
              ? 'Goes into this trip'
              : 'Tap to choose one you have',
          end: const TravelArrow(),
          onTap: () => _chooseTrip(trips),
        ),
      if ((d.price ?? 0) > 0 && !billed)
        TravelRow(
          key: const ValueKey('ticket_bill'),
          leading: const TravelIcon(
            AppIcons.receiptLong,
            tone: TravelTone.leaf,
          ),
          title: 'Add ${rupees(d.price)} to the trip’s bills',
          sub: many ? 'Split between everyone' : 'Paid by you',
          end: TravelTick(_bill),
          line: !(many && _bill),
          onTap: () => setState(() => _bill = !_bill),
        ),
      if ((d.price ?? 0) > 0 && many && _bill && !billed)
        Padding(
          padding: const EdgeInsets.only(left: 54, bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              '$payer paid. Change',
              key: const ValueKey('ticket_payer'),
              icon: AppIcons.person,
              onTap: () => _choosePayer(trip),
            ),
          ),
        ),
      if (d.start case final at?
          when BookingService.remindTime(
                d.kind,
                at,
                d.startTimed,
                DateTime.now(),
              ) !=
              null)
        TravelRow(
          key: const ValueKey('ticket_remind'),
          leading: const TravelIcon(AppIcons.schedule, tone: TravelTone.sky),
          title: 'Remind me',
          sub: _remindWords(d),
          end: TravelTick(_remind),
          onTap: () => setState(() => _remind = !_remind),
        ),
    ];
  }

  static String _remindWords(TicketDraft d) => switch (d.kind) {
    BookingKind.stay || BookingKind.other => 'That morning',
    _ when !d.startTimed => 'The evening before',
    BookingKind.flight => '3 hours before it leaves',
    BookingKind.cab => '1 hour before',
    _ => '2 hours before it leaves',
  };

  Future<void> _chooseTrip(List<TripView> trips) async {
    final open = trips.where((t) => !t.ended).take(8).toList();
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Which trip?',
      actions: [
        const AscentAction('', 'A new trip', AppIcons.add),
        for (final t in open) AscentAction(t.id, t.trip.name, AppIcons.luggage),
      ],
    );
    if (pick == null || !mounted) return;
    setState(() {
      _newTrip = pick.isEmpty;
      _tripId = pick.isEmpty ? null : pick;
      _paidBy = null;
    });
  }

  Future<void> _choosePayer(TripView trip) async {
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: 'Who paid?',
      actions: [
        for (final p in trip.people)
          AscentAction(p.id, p.name, AppIcons.person),
      ],
    );
    if (pick != null && mounted) {
      setState(() {
        _paidBy = pick;
        _bill = true;
      });
    }
  }

  // ── Type or edit ───────────────────────────────────────────────────────

  Widget _form(BuildContext context) {
    final p = context.travel;
    final d = _draft;
    final k = d.kind;
    final editing = widget.bookingId != null;
    final stay = k == BookingKind.stay;
    Widget field(
      String key,
      String label,
      String? value,
      VoidCallback onTap, {
      bool must = false,
    }) => TravelRow(
      key: ValueKey('field_$key'),
      title: value ?? (must ? 'Add this' : 'Add if you have it'),
      label: label,
      faint: value == null,
      end: TravelTick(value != null),
      onTap: onTap,
    );
    void text(
      String key,
      String title,
      String? now,
      TicketDraft Function(TicketDraft, String?) change, {
      String? hint,
      TextInputType? keys,
    }) async {
      final v = await _askText(
        context,
        title: title,
        value: now,
        hint: hint,
        keyboard: keys,
      );
      if (v == null || !mounted) return;
      _set(key, (x) => change(x, v.trim().isEmpty ? null : v.trim()));
    }

    Future<void> day(bool end) async {
      final now = DateTime.now();
      final at =
          (end ? d.end ?? d.start?.add(const Duration(days: 1)) : d.start) ??
          now;
      final v = await showAscentDatePicker(
        context: context,
        initialDate: at,
        firstDate: DateTime(now.year - 2),
        lastDate: DateTime(now.year + 3),
      );
      if (v == null || !mounted) return;
      _set(end ? 'endDay' : 'startDay', (x) {
        final t = end ? x.end : x.start;
        final timed = end ? x.endTimed : x.startTimed;
        final at = DateTime(
          v.year,
          v.month,
          v.day,
          timed ? t?.hour ?? 0 : 0,
          timed ? t?.minute ?? 0 : 0,
        );
        return end ? x.copyWith(end: () => at) : x.copyWith(start: () => at);
      });
    }

    Future<void> time(bool end) async {
      final at = end ? d.end : d.start;
      if (at == null) {
        await day(end);
        if ((end ? _draft.end : _draft.start) == null) return;
      }
      if (!context.mounted) return;
      final cur = end ? _draft.end! : _draft.start!;
      final timed = end ? _draft.endTimed : _draft.startTimed;
      final v = await showAscentTimePicker(
        context: context,
        initialTime: timed
            ? TimeOfDay.fromDateTime(cur)
            : const TimeOfDay(hour: 12, minute: 0),
        minuteStep: 1,
      );
      if (v == null || !context.mounted) return;
      _set(end ? 'endTime' : 'startTime', (x) {
        final t = end ? x.end : x.start;
        if (t == null) return x;
        final at = DateTime(t.year, t.month, t.day, v.hour, v.minute);
        return end
            ? x.copyWith(end: () => at, endTimed: true)
            : x.copyWith(start: () => at, startTimed: true);
      });
    }

    final names = [
      for (final s in d.seats)
        if (s.name != null) s.name!,
    ];
    final seats = [
      for (final s in d.seats)
        if (s.label != null) s.label!,
    ];
    return TravelPage(
      onBack: _back,
      title: editing
          ? 'Change this booking'
          : _typedOnly
          ? 'Type it like a message'
          : 'Fix anything',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!editing) ...[
            AppTextField(
              key: const ValueKey('ticket_line'),
              controller: _line,
              radius: 28,
              hintText: stay
                  ? 'Hotel Blue 20 to 22 dec, 6000'
                  : k == BookingKind.flight
                  ? '6E 2134 del to goi 19 dec 7:30 am'
                  : k == BookingKind.train
                  ? '12824 on 19 dec, S4 33 to 36, 2600'
                  : 'Delhi to Manali 24 dec 9:30 pm, 1200',
              textInputAction: TextInputAction.done,
              onChanged: _lineChanged,
            ),
            const SizedBox(height: 10),
          ],
          TravelButton(
            editing ? 'Save changes' : 'Save booking',
            key: const ValueKey('form_save'),
            busy: _saving,
            onTap: d.missing.isEmpty ? _save : null,
          ),
          if (d.missing.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Still needed: ${d.missing.join(' and ')}',
              textAlign: TextAlign.center,
              style: travelSmall(context),
            ),
          ],
        ],
      ),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final x in BookingKind.values)
              TravelChip(
                x.label,
                key: ValueKey('kind_${x.name}'),
                icon: bookingIcon(x),
                on: x == k,
                onTap: () {
                  _set('kind', (v) => v.copyWith(kind: x));
                  if (_line.text.isNotEmpty) _lineChanged(_line.text);
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (stay || k == BookingKind.other)
          field(
            'title',
            stay ? 'Hotel' : 'What is it',
            d.title,
            () => text(
              'title',
              stay ? 'Hotel name' : 'What is it?',
              d.title,
              (x, v) => x.copyWith(title: () => v),
            ),
            must: true,
          ),
        if (k.moves && k != BookingKind.cab)
          field(
            'number',
            k == BookingKind.bus ? 'Bus company' : '${k.label} number',
            k == BookingKind.bus
                ? d.title
                : [d.number, d.title].whereType<String>().join(' ').nullIfEmpty,
            () => k == BookingKind.bus
                ? text(
                    'title',
                    'Bus company',
                    d.title,
                    (x, v) => x.copyWith(title: () => v),
                  )
                : text(
                    'number',
                    '${k.label} number',
                    d.number,
                    (x, v) => x.copyWith(number: () => v?.toUpperCase()),
                  ),
          ),
        if (k.moves) ...[
          field(
            'from',
            'From',
            d.from,
            () => text(
              'from',
              'From where?',
              d.from,
              (x, v) => x.copyWith(from: () => v),
            ),
          ),
          field(
            'to',
            'To',
            d.to,
            () => text(
              'to',
              'To where?',
              d.to,
              (x, v) => x.copyWith(to: () => v),
            ),
            must: true,
          ),
        ],
        field(
          'startDay',
          stay ? 'Check in' : 'Date',
          d.start == null ? null : bookingDay(d.start!),
          () => day(false),
          must: true,
        ),
        field(
          'startTime',
          stay
              ? 'Check-in time'
              : k.moves
              ? 'Leaves at'
              : 'Starts at',
          d.startTimed ? bookingTime(d.start!, k) : null,
          () => time(false),
        ),
        if (stay || k.moves) ...[
          field(
            'endDay',
            stay ? 'Check out' : 'Reaches on',
            d.end == null ? null : bookingDay(d.end!),
            () => day(true),
          ),
          field(
            'endTime',
            stay ? 'Check-out time' : 'Reaches at',
            d.end != null && d.endTimed ? bookingTime(d.end!, k) : null,
            () => time(true),
          ),
        ],
        field(
          'people',
          stay ? 'Booked for' : 'Who is going',
          names.isEmpty ? null : names.join(', '),
          () => text(
            'people',
            'Names, with commas',
            names.join(', '),
            (x, v) => x.copyWith(seats: _withNames(x.seats, v)),
            hint: 'Arun, Ravi, Neha',
          ),
        ),
        if (k.moves && k != BookingKind.cab)
          field(
            'seats',
            k == BookingKind.train ? 'Coach and berths' : 'Seats',
            seats.isEmpty ? null : seats.join(', '),
            () => text(
              'seats',
              k == BookingKind.train ? 'Coach and berths' : 'Seats',
              seats.join(', '),
              (x, v) => x.copyWith(seats: _withSeats(x, v)),
              hint: k == BookingKind.train ? 'S4 33 to 36' : '12A, 12B',
            ),
          ),
        if (!k.moves || k == BookingKind.bus || k == BookingKind.cab)
          field(
            'address',
            stay
                ? 'Address'
                : k.moves
                ? 'Pick-up point'
                : 'Where',
            d.address,
            () => text(
              'address',
              'Address',
              d.address,
              (x, v) => x.copyWith(address: () => v),
              hint: 'The town is enough',
            ),
          ),
        if (stay || k == BookingKind.cab || k == BookingKind.bus)
          field(
            'phone',
            'Phone',
            d.phone,
            () => text(
              'phone',
              'Phone',
              d.phone,
              (x, v) => x.copyWith(phone: () => v),
              keys: TextInputType.phone,
            ),
          ),
        if (stay)
          field(
            'note',
            'Rooms',
            d.note,
            () => text(
              'note',
              'Rooms',
              d.note,
              (x, v) => x.copyWith(note: () => v),
              hint: '2 rooms',
            ),
          ),
        field(
          'ref',
          k == BookingKind.train || k == BookingKind.flight
              ? 'PNR'
              : 'Booking number',
          d.ref,
          () => text(
            'ref',
            'Booking number',
            d.ref,
            (x, v) => x.copyWith(ref: () => v?.toUpperCase()),
          ),
        ),
        if (!editing)
          field(
            'price',
            'Paid',
            d.price == null ? null : rupees(d.price),
            () => text(
              'price',
              'How much?',
              d.price?.toStringAsFixed(0),
              (x, v) => x.copyWith(
                priceOr: () => null,
                price: () => v == null
                    ? null
                    : double.tryParse(v.replaceAll(RegExp(r'[^\d.]'), '')),
              ),
              keys: const TextInputType.numberWithOptions(decimal: true),
            ),
          ),
        field(
          'status',
          'Status',
          switch (d.status) {
            BookingStatus.confirmed => 'Confirmed',
            BookingStatus.waiting => 'Waiting list',
            BookingStatus.cancelled => 'Cancelled',
          },
          () async {
            final v = await showAscentActionMenu<BookingStatus>(
              context: context,
              title: 'Status',
              actions: const [
                AscentAction(
                  BookingStatus.confirmed,
                  'Confirmed',
                  AppIcons.checkCircle,
                ),
                AscentAction(
                  BookingStatus.waiting,
                  'Waiting list',
                  AppIcons.schedule,
                ),
                AscentAction(
                  BookingStatus.cancelled,
                  'Cancelled',
                  AppIcons.block,
                ),
              ],
            );
            if (v != null && mounted) {
              _set('status', (x) => x.copyWith(status: v));
            }
          },
        ),
        if (_typedOnly) ...[
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.wash,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(children: _options(context)),
            ),
          ),
        ],
      ],
    );
  }

  static List<TicketSeat> _withNames(List<TicketSeat> seats, String? v) {
    final names = (v ?? '')
        .split(RegExp(r'[,\n]| and '))
        .map((x) => x.trim())
        .where((x) => x.isNotEmpty)
        .toList();
    final n = names.length > seats.length ? names.length : seats.length;
    return [
      for (var i = 0; i < n; i++)
        if (i < names.length || seats[i].label != null)
          TicketSeat(
            name: names.elementAtOrNull(i),
            coach: seats.elementAtOrNull(i)?.coach,
            seat: seats.elementAtOrNull(i)?.seat,
            status: seats.elementAtOrNull(i)?.status ?? 'confirmed',
          ),
    ];
  }

  static List<TicketSeat> _withSeats(TicketDraft d, String? v) {
    final List<TicketSeat> got;
    if (v == null) {
      got = const [];
    } else if (d.kind == BookingKind.train) {
      final read = const TicketParser()
          .parse(v.toUpperCase(), now: DateTime.now(), hint: BookingKind.train)
          .seats;
      got = read.isNotEmpty
          ? read
          : [for (final s in v.split(',')) TicketSeat(seat: s.trim())];
    } else {
      got = [
        for (final s in v.split(RegExp(r'[,\s]+')))
          if (s.isNotEmpty) TicketSeat(seat: s.toUpperCase()),
      ];
    }
    final names = [for (final s in d.seats) s.name];
    final n = got.length > names.whereType<String>().length
        ? got.length
        : names.whereType<String>().length;
    return [
      for (var i = 0; i < n; i++)
        (got.elementAtOrNull(i) ?? const TicketSeat()).copyWith(
          name: names.elementAtOrNull(i),
        ),
    ];
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// One small question with a text answer; null when closed.
Future<String?> _askText(
  BuildContext context, {
  required String title,
  String? value,
  String? hint,
  bool hidden = false,
  TextInputType? keyboard,
}) => showAscentSheet<String>(
  context: context,
  builder: (_) => _AskText(title, value, hint, hidden, keyboard),
);

class _AskText extends StatefulWidget {
  const _AskText(this.title, this.value, this.hint, this.hidden, this.keyboard);
  final String title;
  final String? value, hint;
  final bool hidden;
  final TextInputType? keyboard;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _c = TextEditingController(text: widget.value);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpace.s20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: travelHead(context, size: 21)),
        const SizedBox(height: 14),
        AppTextField(
          key: const ValueKey('ask_text'),
          controller: _c,
          autofocus: true,
          hintText: widget.hint,
          obscureText: widget.hidden,
          keyboardType: widget.keyboard,
          textCapitalization: widget.hidden
              ? TextCapitalization.none
              : TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        const SizedBox(height: 16),
        TravelButtons([
          TravelButton(
            'Cancel',
            look: TravelButtonLook.honey,
            onTap: () => Navigator.of(context).pop(),
          ),
          TravelButton(
            'Done',
            key: const ValueKey('ask_done'),
            onTap: () => Navigator.of(context).pop(_c.text),
          ),
        ]),
      ],
    ),
  );
}

/// The ticket as it was understood: where, when, who.
class TicketCard extends StatelessWidget {
  const TicketCard({super.key, required this.draft});
  final TicketDraft draft;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final d = draft;
    final moves = d.kind.moves;
    final head = moves
        ? [d.number, d.title].whereType<String>().join(' ')
        : d.title ?? d.kind.label;
    Widget end(String? place, DateTime? at, bool timed, bool right) => Expanded(
      child: Column(
        crossAxisAlignment: right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            at == null
                ? '–'
                : timed
                ? bookingTime(at, d.kind)
                : DateFormat('d MMM').format(at),
            style: travelHead(context, size: 24),
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (moves && place != null) place,
              if (!moves) right ? 'Check out' : 'Check in',
              if (at != null && timed) bookingDay(at),
            ].join('\n'),
            textAlign: right ? TextAlign.end : TextAlign.start,
            style: travelSmall(context),
          ),
        ],
      ),
    );
    Widget line(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a, style: travelSmall(context)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              b,
              textAlign: TextAlign.end,
              style: travelStrong(context),
            ),
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.line),
        boxShadow: [
          BoxShadow(
            color: p.ink.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark ? 0 : .07,
            ),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: p.honey,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  bookingIcon(d.kind),
                  size: 21,
                  color: TravelPalette.onHoney,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    head.isEmpty ? d.kind.label : head,
                    style: AscentTextStyles.label.copyWith(
                      color: TravelPalette.onHoney,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  switch (d.status) {
                    BookingStatus.confirmed => 'Confirmed',
                    BookingStatus.waiting => 'Waiting',
                    BookingStatus.cancelled => 'Cancelled',
                  },
                  style: AscentTextStyles.button.copyWith(
                    color: TravelPalette.onHoney,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                end(d.from, d.start, d.startTimed, false),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 5, 8, 0),
                  child: Icon(AppIcons.arrowForward, size: 19, color: p.soft),
                ),
                end(d.to, d.end, d.endTimed, true),
              ],
            ),
          ),
          CustomPaint(
            size: const Size(double.infinity, 2),
            painter: _Perforation(p.line),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                if (d.ref != null)
                  line(
                    d.kind == BookingKind.train || d.kind == BookingKind.flight
                        ? 'PNR'
                        : 'Booking',
                    d.ref!,
                  ),
                if (d.note != null)
                  line(d.kind == BookingKind.stay ? 'Rooms' : 'Class', d.note!),
                if (d.address != null) line('Address', d.address!),
                if (d.phone != null) line('Phone', d.phone!),
                if (d.price != null) line('Paid', rupees(d.price)),
                if (d.seats.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  for (final (i, s) in d.seats.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          TravelFace(s.name ?? '${i + 1}', i, size: 32),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.name ?? 'Person ${i + 1}',
                              style: travelStrong(context),
                            ),
                          ),
                          if (d.kind != BookingKind.stay)
                            Text(
                              s.label ?? 'Seat?',
                              style: travelStrong(context).copyWith(
                                color:
                                    s.label == null || s.status != 'confirmed'
                                    ? p.clay
                                    : p.skyInk,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Perforation extends CustomPainter {
  const _Perforation(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var x = 16.0; x < size.width - 14; x += 8) {
      canvas.drawLine(Offset(x, 1), Offset(x + .1, 1), ink);
    }
  }

  @override
  bool shouldRepaint(_Perforation old) => old.color != color;
}
