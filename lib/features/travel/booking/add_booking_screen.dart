import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_sms.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_resume.dart';
import '../../../core/travel/travel_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_date_sheet.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../travel_ui.dart' show rupees;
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
  List<TicketFile> extraFiles = [];
  TicketDraft draft = const TicketDraft();
  String? problem;
  TicketLocked? locked;
  BookingView? existing;
  bool done = false;
  bool get readable => problem == null && locked == null && !draft.isEmpty;
}

/// Spot ticket messages, on or off, using the clean Travel v2 row style.
class _SmsSwitch extends ConsumerWidget {
  const _SmsSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(ticketSmsProvider).isOn;
    return Semantics(
      toggled: on,
      child: TravelRow(
        key: const ValueKey('ticket_sms'),
        leading: const TravelIcon(AppIcons.chatText, tone: TravelTone.sky),
        title: 'Auto-detect ticket SMS',
        sub: on
            ? 'On — asks before adding a booking'
            : 'Scans booking SMS on your phone when allowed',
        end: TravelTick(on),
        onTap: () => setTicketSms(context, ref, on: !on),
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
    this.startManual = false,
  });

  /// Part of planning a trip: saving goes on to the next question.
  final bool next;

  /// Skip the upload/hand-over stage and open the manual form directly.
  final bool startManual;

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
  BookingKind? _pickedKind;
  var _items = <_Item>[];
  int _at = 0;
  TicketDraft _draft = const TicketDraft();
  bool _typedOnly = false, _saving = false;
  bool _bookingMissing = false;
  int _readToken = 0;
  bool _bill = false, _remind = true; // Never add trip money silently!
  String _shareChoice = 'auto'; // 'auto' | 'full' | 'half' | 'custom' | 'none'
  double? _customShare;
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
    _pickedKind = widget.kind;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    if (widget.bookingId != null) {
      final b = await ref
          .read(bookingServiceProvider)
          .booking(widget.bookingId!);
      if (!mounted) return;
      if (b == null) {
        setState(() => _bookingMissing = true);
        return;
      }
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
    if (widget.startManual) {
      final now = DateTime.now();
      setState(() {
        _typedOnly = true;
        _draft = TicketDraft(
          kind: widget.kind ?? BookingKind.train,
          start: DateTime(now.year, now.month, now.day, 10),
        );
        _base = _draft;
        _stage = _Stage.form;
      });
      return;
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
      if (!mounted) return;
      if (p.isEmpty) {
        return;
      }
      await _take([for (final x in p) _Item(path: x)]);
    } on TicketUnreadable catch (e) {
      if (mounted) {
        AscentSnackBar.error(context, message: e.reason);
      }
    } on PlatformException catch (e) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: e.message ?? 'Couldn’t open your files.',
        );
      }
    } catch (e) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Couldn’t load that file. Try saving it locally first.',
        );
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
    final token = ++_readToken;
    setState(() {
      _items = items.take(12).toList();
      _at = 0;
      _typedOnly = false;
      _stage = _Stage.reading;
    });
    for (final i in _items) {
      await _read(i);
      if (!mounted || token != _readToken || _stage != _Stage.reading) return;
      setState(() => i.done = true);
    }
    if (!mounted || token != _readToken || _stage != _Stage.reading) return;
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
        hint: _pickedKind ?? widget.kind,
        photo: i.path != null,
      );
      if (i.draft.isEmpty) i.problem = 'No booking details found in this one.';
    } on TicketLocked catch (e) {
      i.locked = e;
    } on TicketUnreadable catch (e) {
      i.problem = e.reason;
    } catch (e) {
      final msg = '$e'.replaceAll('\n', ' ').trim();
      i.problem = msg.isNotEmpty
          ? 'Could not read file (${msg.length > 80 ? '${msg.substring(0, 80)}…' : msg}).'
          : 'This one could not be read.';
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
        if (i.file != null) twin.extraFiles.add(i.file!);
        twin.extraFiles.addAll(i.extraFiles);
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
      _bill = false; // Ask explicitly before adding fare to spending!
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
          kind: kind ?? _pickedKind ?? widget.kind ?? BookingKind.train,
        );
        _line.clear();
        _bill = false; // Never silently log an expense on manual entry!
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
    final files = <TicketFile>[
      ?item?.file,
      ...?item?.extraFiles,
      ..._keptFiles,
    ];
    setState(() => _saving = true);
    try {
      final peopleCount = _draft.seats.length >= 2 ? _draft.seats.length : 1;
      final effectiveMyShare = (_draft.price == null || _draft.price! <= 0)
          ? null
          : switch (_shareChoice) {
              'full' => _draft.price!,
              'half' => _draft.price! / 2,
              'none' => 0.0,
              'custom' => (_customShare ?? _draft.price!).clamp(
                0.0,
                _draft.price!,
              ),
              _ =>
                peopleCount >= 2 ? _draft.price! / peopleCount : _draft.price!,
            };
      final r = await s.save(
        _draft,
        editing: widget.bookingId,
        tripId: _newTrip ? null : _tripId,
        newTrip: _newTrip,
        files: files,
        addBill: _bill && widget.bookingId == null && _shareChoice != 'none',
        myShare: _bill ? effectiveMyShare : null,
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
        ref.invalidate(bookingChangesProvider);
        ref.invalidate(tripBookingsProvider(trip));
        ref.invalidate(tripProvider(trip));
      }
      ref.invalidate(tripsProvider);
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
        // Keep all tickets uploaded together in the same trip.
        _tripId = widget.tripId ?? r.tripId;
        await _check(_at + 1);
        return;
      }
      _finish();
    } on ArgumentError catch (e) {
      if (mounted) AscentSnackBar.error(context, message: '${e.message}');
    } catch (e) {
      if (mounted) {
        final msg = '$e'.replaceAll('\n', ' ').trim();
        AscentSnackBar.error(
          context,
          message: msg.isNotEmpty
              ? 'Couldn’t save: ${msg.length > 80 ? '${msg.substring(0, 80)}…' : msg}'
              : 'Couldn’t save that. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _finish() async {
    final trip = _lastTrip;
    if (trip == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final here = '/travel/bookings?id=$trip';
    if (widget.next && trip == widget.tripId) {
      context.go('/travel/trip?id=$trip');
      return;
    }
    // Wait for Drift to commit & confirm exact new count + next step.
    final it = ref.read(tripItineraryProvider(trip));
    final router = GoRouter.of(context);
    final nav = Navigator.of(context);
    final shouldPop = trip == widget.tripId && nav.canPop();
    ref.invalidate(bookingChangesProvider);
    ref.invalidate(tripBookingsProvider(trip));
    ref.invalidate(tripProvider(trip));
    ref.invalidate(tripsProvider);
    try {
      final res = await Future.wait([
        ref.read(travelServiceProvider).trip(trip),
        ref.read(bookingServiceProvider).bookings(tripId: trip),
      ]);
      if (!mounted) return;
      final tripRow = res[0] as TripView?;
      final latest = res[1] as List<BookingView>;
      final resume = tripRow == null
          ? null
          : resolveTripResume(trip: tripRow, bookings: latest, itinerary: it);
      if (resume == null) {
        if (shouldPop) {
          nav.pop(true);
        } else {
          router.pushReplacement(here);
        }
        return;
      }
      final goNext = await _showCarrySheet(context, resume);
      if (!mounted) return;
      if (goNext == true) {
        final target = switch (resume.step) {
          TripResumeStep.outbound ||
          TripResumeStep.returnLeg => '/travel/scan?id=$trip',
          TripResumeStep.hotels => '/travel/bookings?id=$trip',
          TripResumeStep.docs => '/travel/docs?id=$trip',
          TripResumeStep.missingPdf =>
            resume.firstMissingPdfId != null
                ? '/travel/booking?id=${resume.firstMissingPdfId}'
                : here,
          TripResumeStep.intlPrep => '/travel/docs?id=$trip',
          TripResumeStep.basics => '/travel/new?id=$trip&step=summary',
          TripResumeStep.ready => '/travel/plan?id=$trip',
        };
        if (shouldPop) {
          final willPush =
              !(target.startsWith('/travel/bookings') &&
                  resume.step != TripResumeStep.hotels &&
                  resume.step != TripResumeStep.docs);
          // Pop with `false` when pushing next so callers awaiting `true`
          // don't accidentally pop the newly pushed route!
          nav.pop(!willPush);
          if (willPush) {
            router.push(target);
          }
        } else {
          router.pushReplacement(target);
        }
      } else {
        if (shouldPop) {
          nav.pop(true);
        } else {
          router.pushReplacement(resume.route);
        }
      }
    } catch (_) {
      if (!mounted) return;
      if (shouldPop) {
        nav.pop(true);
      } else {
        router.pushReplacement(here);
      }
    }
  }

  /// Sleek post-save Carry-Forward sheet that walks the user straight to the
  /// next incomplete step (Return ticket → Hotel → Docs → Plan days).
  Future<bool?> _showCarrySheet(BuildContext context, TripResumeState resume) {
    final nextLabel = switch (resume.step) {
      TripResumeStep.outbound => 'Add outbound ticket',
      TripResumeStep.returnLeg => 'Add return ticket',
      TripResumeStep.hotels => 'Continue to Hotels',
      TripResumeStep.docs => 'Continue to Docs',
      TripResumeStep.missingPdf => 'Attach missing PDF',
      TripResumeStep.intlPrep => 'Finish intl prep',
      TripResumeStep.basics => 'Finish trip basics',
      TripResumeStep.ready => 'Plan your days',
    };
    final ticketsDone =
        resume.outboundDone && (!resume.needsReturn || resume.returnDone);
    final steps = [
      ('Tickets', ticketsDone),
      if (resume.needsStay) ('Hotels', resume.staysDone),
      ('Docs', resume.docsDone),
      ('Plan', resume.isComplete),
    ];
    return showAscentSheet<bool>(
      context: context,
      builder: (ctx) {
        final p = ctx.travel;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: p.leafTint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        AppIcons.checkCircle,
                        size: 20,
                        color: p.leafInk,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Saved offline',
                            style: AscentTextStyles.cardTitle.copyWith(
                              color: p.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            resume.isComplete
                                ? 'All essentials booked · ready to plan days'
                                : '${resume.doneCount} of ${resume.totalCount} done · Next: ${resume.nextTitle}',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.soft,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Crisp horizontal step progress strip
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.line),
                  ),
                  child: Row(
                    children: [
                      for (final (i, st) in steps.indexed) ...[
                        if (i > 0)
                          Expanded(
                            child: Container(
                              height: 1.5,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              color: st.$2 ? p.leaf : p.line,
                            ),
                          ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              st.$2
                                  ? AppIcons.checkCircle
                                  : AppIcons.radioButtonUnchecked,
                              size: 14,
                              color: st.$2 ? p.leafInk : p.soft,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              st.$1,
                              style: AscentTextStyles.meta.copyWith(
                                color: st.$2 ? p.ink : p.soft,
                                fontSize: 11.8,
                                fontWeight: st.$2
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TravelButtons([
                  TravelButton(
                    'Done for now',
                    key: const ValueKey('carry_stay'),
                    look: TravelButtonLook.honey,
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  TravelButton(
                    nextLabel,
                    key: const ValueKey('carry_next'),
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }

  void _exit() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).maybePop();
    } else {
      context.go('/travel');
    }
  }

  void _back() {
    switch (_stage) {
      case _Stage.hand:
        _exit();
      case _Stage.form when widget.bookingId != null:
        _exit();
      case _Stage.form when !_typedOnly:
        setState(() => _stage = _Stage.check);
      case _Stage.check when _at > 0:
        // Earlier tickets are already saved.
        _finish();
      default:
        _readToken++;
        setState(() => _stage = _Stage.hand);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bookingMissing) {
      return TravelPage(
        title: 'Booking not found',
        lead: 'This booking may have been deleted.',
        children: [TravelButton('Go to Travel', onTap: _exit)],
      );
    }
    final still = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: _stage == _Stage.hand && widget.bookingId == null,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (widget.bookingId != null) {
          if (_draft != _base) {
            final discard = await AscentDialog.confirm(
              context: context,
              title: 'Discard booking changes?',
              content:
                  'Your unsaved edits to this booking will be lost if you go back.',
              confirmLabel: 'Discard',
              cancelLabel: 'Keep editing',
              isDestructive: true,
            );
            if (discard != true || !mounted) return;
          }
          if (mounted) Navigator.of(this.context).pop();
          return;
        }
        _back();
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
    final p = context.travel;
    final k = _pickedKind;
    final heading = switch (k) {
      BookingKind.train => 'Add train ticket',
      BookingKind.flight => 'Add flight ticket',
      BookingKind.bus => 'Add bus ticket',
      BookingKind.metro => 'Add metro ticket',
      BookingKind.cab => 'Add cab booking',
      BookingKind.stay => 'Add hotel stay',
      BookingKind.other => 'Add pass or ticket',
      null => 'Add booking',
    };
    final subtitle = switch (k) {
      BookingKind.train => 'IRCTC ERS PDF, screenshot, SMS or manual entry.',
      BookingKind.flight => 'Boarding pass, airline PDF, SMS or manual entry.',
      BookingKind.bus => 'RedBus, AbhiBus or operator ticket.',
      BookingKind.metro =>
        'DMRC, Namma Metro, Mumbai, Hyderabad QR PDF or screenshot.',
      BookingKind.cab => 'Airport, station or city ride receipt.',
      BookingKind.stay => 'Hotel voucher PDF, screenshot or just the name.',
      BookingKind.other => 'Entry QR, event pass or travel document.',
      null => 'Choose a category so your trip stays clearly organized.',
    };
    final uploadLabel = switch (k) {
      BookingKind.train => 'Upload train ticket PDF',
      BookingKind.flight => 'Upload flight ticket PDF',
      BookingKind.bus => 'Upload bus ticket PDF',
      BookingKind.metro => 'Upload metro QR / ticket',
      BookingKind.cab => 'Upload cab receipt PDF',
      BookingKind.stay => 'Upload hotel voucher PDF',
      BookingKind.other => 'Upload pass PDF or image',
      null => 'Upload PDF or screenshot',
    };

    Widget kindTile(BookingKind kind, IconData icon, String label) {
      final on = k == kind;
      return Expanded(
        child: InkWell(
          key: ValueKey('add_kind_${kind.name}'),
          borderRadius: BorderRadius.circular(11),
          onTap: () {
            AscentHaptics.selectionClick();
            setState(() => _pickedKind = kind);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              color: on ? p.leafTint : p.card,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: on ? p.leaf : p.line,
                width: on ? 1.4 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: on ? p.leafInk : p.soft),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: on ? p.leafInk : p.ink,
                    fontSize: 12,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget altBtn(Key key, IconData icon, String label, VoidCallback onTap) =>
        Expanded(
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              AscentHaptics.lightImpact();
              onTap();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: p.leafInk),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return TravelPage(
      onBack: _back,
      title: heading,
      lead: subtitle,
      children: [
        // Step 1: Clear category classification (Travel vs Stay & more)
        Text(
          'TRAVEL',
          style: AscentTextStyles.eyebrow.copyWith(
            color: p.soft,
            fontSize: 10.5,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            kindTile(BookingKind.train, AppIcons.train, 'Train'),
            const SizedBox(width: 8),
            kindTile(BookingKind.flight, AppIcons.flight, 'Flight'),
            const SizedBox(width: 8),
            kindTile(BookingKind.bus, AppIcons.bus, 'Bus'),
            const SizedBox(width: 8),
            kindTile(BookingKind.cab, AppIcons.taxi, 'Cab'),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'STAY & MORE',
          style: AscentTextStyles.eyebrow.copyWith(
            color: p.soft,
            fontSize: 10.5,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            kindTile(BookingKind.stay, AppIcons.hotel, 'Hotel'),
            const SizedBox(width: 8),
            kindTile(BookingKind.other, AppIcons.ticket, 'Pass'),
            const Spacer(flex: 2),
          ],
        ),
        const SizedBox(height: 18),
        // Step 2: ONE clear primary upload card
        InkWell(
          key: const ValueKey('ticket_pick'),
          borderRadius: BorderRadius.circular(14),
          onTap: _pick,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: p.leaf,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: TravelPalette.onLeaf.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    AppIcons.filePdf,
                    size: 20,
                    color: TravelPalette.onLeaf,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        uploadLabel,
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: TravelPalette.onLeaf,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'PDF, JPG or PNG · max 12 MB · offline only',
                        style: AscentTextStyles.meta.copyWith(
                          color: TravelPalette.onLeaf.withValues(alpha: 0.82),
                          fontSize: 11.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  AppIcons.chevronRight,
                  color: TravelPalette.onLeaf,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Step 3: Compact 3-way secondary strip (replaces 3 redundant big rows)
        Row(
          children: [
            altBtn(
              const ValueKey('ticket_camera'),
              AppIcons.cameraAlt,
              'Camera',
              _photo,
            ),
            const SizedBox(width: 8),
            altBtn(
              const ValueKey('ticket_paste'),
              AppIcons.chatText,
              'Paste SMS',
              _paste,
            ),
            const SizedBox(width: 8),
            altBtn(
              const ValueKey('ticket_type'),
              AppIcons.edit,
              'Enter manual',
              () => _type(_pickedKind),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          'AUTOMATION',
          style: AscentTextStyles.eyebrow.copyWith(
            color: p.soft,
            fontSize: 10.5,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.line),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: const _SmsSwitch(),
        ),
      ],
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
          ? 'Saved privately on this phone — never sent online.'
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
                onTap: () => _type(_pickedKind ?? widget.kind, [
                  for (final i in _items) ?i.file,
                ]),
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
      if ((d.price ?? 0) > 0 && !billed) ...[
        () {
          final total = d.price!;
          final passengers = d.seats.length >= 2 ? d.seats.length : 1;
          final autoShare = passengers >= 2 ? total / passengers : total;
          final chosenShare = switch (_shareChoice) {
            'full' => total,
            'half' => total / 2,
            'none' => 0.0,
            'custom' => (_customShare ?? autoShare).clamp(0.0, total),
            _ => autoShare,
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TravelRow(
                key: const ValueKey('ticket_bill'),
                leading: const TravelIcon(
                  AppIcons.receiptLong,
                  tone: TravelTone.leaf,
                ),
                title: 'Add ${rupees(total)} to trip spending?',
                sub: !_bill
                    ? 'Off by default · tap to log your share in Money'
                    : _shareChoice == 'none'
                    ? 'Not added to your personal Money spending'
                    : (chosenShare - total).abs() > 0.5
                    ? 'Your share in Money: ${rupees(chosenShare)} (of ${rupees(total)})'
                    : 'Your share in Money: ${rupees(total)} (full ticket)',
                end: TravelTick(_bill),
                line: !_bill,
                onTap: () => setState(() => _bill = !_bill),
              ),
              if (_bill)
                Padding(
                  padding: const EdgeInsets.fromLTRB(54, 4, 4, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        passengers >= 2
                            ? 'Found $passengers passengers — how much is yours?'
                            : 'How much of ${rupees(total)} is your share?',
                        style: travelSmall(context),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          TravelChip(
                            'Full · ${rupees(total)}',
                            on:
                                _shareChoice == 'full' ||
                                (_shareChoice == 'auto' && passengers < 2),
                            onTap: () => setState(() => _shareChoice = 'full'),
                          ),
                          TravelChip(
                            passengers > 2
                                ? '1/$passengers · ${rupees(total / passengers)}'
                                : 'Half · ${rupees(total / 2)}',
                            on:
                                _shareChoice == 'half' ||
                                (_shareChoice == 'auto' && passengers >= 2),
                            onTap: () => setState(() {
                              _shareChoice = passengers > 2 ? 'auto' : 'half';
                            }),
                          ),
                          TravelChip(
                            _shareChoice == 'custom' && _customShare != null
                                ? 'Custom · ${rupees(_customShare)}'
                                : 'Custom',
                            on: _shareChoice == 'custom',
                            onTap: () async {
                              final c = TextEditingController(
                                text: chosenShare.toStringAsFixed(0),
                              );
                              final val = await showAscentSheet<double>(
                                context: context,
                                builder: (sheet) => Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    16,
                                    20,
                                    20,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Your share in Money',
                                        style: travelTitle(sheet),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Total ticket fare is ${rupees(total)}. Enter only what you actually paid for yourself.',
                                        style: travelSmall(sheet),
                                      ),
                                      const SizedBox(height: 12),
                                      TextField(
                                        controller: c,
                                        autofocus: true,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        decoration: const InputDecoration(
                                          prefixText: '₹ ',
                                          hintText: 'e.g. 10000',
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      TravelButton(
                                        'Use this amount',
                                        onTap: () {
                                          final parsed = double.tryParse(
                                            c.text.replaceAll(
                                              RegExp(r'[^\d.]'),
                                              '',
                                            ),
                                          );
                                          Navigator.of(sheet).pop(parsed);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                              c.dispose();
                              if (val != null && mounted) {
                                setState(() {
                                  _shareChoice = 'custom';
                                  _customShare = val.clamp(0.0, total);
                                });
                              }
                            },
                          ),
                          TravelChip(
                            'Not mine · ₹0',
                            on: _shareChoice == 'none',
                            onTap: () => setState(() => _shareChoice = 'none'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        }(),
      ],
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
            onTap:
                d.missing.isEmpty &&
                    d.priceOr == null &&
                    (editing || _who.isEmpty || _me != null)
                ? _save
                : null,
          ),
          if (d.missing.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Still needed: ${d.missing.join(' and ')}',
              textAlign: TextAlign.center,
              style: travelSmall(context),
            ),
          ] else if (d.priceOr != null) ...[
            const SizedBox(height: 6),
            Text(
              'Tap Edit details above to confirm the total fare.',
              textAlign: TextAlign.center,
              style: travelSmall(context),
            ),
          ] else if (!editing && _who.isNotEmpty && _me == null) ...[
            const SizedBox(height: 6),
            Text(
              'Go back to check view and pick which traveller is you.',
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
          if (moves && place != null) ...[
            Text(
              place,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: right ? TextAlign.end : TextAlign.start,
              style: travelHead(context, size: 19),
            ),
            const SizedBox(height: 3),
          ],
          Text(
            at == null
                ? '–'
                : timed
                ? bookingTime(at, d.kind)
                : DateFormat('d MMM yyyy').format(at),
            style: travelHead(context, size: moves && place != null ? 18 : 24),
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (!moves) right ? 'Check out' : 'Check in',
              if (at != null && timed) bookingDay(at),
            ].join('\n'),
            textAlign: right ? TextAlign.end : TextAlign.start,
            style: travelSmall(context).copyWith(fontSize: 13),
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
            color: p.leaf,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(
                  bookingIcon(d.kind),
                  size: 21,
                  color: TravelPalette.onLeaf,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    head.isEmpty ? d.kind.label : head,
                    style: AscentTextStyles.label.copyWith(
                      color: TravelPalette.onLeaf,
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
                    color: TravelPalette.onLeaf,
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
