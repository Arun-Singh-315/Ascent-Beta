import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_vault_bridge.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_screen.dart' show openOriginalTicket;
import 'travel_v2_widgets.dart';

/// Dedicated International pre-booking cycle (`2 of 5` -> `3 of 5` -> Bookings).
/// Runs ONLY for International trips; Domestic trips never see Passport/Visa
/// steps and land straight on the common Tickets · Hotels · Docs hub.
class TripIntlPrepScreen extends ConsumerStatefulWidget {
  const TripIntlPrepScreen({
    super.key,
    required this.tripId,
    this.fromBookings = false,
  });

  final String tripId;

  /// True when opened from the Docs tab to update Passport/Visa later.
  final bool fromBookings;

  @override
  ConsumerState<TripIntlPrepScreen> createState() => _TripIntlPrepScreenState();
}

class _TripIntlPrepScreenState extends ConsumerState<TripIntlPrepScreen> {
  int _part = 0; // 0 = Passport & Visa, 1 = Essentials
  final _docCtrl = TextEditingController();
  bool _addingDoc = false;

  @override
  void dispose() {
    _docCtrl.dispose();
    super.dispose();
  }

  Future<void> _attachDoc(String docKey, String title) async {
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
          docKey: docKey,
          title: title,
          files: loaded,
        );
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .setDocStatus(docKey, checked: true, skipped: false);
    ref.invalidate(tripBookingsProvider(widget.tripId));
    if (mounted) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(context, message: '$title saved offline.');
    }
  }

  void _finish() {
    if (widget.fromBookings) {
      Navigator.of(context).maybePop();
    } else {
      context.pushReplacement('/travel/v2/bookings?id=${widget.tripId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final bookings =
        ref.watch(tripBookingsProvider(widget.tripId)).value ?? const [];
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    final tripName = trip?.trip.name ?? 'International trip';
    final returnRef = trip?.trip.endDay ?? trip?.trip.startDay ?? DateTime.now();
    final countryInfo = it.countryInfo(tripName);

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(
              backLabel: _part == 1 ? 'Visa' : (widget.fromBookings ? 'Bookings' : 'Basics'),
              onBack: () {
                if (_part == 1) {
                  setState(() => _part = 0);
                } else {
                  Navigator.of(context).maybePop();
                }
              },
              centerLabel: '$tripName · International',
              trailingText: 'Intl · ${_part + 1} of 2',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s12,
                  AppSpace.s20,
                  AppSpace.s20,
                ),
                children: _part == 0
                    ? _buildPassportVisa(
                        context,
                        it,
                        notifier,
                        bookings,
                        returnRef,
                        countryInfo,
                      )
                    : _buildEssentials(context, it, notifier, bookings),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                10,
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
                  TextButton(
                    key: const ValueKey('intl_prep_skip'),
                    onPressed: _finish,
                    child: Text(
                      'Skip for now & go to Tickets & Hotels ›',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TravelV2Button(
                    _part == 0
                        ? 'Next: Travel essentials ›'
                        : (widget.fromBookings
                              ? 'Done · Back to Documents'
                              : 'Continue to Tickets & Hotels ›'),
                    key: const ValueKey('intl_prep_next'),
                    accentLeaf: _part == 1,
                    onTap: () {
                      if (_part == 0) {
                        setState(() => _part = 1);
                      } else {
                        _finish();
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickPassportExpiry(
    TripItineraryNotifier notifier,
    DateTime? current,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year + 2, now.month, now.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
      helpText: 'Passport expiry date',
    );
    if (picked != null) {
      await notifier.setPassportExpiry(picked);
    }
  }

  List<Widget> _buildPassportVisa(
    BuildContext context,
    TripItinerary it,
    TripItineraryNotifier notifier,
    List<BookingView> bookings,
    DateTime returnRef,
    CountryTravelInfo? countryInfo,
  ) {
    final p = context.travel;
    final t = context.tokens;
    final passportDoc = matchDocBooking('passport', bookings);
    final hasPassportFile = passportDoc?.files.isNotEmpty ?? false;
    final passportReady =
        hasPassportFile || it.checkedDocs.contains('passport');
    final validity = it.passportValidity(returnRef);

    final visaDoc = matchDocBooking('visa', bookings);
    final hasVisaFile = visaDoc?.files.isNotEmpty ?? false;

    return [
      Text(
        'Passport & Visa',
        style: AscentTextStyles.screenTitle.copyWith(
          color: p.ink,
          fontSize: 27,
          height: 1.1,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Keep international entry papers sorted before booking flights and hotels. Everything here stays offline and optional.',
        style: AscentTextStyles.meta.copyWith(
          color: p.soft,
          fontSize: 13.2,
          height: 1.38,
        ),
      ),
      const SizedBox(height: 18),

      // Passport card
      TravelV2SectionLabel(
        '1. Passport',
        trailing: passportReady ? 'Ready ✓' : 'Check validity',
      ),
      TravelV2Card(
        padding: const EdgeInsets.all(14),
        borderColor: passportReady ? p.leaf.withValues(alpha: 0.5) : p.line,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  passportReady ? AppIcons.checkCircle : AppIcons.badge,
                  size: 20,
                  color: passportReady ? p.leafInk : p.ink,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Valid 6+ months beyond return?',
                        style: AscentTextStyles.cardTitle.copyWith(
                          color: p.ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        hasPassportFile
                            ? passportDoc!.files.first.name
                            : 'Attach a copy to access without internet.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: hasPassportFile ? p.leafInk : p.soft,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hasPassportFile)
                  _ChoicePill(
                    label: 'Saved offline ✓',
                    active: true,
                    onTap: () => openOriginalTicket(
                      context,
                      ref,
                      passportDoc!.files.first,
                    ),
                  )
                else
                  _ChoicePill(
                    label: passportReady ? 'Ready ✓' : 'Have it ready',
                    active: passportReady,
                    onTap: () {
                      AscentHaptics.selectionClick();
                      notifier.setDocStatus(
                        'passport',
                        checked: !passportReady,
                        skipped: false,
                      );
                    },
                  ),
                _ChoicePill(
                  label: hasPassportFile ? 'Manage file ›' : 'Attach PDF / photo',
                  active: hasPassportFile,
                  onTap: hasPassportFile
                      ? () => openOriginalTicket(
                          context,
                          ref,
                          passportDoc!.files.first,
                        )
                      : () => _attachDoc('passport', 'Passport'),
                ),
                _ChoicePill(
                  label: it.vaultDocLinks.containsKey('passport')
                      ? 'In Vault ✓'
                      : 'From Vault',
                  active: it.vaultDocLinks.containsKey('passport'),
                  onTap: () {
                    final linkedId = it.vaultDocLinks['passport'];
                    if (linkedId != null) {
                      openLinkedVaultItem(context, ref, linkedId);
                    } else {
                      pickAndLinkFromVault(
                        context: context,
                        ref: ref,
                        tripId: widget.tripId,
                        doc: internationalDocTemplates.first,
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: p.line.withValues(alpha: 0.7)),
            const SizedBox(height: 9),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _pickPassportExpiry(notifier, it.passportExpiry),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(AppIcons.calendarToday, size: 16, color: p.soft),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.passportExpiry == null
                                ? 'Set expiry date (checks 6-month rule)'
                                : 'Expires ${DateFormat('d MMM yyyy').format(it.passportExpiry!)}',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.6,
                            ),
                          ),
                          if (validity == PassportValidity.expired)
                            Text(
                              'Expires before return — renew urgently',
                              style: AscentTextStyles.meta.copyWith(
                                color: t.danger,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.4,
                              ),
                            )
                          else if (validity == PassportValidity.underSixMonths)
                            Text(
                              'Under 6 months left past return — many countries reject entry',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.honeyInk,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.4,
                              ),
                            )
                          else if (validity == PassportValidity.valid)
                            Text(
                              'Valid 6+ months past return ✓',
                              style: AscentTextStyles.meta.copyWith(
                                color: p.leafInk,
                                fontWeight: FontWeight.w600,
                                fontSize: 11.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      it.passportExpiry == null ? 'Pick ›' : 'Change',
                      style: AscentTextStyles.meta.copyWith(
                        color: p.leafInk,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      if (countryInfo != null) ...[
        const SizedBox(height: 16),
        TravelV2SectionLabel('Country quick info', trailing: countryInfo.country),
        TravelV2Card(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  Text(
                    'Currency: ${countryInfo.currency}',
                    style: AscentTextStyles.meta.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.2,
                    ),
                  ),
                  Text(
                    'Emergency: ${countryInfo.emergencyNumber}',
                    style: AscentTextStyles.meta.copyWith(
                      color: p.honeyInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.2,
                    ),
                  ),
                  Text(
                    countryInfo.timezoneNote,
                    style: AscentTextStyles.meta.copyWith(
                      color: p.soft,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                countryInfo.visaHint,
                style: AscentTextStyles.meta.copyWith(
                  color: p.soft,
                  fontSize: 11.8,
                  height: 1.32,
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 18),

      // Visa card
      TravelV2SectionLabel(
        '2. Visa status',
        trailing: it.visaState == VisaState.unknown ? null : it.visaState.label,
      ),
      TravelV2Card(
        padding: const EdgeInsets.all(14),
        borderColor: it.visaState.isReady || hasVisaFile
            ? p.leaf.withValues(alpha: 0.5)
            : p.line,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'What is the visa rule for this trip?',
              style: AscentTextStyles.cardTitle.copyWith(
                color: p.ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final st in const [
                  VisaState.visaFree,
                  VisaState.onArrival,
                  VisaState.haveIt,
                  VisaState.needToApply,
                ])
                  _ChoicePill(
                    label: st.label,
                    active: it.visaState == st,
                    amber: st == VisaState.needToApply,
                    onTap: () {
                      AscentHaptics.selectionClick();
                      notifier.setVisaState(st);
                    },
                  ),
              ],
            ),
            if (it.visaState == VisaState.haveIt ||
                it.visaState == VisaState.needToApply ||
                hasVisaFile) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: p.line.withValues(alpha: 0.7)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      hasVisaFile
                          ? 'Saved: ${visaDoc!.files.first.name}'
                          : 'Keep e-Visa PDF or approval saved offline',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: hasVisaFile ? p.leafInk : p.soft,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ChoicePill(
                    label: hasVisaFile ? 'PDF ›' : 'Attach PDF',
                    active: hasVisaFile,
                    onTap: hasVisaFile
                        ? () => openOriginalTicket(
                            context,
                            ref,
                            visaDoc!.files.first,
                          )
                        : () => _attachDoc('visa', 'Visa / e-Visa'),
                  ),
                  const SizedBox(width: 6),
                  _ChoicePill(
                    label: it.vaultDocLinks.containsKey('visa')
                        ? 'Vault ✓'
                        : 'Vault',
                    active: it.vaultDocLinks.containsKey('visa'),
                    onTap: () {
                      final linkedId = it.vaultDocLinks['visa'];
                      if (linkedId != null) {
                        openLinkedVaultItem(context, ref, linkedId);
                      } else {
                        pickAndLinkFromVault(
                          context: context,
                          ref: ref,
                          tripId: widget.tripId,
                          doc: internationalDocTemplates[1],
                        );
                      }
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildEssentials(
    BuildContext context,
    TripItinerary it,
    TripItineraryNotifier notifier,
    List<BookingView> bookings,
  ) {
    final p = context.travel;
    final essentials = it.docs
        .where((d) => d.key != 'passport' && d.key != 'visa')
        .toList();

    return [
      Text(
        'Travel essentials',
        style: AscentTextStyles.screenTitle.copyWith(
          color: p.ink,
          fontSize: 27,
          height: 1.1,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Mark what you already have, attach policy PDFs offline, or skip anything not required for your destination.',
        style: AscentTextStyles.meta.copyWith(
          color: p.soft,
          fontSize: 13.2,
          height: 1.38,
        ),
      ),
      const SizedBox(height: 18),
      TravelV2Card(
        child: Column(
          children: [
            for (final (i, doc) in essentials.indexed) ...[
              if (i > 0) Divider(height: 1, color: p.line.withValues(alpha: 0.7)),
              Builder(
                builder: (_) {
                  final b = matchDocBooking(doc.key, bookings);
                  final hasFile = b?.files.isNotEmpty ?? false;
                  final checked = hasFile || it.checkedDocs.contains(doc.key);
                  final skipped = !checked && it.skippedDocs.contains(doc.key);
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 11,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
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
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.title,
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
                                    hasFile
                                        ? b!.files.first.name
                                        : skipped
                                        ? 'Not needed'
                                        : doc.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.meta.copyWith(
                                      color: hasFile ? p.leafInk : p.soft,
                                      fontSize: 11.6,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 7,
                          runSpacing: 6,
                          children: [
                            _ChoicePill(
                              label: checked ? 'Ready ✓' : 'Have it',
                              active: checked,
                              onTap: () => notifier.toggleDocChecked(doc.key),
                            ),
                            _ChoicePill(
                              label: hasFile ? 'PDF ›' : 'Attach PDF',
                              active: hasFile,
                              onTap: hasFile
                                  ? () => openOriginalTicket(
                                      context,
                                      ref,
                                      b!.files.first,
                                    )
                                  : () => _attachDoc(doc.key, doc.title),
                            ),
                            _ChoicePill(
                              label: it.vaultDocLinks.containsKey(doc.key)
                                  ? 'In Vault ✓'
                                  : 'From Vault',
                              active: it.vaultDocLinks.containsKey(doc.key),
                              onTap: () {
                                final linkedId = it.vaultDocLinks[doc.key];
                                if (linkedId != null) {
                                  openLinkedVaultItem(context, ref, linkedId);
                                } else {
                                  pickAndLinkFromVault(
                                    context: context,
                                    ref: ref,
                                    tripId: widget.tripId,
                                    doc: doc,
                                  );
                                }
                              },
                            ),
                            if (!hasFile)
                              _ChoicePill(
                                label: skipped ? 'Undo skip' : 'Not needed',
                                active: skipped,
                                muted: true,
                                onTap: () => notifier.toggleDocSkipped(doc.key),
                              ),
                          ],
                        ),
                      ],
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
                          hintText: 'e.g. Invitation letter, Rail pass',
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
              InkWell(
                onTap: () => setState(() => _addingDoc = true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.add, size: 16, color: p.leafInk),
                      const SizedBox(width: 6),
                      Text(
                        'Add custom document',
                        style: AscentTextStyles.meta.copyWith(
                          color: p.leafInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.active,
    required this.onTap,
    this.amber = false,
    this.muted = false,
  });

  final String label;
  final bool active;
  final bool amber;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final border = active
        ? (amber
              ? p.honey
              : muted
              ? p.soft
              : p.leaf)
        : p.line;
    final bg = active
        ? (amber
              ? p.honey.withValues(alpha: 0.16)
              : muted
              ? p.soft.withValues(alpha: 0.12)
              : p.leaf.withValues(alpha: 0.14))
        : Colors.transparent;
    final ink = active
        ? (amber
              ? p.ink
              : muted
              ? p.soft
              : p.leafInk)
        : p.soft;

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: AscentTextStyles.meta.copyWith(
            color: ink,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
