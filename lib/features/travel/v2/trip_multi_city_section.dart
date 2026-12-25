import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_screen.dart' show openOriginalTicket;
import 'travel_v2_widgets.dart';

/// Complete, zero-friction, NON-BLOCKING Multi-City & International planner
/// section for `TripBookingsV2Screen`:
/// - Toggle Domestic ↔ International (persisted per trip!)
/// - Build any route chain (e.g. Bhopal → Delhi → Rishikesh → Delhi → Bhopal)
/// - Live matched legs & per-city stays with 1-tap Book / Upload PDF / Skip
/// - Real offline Documents Vault (Passport, Visa, Aadhaar, Insurance, Permits,
///   + custom docs) — instant PDF/photo upload without PNR or dates!
class TripMultiCitySection extends ConsumerStatefulWidget {
  const TripMultiCitySection({
    super.key,
    required this.trip,
    required this.bookings,
  });

  final TripView trip;
  final List<BookingView> bookings;

  @override
  ConsumerState<TripMultiCitySection> createState() =>
      _TripMultiCitySectionState();
}

class _TripMultiCitySectionState extends ConsumerState<TripMultiCitySection> {
  final _cityCtrl = TextEditingController();
  final _docCtrl = TextEditingController();
  bool _editingRoute = false;
  bool _addingDoc = false;

  @override
  void dispose() {
    _cityCtrl.dispose();
    _docCtrl.dispose();
    super.dispose();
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
        err = 'Could not read one file.';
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
          tripId: widget.trip.id,
          docKey: doc.key,
          title: doc.title,
          files: loaded,
        );
    final it = ref.read(tripItineraryProvider(widget.trip.id));
    if (!it.checkedDocs.contains(doc.key)) {
      await ref
          .read(tripItineraryProvider(widget.trip.id).notifier)
          .toggleDocChecked(doc.key);
    }
    ref.invalidate(tripBookingsProvider(widget.trip.id));
    if (mounted) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(
        context,
        message: '${doc.title} saved offline.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final it = ref.watch(tripItineraryProvider(widget.trip.id));
    final notifier = ref.read(tripItineraryProvider(widget.trip.id).notifier);

    final legs = it.expectedLegs;
    final matchedLegs = matchLegs(legs, widget.bookings);
    final stays = it.staySlots;
    final matchedStays = matchStays(stays, widget.bookings);
    final docs = it.docs;
    final stats = it.readiness(widget.bookings);
    final legsReady = stats.legsDone;
    final staysReady = stats.staysDone;
    final docsReady = stats.docsDone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Scope + Readiness Pill Header (non-blocking, always clear)
        TravelV2Card(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _ScopePill(
                      label: 'Domestic',
                      active: !it.isInternational,
                      accent: p.leaf,
                      ink: p.leafInk,
                      onTap: () {
                        AscentHaptics.selectionClick();
                        notifier.setScope(TripScope.domestic);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ScopePill(
                      label: 'International',
                      active: it.isInternational,
                      accent: p.honey,
                      ink: p.ink,
                      onTap: () {
                        AscentHaptics.selectionClick();
                        notifier.setScope(TripScope.international);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (legs.isNotEmpty)
                    _CountBadge(
                      label: 'Legs',
                      done: legsReady,
                      total: legs.length,
                    ),
                  if (stays.isNotEmpty)
                    _CountBadge(
                      label: 'Stays',
                      done: staysReady,
                      total: stays.length,
                    ),
                  _CountBadge(
                    label: 'Docs',
                    done: docsReady,
                    total: docs.length,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: p.line.withValues(alpha: 0.65)),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      it.routeCities.isEmpty
                          ? 'Single city trip — add stops for multi-city'
                          : it.routeLine,
                      style: AscentTextStyles.meta.copyWith(
                        color: it.routeCities.isEmpty ? p.soft : p.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const ValueKey('itinerary_edit_route'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _editingRoute = !_editingRoute),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        _editingRoute
                            ? 'Done'
                            : it.routeCities.isEmpty
                            ? '+ Route'
                            : 'Edit',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.leafInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_editingRoute) ...[
                const SizedBox(height: 10),
                if (it.routeCities.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < it.routeCities.length; i++)
                        Chip(
                          label: Text(
                            '${i + 1}. ${it.routeCities[i]}',
                            style: AscentTextStyles.meta.copyWith(color: p.ink),
                          ),
                          deleteIcon: Icon(AppIcons.close, size: 14, color: p.soft),
                          onDeleted: () => notifier.removeCityAt(i),
                          side: BorderSide(color: p.line),
                          backgroundColor: p.card,
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('itinerary_city_input'),
                        controller: _cityCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          hintText: 'Add stop (e.g. Bhopal, Delhi, Rishikesh)',
                          hintStyle: AscentTextStyles.meta.copyWith(
                            color: p.soft,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.line),
                          ),
                        ),
                        onSubmitted: (v) {
                          if (v.trim().isEmpty) return;
                          notifier.addRouteText(v);
                          _cityCtrl.clear();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const ValueKey('itinerary_city_add'),
                      onPressed: () {
                        if (_cityCtrl.text.trim().isEmpty) return;
                        notifier.addRouteText(_cityCtrl.text);
                        _cityCtrl.clear();
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Tip: paste a full chain like Bhopal → Delhi → Rishikesh → Delhi → Bhopal.',
                  style: AscentTextStyles.meta.copyWith(
                    color: p.soft,
                    fontSize: 11.2,
                  ),
                ),
                if (it.routeCities.length >= 2 &&
                    it.routeCities.first.toLowerCase() !=
                        it.routeCities.last.toLowerCase()) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: notifier.makeRoundTrip,
                      icon: const Icon(AppIcons.repeat, size: 15),
                      label: Text('Return to ${it.routeCities.first}'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),

        // 2. Multi-city Route Legs (only shown when user builds a route >= 2 cities)
        if (legs.isNotEmpty) ...[
          const SizedBox(height: 16),
          TravelV2SectionLabel(
            'Route legs',
            trailing: '$legsReady of ${legs.length} ready',
          ),
          TravelV2Card(
            child: Column(
              children: [
                for (final (i, leg) in legs.indexed) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  Builder(
                    builder: (_) {
                      final booking = matchedLegs[leg.key];
                      final skipped = it.skippedLegs.contains(leg.key);
                      final hasPdf = booking?.files.isNotEmpty ?? false;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              booking != null
                                  ? AppIcons.checkCircleOutline
                                  : skipped
                                  ? AppIcons.removeCircleOutline
                                  : AppIcons.train,
                              size: 18,
                              color: booking != null
                                  ? p.leafInk
                                  : skipped
                                  ? p.soft
                                  : p.honeyInk,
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
                                      decoration: skipped
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  Text(
                                    booking != null
                                        ? '${booking.headline} · ${DateFormat('d MMM').format(booking.row.startAt)}'
                                        : skipped
                                        ? 'Own transport / skipped'
                                        : 'Pending ticket',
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
                            if (booking != null && hasPdf)
                              _MiniAction(
                                label: 'PDF ›',
                                accent: p.leaf,
                                ink: p.leafInk,
                                onTap: () => openOriginalTicket(
                                  context,
                                  ref,
                                  booking.files.first,
                                ),
                              )
                            else if (booking != null)
                              _MiniAction(
                                label: 'Open',
                                accent: p.line,
                                ink: p.ink,
                                onTap: () => context.open(
                                  '/travel/booking?id=${booking.id}',
                                ),
                              )
                            else ...[
                              _MiniAction(
                                label: skipped ? 'Undo' : 'Skip',
                                accent: p.line,
                                ink: p.soft,
                                onTap: () => notifier.toggleLegSkip(leg.key),
                              ),
                              if (!skipped) ...[
                                const SizedBox(width: 6),
                                _MiniAction(
                                  label: 'Add',
                                  accent: p.leaf,
                                  ink: p.leafInk,
                                  onTap: () => context.open(
                                    '/travel/add-booking?trip=${widget.trip.id}&kind=train',
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],

        // 3. Per-city Stays (Delhi #1, Rishikesh, Delhi #2 tracked independently!)
        if (stays.length > 1) ...[
          const SizedBox(height: 16),
          TravelV2SectionLabel(
            'Stays by city',
            trailing: '$staysReady of ${stays.length} ready',
          ),
          TravelV2Card(
            child: Column(
              children: [
                for (final (i, slot) in stays.indexed) ...[
                  if (i > 0) Divider(height: 1, color: p.line),
                  Builder(
                    builder: (_) {
                      final booking = matchedStays[slot.key];
                      final skipped = it.skippedStays.contains(slot.key);
                      final hasPdf = booking?.files.isNotEmpty ?? false;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              booking != null
                                  ? AppIcons.checkCircleOutline
                                  : skipped
                                  ? AppIcons.removeCircleOutline
                                  : AppIcons.hotel,
                              size: 18,
                              color: booking != null
                                  ? p.leafInk
                                  : skipped
                                  ? p.soft
                                  : p.honeyInk,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    slot.isReturnStop
                                        ? '${slot.city} (return stay)'
                                        : slot.city,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: skipped ? p.soft : p.ink,
                                      fontWeight: FontWeight.w700,
                                      decoration: skipped
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  Text(
                                    booking != null
                                        ? '${booking.row.title} · ${DateFormat('d MMM').format(booking.row.startAt)}'
                                        : skipped
                                        ? 'Own stay / skipped'
                                        : 'No hotel linked yet',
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
                            if (booking != null && hasPdf)
                              _MiniAction(
                                label: 'PDF ›',
                                accent: p.leaf,
                                ink: p.leafInk,
                                onTap: () => openOriginalTicket(
                                  context,
                                  ref,
                                  booking.files.first,
                                ),
                              )
                            else if (booking != null)
                              _MiniAction(
                                label: 'Open',
                                accent: p.line,
                                ink: p.ink,
                                onTap: () => context.open(
                                  '/travel/booking?id=${booking.id}',
                                ),
                              )
                            else ...[
                              _MiniAction(
                                label: skipped ? 'Undo' : 'Skip',
                                accent: p.line,
                                ink: p.soft,
                                onTap: () => notifier.toggleStaySkip(slot.key),
                              ),
                              if (!skipped) ...[
                                const SizedBox(width: 6),
                                _MiniAction(
                                  label: 'Add',
                                  accent: p.leaf,
                                  ink: p.leafInk,
                                  onTap: () => context.open(
                                    '/travel/add-booking?trip=${widget.trip.id}&kind=stay',
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],

        // 4. Interactive Offline Documents Vault (Domestic & International)
        const SizedBox(height: 16),
        TravelV2SectionLabel(
          it.isInternational ? 'International documents' : 'Documents',
          trailing: '$docsReady of ${docs.length} ready',
        ),
        TravelV2Card(
          child: Column(
            children: [
              for (final (i, doc) in docs.indexed) ...[
                if (i > 0) Divider(height: 1, color: p.line.withValues(alpha: 0.65)),
                Builder(
                  builder: (_) {
                    final docBooking = matchDocBooking(doc.key, widget.bookings);
                    final hasFile = docBooking?.files.isNotEmpty ?? false;
                    final checked = hasFile || it.checkedDocs.contains(doc.key);
                    final skipped = !checked && it.skippedDocs.contains(doc.key);
                    return InkWell(
                      onTap: docBooking != null
                          ? () => context.open(
                              '/travel/booking?id=${docBooking.id}',
                            )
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
                                        ? docBooking!.files.length > 1
                                              ? '${docBooking.files.first.name} +${docBooking.files.length - 1}'
                                              : docBooking.files.first.name
                                        : skipped
                                        ? 'Not needed for this trip'
                                        : doc.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: hasFile ? p.leafInk : p.soft,
                                      fontSize: 11.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (hasFile)
                              _MiniAction(
                                label: 'PDF ›',
                                accent: p.leaf,
                                ink: p.leafInk,
                                onTap: () => openOriginalTicket(
                                  context,
                                  ref,
                                  docBooking!.files.first,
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
                                _MiniAction(
                                  label: skipped ? 'Undo' : 'Skip',
                                  accent: p.line,
                                  ink: p.soft,
                                  onTap: () =>
                                      notifier.toggleDocSkipped(doc.key),
                                ),
                              if (!skipped) ...[
                                const SizedBox(width: 6),
                                _MiniAction(
                                  label: 'Attach',
                                  accent: p.leaf,
                                  ink: p.leafInk,
                                  onTap: () => _attachDocFile(doc),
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
                            hintText: 'e.g. Kedarnath permit, Schengen letter',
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
                            if (v.trim().isNotEmpty) {
                              notifier.addCustomDoc(v);
                            }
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
                        key: const ValueKey('itinerary_add_doc'),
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
      ],
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    required this.label,
    required this.active,
    required this.accent,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color accent;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? accent : p.line),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AscentTextStyles.meta.copyWith(
            color: active ? ink : p.soft,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({
    required this.label,
    required this.done,
    required this.total,
  });

  final String label;
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final complete = total > 0 && done >= total;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: complete ? p.leaf.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: complete ? p.leaf : p.line),
      ),
      child: Text(
        '$label $done/$total',
        style: AscentTextStyles.meta.copyWith(
          color: complete ? p.leafInk : p.soft,
          fontSize: 11.2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.label,
    required this.accent,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final Color accent;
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
        border: Border.all(color: accent),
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
