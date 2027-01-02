import '../../core/services/haptics.dart';
import '../../shared/widgets/row_chevron.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/features/feature_registry.dart';
import '../../core/travel/booking_providers.dart';
import '../../core/travel/booking_service.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_slot_truth.dart';
import '../../core/travel/trip_checklist_engine.dart';
import '../../core/travel/trip_itinerary.dart';
import '../../core/travel/trip_resume.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_icon.dart';
import '../../shared/widgets/ascent_small_button.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../home/v7/home_dark_glass.dart';
import '../home/v7/home_region.dart';
import 'bill_sheet.dart';
import 'booking/ticket_found.dart';
import 'travel_ui.dart';
import 'visit_sheet.dart';

/// Home's Travel section. On a trip it is the trip's own live view, the
/// same as the top of the trip page: setting out, the train and how late it
/// is, landing (a cab, the hotel), or the next place with its way there and
/// "Been there", and in the evening the day written for you. Under it, what
/// the trip has cost with a quiet "Add a spend". With a trip ahead: that
/// trip's card. With none: where to next. Visits waiting for a bill or
/// photos ask once underneath (Arun, 20 Dec 2026: no old "I'm here / Add
/// bill" buttons on Home; saving a place stays on Travel and the trip).
class HomeTravelCard extends ConsumerWidget {
  const HomeTravelCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(unlockedFeaturesProvider).contains(AscentFeature.travel)) {
      return const SizedBox.shrink();
    }
    final tint = travelTint(context);
    final live = ref.watch(liveTripProvider);
    final atHand = live == null ? ref.watch(tripAtHandProvider) : null;
    final activeTrip = live ?? atHand;
    final prompts = ref.watch(visitPromptsProvider).value ?? const [];
    final now = DateTime.now();
    return HomeRegion(
      key: const ValueKey('home_travel_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeRegionHeader(
            glyph: AscentGlyph.travel,
            title: live == null
                ? 'Travel'
                : [live.trip.name, ?live.dayLabel(now)].join(' · '),
            tint: tint,
            trailing: AscentSmallButton.ghost(
              key: const ValueKey('home_travel_open'),
              label: activeTrip == null ? 'All' : 'Open all',
              semanticLabel: activeTrip == null
                  ? 'Open Travel'
                  : 'Open all trips',
              onPressed: () => context.open('/travel'),
            ),
          ),
          const SizedBox(height: 12),
          if (live != null)
            _ActiveTripHomeCard(trip: live, isLive: true)
          else if (atHand != null)
            _ActiveTripHomeCard(trip: atHand, isLive: false)
          else
            const _QuickTripStarter(),
          const TicketFoundCard(),
          for (final p in prompts.take(2)) ...[
            const SizedBox(height: 12),
            _Prompt(key: ValueKey('prompt_${p.visit.id}'), prompt: p),
          ],
        ],
      ),
    );
  }
}

/// Big, active, real-time Travel card inside Home's body: shows exact dates &
/// day count, honest 3-state badges (incl. `Hotel · Own stay` & `PDF missing`),
/// live bill total + big `+ Add bill` action, and 1-tap `Tickets / Hotels /
/// Docs / Plan next` navigation. Updates immediately whenever a ticket, hotel,
/// doc, bill, or PDF is added or removed.
class _ActiveTripHomeCard extends ConsumerWidget {
  const _ActiveTripHomeCard({required this.trip, required this.isLive});
  final TripView trip;
  final bool isLive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bookings =
        ref.watch(tripBookingsProvider(trip.id)).value ?? const <BookingView>[];
    final itinerary = ref.watch(tripItineraryProvider(trip.id));
    final pending = computeTripPendingSummary(
      trip: trip,
      it: itinerary,
      bookings: bookings,
      now: DateTime.now(),
    );
    final resume = resolveTripResume(
      trip: trip,
      bookings: bookings,
      itinerary: itinerary,
      isLive: isLive,
    );
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    final days = trip.trip.startDay == null
        ? 0
        : (trip.trip.endDay == null
              ? 1
              : (calendarDays(trip.trip.startDay!, trip.trip.endDay!) + 1)
                    .clamp(1, 366));
    final people = trip.people.length;
    final billCount = trip.expenses.where((e) => e.kind == 'expense').length;
    final docCount = bookings
        .where((b) => !b.cancelled && isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final pdfCount = bookings
        .where((b) => !b.cancelled && !isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final nextLeg = nextUpcomingLeg(bookings, DateTime.now());
    final isQuickOuting = itinerary.isQuickOuting;
    final hasMissingPdf = resume.missingPdfCount > 0;
    final nextPnr = (nextLeg?.row.ref ?? '').trim();
    final timeFmt = DateFormat('d MMM, h:mm a');
    final tintAlpha = dark ? 0.16 : 0.12;
    final badgeColor = hasMissingPdf
        ? t.danger
        : resume.isComplete && !isLive
        ? t.success
        : t.action;
    final badgeFill = hasMissingPdf
        ? t.danger.withValues(alpha: tintAlpha)
        : resume.isComplete && !isLive
        ? t.success.withValues(alpha: tintAlpha)
        : t.actionTint;
    final badgeLabel = isLive
        ? (hasMissingPdf ? 'PDF missing' : 'Live')
        : hasMissingPdf
        ? (resume.missingPdfCount == 1
              ? '1 PDF missing'
              : '${resume.missingPdfCount} PDFs missing')
        : resume.isComplete
        ? 'All set'
        : 'Pending';

    final bannerInk = hasMissingPdf
        ? t.danger
        : resume.isComplete
        ? t.success
        : t.action;
    final bannerFill = hasMissingPdf
        ? t.danger.withValues(alpha: tintAlpha)
        : resume.isComplete
        ? t.success.withValues(alpha: tintAlpha)
        : t.actionTint;

    return Column(
      key: ValueKey(isLive ? 'home_trip_live_card' : 'trip_at_hand'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isLive) ...[
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.open('/travel/trip?id=${trip.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.trip.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (dates != null && dates.isNotEmpty)
                              days > 0
                                  ? '$dates ($days ${days == 1 ? 'day' : 'days'})'
                                  : dates
                            else
                              'Flexible dates',
                            people <= 1 ? 'Just you' : '$people going',
                            if (itinerary.isInternational) 'Intl',
                          ].join(' · '),
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 13,
                          ),
                        ),
                        if (itinerary.routeCities.length >= 2) ...[
                          const SizedBox(height: 3),
                          Text(
                            itinerary.routeLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.label,
                              fontSize: 12.4,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeFill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badgeLabel,
                      style: AscentTextStyles.meta.copyWith(
                        color: badgeColor,
                        fontSize: 11.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        // Honest 3-state badges (incl. `Hotel · Own stay` & `1 PDF missing`).
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final b in resume.badges)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: b.done
                      ? t.success.withValues(alpha: tintAlpha)
                      : b.label.contains('missing')
                      ? t.danger.withValues(alpha: tintAlpha)
                      : t.recessed.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: b.done
                        ? t.success.withValues(alpha: 0.35)
                        : b.label.contains('missing')
                        ? t.danger.withValues(alpha: 0.40)
                        : t.separator,
                  ),
                ),
                child: Text(
                  b.done && b.skipped
                      ? '${b.label} · ${b.label == 'Hotel' ? 'Own stay' : 'Done'} ✓'
                      : b.done
                      ? '${b.label} ✓'
                      : b.skipped
                      ? '${b.label} · ${b.label == 'Hotel' ? 'Own stay' : 'Skipped'}'
                      : b.label,
                  style: AscentTextStyles.meta.copyWith(
                    color: b.done
                        ? t.success
                        : b.label.contains('missing')
                        ? t.danger
                        : t.labelSecondary,
                    fontSize: 11.4,
                    fontWeight: b.done || b.label.contains('missing')
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        // Next ticket / urgent action banner (shows true upcoming leg + Copy PNR).
        InkWell(
          key: const ValueKey('home_travel_next_action'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => hasMissingPdf
              ? context.open(resume.route)
              : nextLeg != null && !isQuickOuting
              ? context.open('/travel/booking?id=${nextLeg.id}')
              : context.open(resume.route),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bannerFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: bannerInk.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                Icon(
                  hasMissingPdf
                      ? AppIcons.filePdf
                      : nextLeg != null && !isQuickOuting
                      ? AppIcons.ticket
                      : resume.isComplete
                      ? AppIcons.checkCircle
                      : AppIcons.arrowForward,
                  size: 18,
                  color: bannerInk,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasMissingPdf
                            ? resume.nextTitle
                            : nextLeg != null && !isQuickOuting
                            ? nextLeg.headline
                            : resume.isComplete
                            ? (isQuickOuting
                                  ? 'Local outing active'
                                  : 'Everything is saved & offline ready')
                            : 'Next · ${resume.nextTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.body.copyWith(
                          color: bannerInk,
                          fontSize: 13.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        hasMissingPdf
                            ? 'Tap to re-attach so it opens offline'
                            : nextLeg != null && !isQuickOuting
                            ? [
                                timeFmt.format(nextLeg.row.startAt),
                                if (nextPnr.isNotEmpty) 'PNR $nextPnr',
                              ].join(' · ')
                            : resume.isComplete
                            ? (isQuickOuting
                                  ? 'Log stops, rides & bills as you go'
                                  : 'Tap to open trip or plan days')
                            : '${resume.doneCount} of ${resume.totalCount} ready · tap to continue',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: bannerInk.withValues(alpha: 0.85),
                          fontSize: 11.8,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!hasMissingPdf && nextPnr.isNotEmpty && !isQuickOuting) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: nextPnr));
                      AscentHaptics.lightImpact();
                      AscentSnackBar.show(
                        context,
                        message: 'PNR copied: $nextPnr',
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Icon(AppIcons.copy, size: 15, color: bannerInk),
                    ),
                  ),
                ] else
                  Text(
                    hasMissingPdf
                        ? 'Attach ›'
                        : resume.isComplete
                        ? 'Open ›'
                        : 'Go ›',
                    style: AscentTextStyles.meta.copyWith(
                      color: bannerInk,
                      fontSize: 12.6,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Spend + Bills + PDFs row with Ascent's compact standard Add bill button.
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: dark
              ? homeDarkGlassWellDecoration(context, radius: 14)
              : BoxDecoration(
                  color: t.recessed.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.separator),
                ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.total > 0
                          ? formatTripMoney(
                              trip.total,
                              currencyCode: itinerary.currencyCode,
                            )
                          : 'No bills yet',
                      key: const ValueKey('home_trip_spent'),
                      style:
                          AscentTextStyles.tabular(
                            AscentTextStyles.cardTitle,
                          ).copyWith(
                            color: t.label,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      [
                        '$billCount ${billCount == 1 ? 'bill' : 'bills'}',
                        '$pdfCount ${pdfCount == 1 ? 'PDF' : 'PDFs'} offline',
                        if (docCount > 0)
                          '$docCount ${docCount == 1 ? 'doc' : 'docs'}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 11.8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AscentSmallButton.filled(
                key: const ValueKey('home_travel_bill'),
                label: 'Add bill',
                glyph: AscentGlyph.plus,
                onPressed: () => showBillSheet(context, tripId: trip.id),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Context-aware quick-nav bar (includes Plan / Stops directly on Home!).
        Row(
          children: isQuickOuting
              ? [
                  _CardTileButton(
                    icon: AppIcons.mapPin,
                    label: 'Stops',
                    onTap: () => context.open('/travel/plan?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.receiptLong,
                    label: 'Spend',
                    onTap: () => context.open('/travel/bills?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.checklist,
                    label: pending.beforeCount > 0
                        ? 'List (${pending.beforeCount})'
                        : 'List',
                    onTap: () =>
                        context.open('/travel/checklist?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.arrowForward,
                    label: 'Open',
                    onTap: () => context.open('/travel/trip?id=${trip.id}'),
                  ),
                ]
              : [
                  _CardTileButton(
                    icon: AppIcons.ticket,
                    label: nextLeg != null ? 'Ticket' : 'Bookings',
                    onTap: () => nextLeg != null
                        ? context.open('/travel/booking?id=${nextLeg.id}')
                        : context.open('/travel/bookings?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.mapPin,
                    label: 'Plan',
                    onTap: () => context.open('/travel/plan?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.badge,
                    label: 'IDs',
                    onTap: () => context.open('/travel/docs?id=${trip.id}'),
                  ),
                  const SizedBox(width: 7),
                  _CardTileButton(
                    icon: AppIcons.checklist,
                    label: pending.beforeCount > 0
                        ? 'List (${pending.beforeCount})'
                        : 'List',
                    onTap: () =>
                        context.open('/travel/checklist?id=${trip.id}'),
                  ),
                ],
        ),
      ],
    );
  }
}

class _CardTileButton extends StatelessWidget {
  const _CardTileButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: dark
              ? homeDarkGlassWellDecoration(context, radius: 12)
              : BoxDecoration(
                  color: t.recessed.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.separator),
                ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17.5, color: t.action),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: t.label,
                  fontSize: 11.6,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Thalassa · last night — Add the bill?" with one-tap answers.
class _Prompt extends ConsumerWidget {
  const _Prompt({super.key, required this.prompt});
  final VisitPrompt prompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.glass;
    final v = prompt.visit;
    final ask = !prompt.hasBill
        ? (v.kind == 'food' ? 'Add the bill?' : 'Any bill to add?')
        : 'Add photos from here?';
    return Container(
      padding: const EdgeInsets.all(AppSpace.s12),
      decoration: g.isDark
          ? homeDarkGlassWellDecoration(context, radius: 18)
          : BoxDecoration(
              color: g.recessed,
              borderRadius: BorderRadius.circular(18),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => showVisitSheet(context, v.id),
            child: Row(
              children: [
                VisitTile(kind: v.kind),
                const SizedBox(width: AppSpace.s8),
                Expanded(
                  child: Text(
                    '${v.name} · ${humanWhen(v.at)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.listRowTitle.copyWith(color: g.ink),
                  ),
                ),
                const RowChevron(),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            ask,
            style: AscentTextStyles.caption.copyWith(color: g.inkSecondary),
          ),
          const SizedBox(height: AppSpace.s8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (!prompt.hasBill)
                AscentSmallButton.filled(
                  key: const ValueKey('prompt_bill'),
                  label: 'Add bill',
                  onPressed: () => showBillSheet(
                    context,
                    tripId: v.tripId,
                    visitId: v.id,
                    title: v.name,
                  ),
                ),
              if (prompt.photos == 0)
                AscentSmallButton(
                  key: const ValueKey('prompt_photos'),
                  label: 'Photos',
                  onPressed: () => addVisitPhotos(context, ref, v.id),
                ),
              AscentSmallButton.ghost(
                key: const ValueKey('prompt_skip'),
                label: 'Skip',
                onPressed: () {
                  AscentHaptics.selectionClick();
                  ref.read(travelServiceProvider).settleVisit(v.id);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Home's 1-tap Travel starter: crisp caption + inline destination input
/// ("Delhi") that opens the guided planner directly.
class _QuickTripStarter extends StatefulWidget {
  const _QuickTripStarter();

  @override
  State<_QuickTripStarter> createState() => _QuickTripStarterState();
}

class _QuickTripStarterState extends State<_QuickTripStarter> {
  final _dest = TextEditingController();

  @override
  void dispose() {
    _dest.dispose();
    super.dispose();
  }

  void _go() {
    final q = _dest.text.trim();
    AscentHaptics.selectionClick();
    FocusScope.of(context).unfocus();
    context.open(
      q.isEmpty ? '/travel/new' : '/travel/new?city=${Uri.encodeComponent(q)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      key: const ValueKey('home_travel_empty'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Where are you heading next?',
          style: AscentTextStyles.label.copyWith(color: t.label),
        ),
        const SizedBox(height: 3),
        Text(
          'Type a city and Ascent guides your tickets, days & smart checklist.',
          style: AscentTextStyles.meta.copyWith(
            color: t.labelSecondary,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          decoration: BoxDecoration(
            color: t.recessed.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('home_travel_input'),
                  controller: _dest,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _go(),
                  style: AscentTextStyles.row.copyWith(color: t.label),
                  decoration: InputDecoration(
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: 'e.g. Delhi, Goa, Jaipur',
                    hintStyle: AscentTextStyles.row.copyWith(
                      color: t.labelTertiary,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AscentButton.primary(
                key: const ValueKey('home_travel_plan'),
                label: 'Plan ›',
                compact: true,
                onPressed: _go,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
