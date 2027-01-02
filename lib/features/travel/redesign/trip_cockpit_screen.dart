import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/notifications/travel_checklist_alerts.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../../core/travel/trip_checks.dart';
import '../../../core/travel/trip_follow.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_transit_watcher.dart';
import '../../../core/utils/uuid.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/motion/ascent_motion.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../../shared/widgets/ascent_switch.dart';
import '../../../shared/widgets/skeleton_shimmer.dart';
import 'itinerary_sheets.dart';
import 'travel_chrome.dart';
import 'travel_v4_widgets.dart';

/// Pure Apple-white Trip Cockpit (`/travel/trip?id=`):
/// - Harbor Navy boarding-pass hero with live route arc & explicit `Start trip` gate.
/// - Smart "Next up" action banner eliminating dead space.
/// - 2×3 Bento module grid with live mini progress bars (1 tap → 1 unique room).
/// - Clickable `Arrive → Stay → Depart` journey rail at bottom.
class TripCockpitScreen extends ConsumerStatefulWidget {
  const TripCockpitScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<TripCockpitScreen> createState() => _TripCockpitScreenState();
}

class _TripCockpitScreenState extends ConsumerState<TripCockpitScreen> {
  bool _watchChoice = true;
  bool _checkedHops = false;
  String? _viewingCityId;

  Future<void> _addCityChapter(String tripId) async {
    final ctrl = TextEditingController();
    var needsStay = true;
    String? errorText;
    final existing = ref
        .read(tripItineraryProvider(tripId))
        .cityChapters
        .map((c) => c.city)
        .toList();
    final chapter = await showAscentFrostedDialog<TripCityChapter>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AscentDialog(
          title: 'Add city / stop',
          contentWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                labelText: 'City name',
                hintText: 'e.g. Jaipur, Bengaluru, Kochi',
                onChanged: (_) {
                  if (errorText != null) setLocal(() => errorText = null);
                },
              ),
              if (errorText != null) ...[
                const SizedBox(height: 6),
                Text(
                  errorText!,
                  style: AscentTextStyles.meta.copyWith(
                    color: ctx.tokens.danger,
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.s12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Needs hotel / stay',
                          style: AscentTextStyles.meta.copyWith(
                            color: ctx.tokens.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Turn off for 1-day or host visits.',
                          style: AscentTextStyles.meta.copyWith(
                            color: ctx.tokens.labelSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AscentSwitch(
                    value: needsStay,
                    onChanged: (v) => setLocal(() => needsStay = v),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            AscentButton.outlined(
              label: 'Cancel',
              compact: true,
              onPressed: () => Navigator.pop(ctx),
            ),
            AscentButton.primary(
              label: 'Add city',
              compact: true,
              onPressed: () {
                final c = ctrl.text.trim();
                final err =
                    validatePlaceName(c, field: 'City name') ??
                    validateUniqueName(c, existing, field: 'City');
                if (err != null) {
                  setLocal(() => errorText = err);
                  return;
                }
                Navigator.pop(
                  ctx,
                  TripCityChapter(
                    id: newUuid(),
                    city: c,
                    needsStay: needsStay,
                    status: TripCityStatus.upcoming,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (chapter == null || !mounted) return;
    await ref
        .read(tripItineraryProvider(tripId).notifier)
        .addCityChapter(chapter);
    setState(() => _viewingCityId = chapter.id);
  }

  Future<void> _finishCityAndAdvance(
    String tripId,
    TripCityChapter chapter,
    TripItinerary it,
  ) async {
    final openInCity = it.prepItems
        .where((p) => p.cityId == chapter.id && !p.done)
        .length;
    final carry = await AscentDialog.confirm(
      context: context,
      title: 'Finish "${chapter.city}"?',
      content: openInCity > 0
          ? '"${chapter.city}" will be saved & locked as a read-only record. Carry $openInCity open checklist item${openInCity == 1 ? '' : 's'} to the next city?'
          : '"${chapter.city}" will be saved & locked as a read-only record, and the next city will become active.',
      confirmLabel: openInCity > 0 ? 'Finish & carry' : 'Finish city',
      cancelLabel: 'Cancel',
    );
    if (carry != true || !mounted) return;
    final nextCity = await ref
        .read(tripItineraryProvider(tripId).notifier)
        .completeCityAndAdvance(chapter.id, carryOpenItems: openInCity > 0);
    if (!mounted) return;
    AscentHaptics.mediumImpact();
    setState(() => _viewingCityId = nextCity?.id ?? chapter.id);
    AscentSnackBar.show(
      context,
      message: nextCity != null
          ? '${chapter.city} saved & locked · now in ${nextCity.city}.'
          : '${chapter.city} saved & locked as completed.',
    );
  }

  Future<void> _unlockCity(String tripId, TripCityChapter chapter) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Unlock "${chapter.city}"?',
      content:
          'Re-opens this completed city chapter so you can make corrections.',
      confirmLabel: 'Unlock to edit',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(tripId).notifier)
        .unlockCityChapter(chapter.id);
    if (mounted) {
      AscentHaptics.selectionClick();
      setState(() => _viewingCityId = chapter.id);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scanLiveHops());
  }

  Future<void> _scanLiveHops() async {
    if (_checkedHops || !mounted) return;
    _checkedHops = true;
    final it = ref.read(tripItineraryProvider(widget.id));
    if (it.startedAt == null || !it.watchEnabled) return;
    final path = ref.read(tripPathProvider(widget.id)).value ?? const [];
    final seen = {for (final p in it.transitPrompts) p.id};
    final hop = detectTransitHop(path, seenIds: seen);
    if (hop != null && mounted) {
      await ref
          .read(tripItineraryProvider(widget.id).notifier)
          .upsertTransitPrompt(hop);
    }
  }

  Future<void> _startTrip(TripView trip) async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Start "${trip.trip.name}"?',
      content: _watchChoice
          ? 'Live mode & opt-in ride check-ins will turn on.'
          : 'Your trip will switch to Live mode now.',
      confirmLabel: 'Start trip',
    );
    if (ok != true || !mounted) return;
    await ref
        .read(tripItineraryProvider(trip.id).notifier)
        .startTrip(watchEnabled: _watchChoice);
    if (_watchChoice && mounted) {
      await ref.read(tripFollowProvider.notifier).start(trip.id);
    }
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
    if (!mounted) return;
    AscentHaptics.mediumImpact();
    AscentSnackBar.show(
      context,
      message: _watchChoice
          ? 'Trip started · Live cab & metro check-ins on.'
          : 'Trip started. Have a safe journey!',
    );
  }

  Future<void> _openMore(TripView trip, TripItinerary it) async {
    final following = ref.read(tripFollowProvider).tripId == trip.id;
    final action = await showAscentActionMenu<String>(
      context: context,
      title: trip.trip.name,
      actions: [
        if (following)
          const AscentAction('stop', 'Stop live watch', AppIcons.stop),
        if (!trip.ended && it.startedAt != null)
          const AscentAction('end', 'End trip', AppIcons.flag),
        const AscentAction('recap', 'Trip recap & share', AppIcons.star),
        const AscentAction(
          'delete',
          'Delete trip',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    final db = ref.read(databaseProvider);
    switch (action) {
      case 'stop':
        await ref.read(tripFollowProvider.notifier).stop();
        await ref
            .read(tripItineraryProvider(trip.id).notifier)
            .setWatchEnabled(false);
      case 'end':
        final endOk = await AscentDialog.confirm(
          context: context,
          title: 'End "${trip.trip.name}"?',
          content:
              'Live tracking will stop and your trip recap will be ready to view & share.',
          confirmLabel: 'End trip',
        );
        if (endOk != true || !mounted) return;
        await ref.read(travelServiceProvider).endTrip(trip.id);
        TravelChecklistAlerts.syncSoon(db);
        if (mounted) context.open('/travel/recap?id=${trip.id}');
      case 'recap':
        context.open('/travel/recap?id=${trip.id}');
      case 'delete':
        final delOk = await AscentDialog.confirm(
          context: context,
          title: 'Delete "${trip.trip.name}"?',
          content:
              'Removes this trip, its bookings, and checklists. You can undo right after.',
          confirmLabel: 'Delete trip',
          isDestructive: true,
        );
        if (delOk != true || !mounted) return;
        AscentHaptics.mediumImpact();
        final checks = ref.read(tripCheckServiceProvider);
        final itStore = ref.read(tripItineraryStoreProvider);
        final savedIt = itStore.read(trip.id);
        if (following) await ref.read(tripFollowProvider.notifier).stop();
        final at = await ref.read(travelServiceProvider).deleteTrip(trip.id);
        await itStore.delete(trip.id);
        ref.invalidate(tripItineraryProvider(trip.id));
        TravelChecklistAlerts.syncSoon(db);
        if (!mounted) return;
        AscentSnackBar.undo(
          context,
          message: 'Trip deleted.',
          onUndo: () async {
            await checks.restoreTrip(trip.id, at);
            await itStore.save(savedIt);
            ref.invalidate(tripItineraryProvider(trip.id));
            TravelChecklistAlerts.syncSoon(db);
          },
        );
        context.go('/travel');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final tripAsync = ref.watch(tripProvider(widget.id));
    final trip = tripAsync.value;
    if (trip == null) {
      return TravelPageShell(
        title: 'Trip',
        onBack: () => context.go('/travel'),
        body: tripAsync.isLoading
            ? const ListSkeleton()
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Trip not found',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                    const SizedBox(height: AppSpace.s12),
                    AscentButton.primary(
                      label: 'Back to Travel',
                      onPressed: () => context.go('/travel'),
                    ),
                  ],
                ),
              ),
      );
    }

    final it = ref.watch(tripItineraryProvider(trip.id));
    final bookings = ref.watch(tripBookingsProvider(trip.id)).value ?? const [];
    final doses = ref.watch(tripDosesProvider(trip.id)).value ?? (0, 0);
    final split = splitTripBookings(bookings);
    final now = DateTime.now();
    final dates = tripDisplayDates(trip, bookings);
    final summary = computeTripPendingSummary(
      trip: trip,
      it: it,
      bookings: bookings,
      now: now,
    );
    final live = isTripExplicitlyLive(trip, it);
    final stage = resolveTripStage(
      startDay: trip.trip.startDay,
      endDay: trip.trip.endDay,
      startedAt: it.startedAt,
      endedAt: trip.trip.endedAt,
      now: now,
    );
    final spent = trip.expenses
        .where((e) => e.kind != 'settlement')
        .fold<double>(0, (s, e) => s + e.amount);
    final budget = trip.trip.budget;
    final dest = it.stops.isNotEmpty ? it.stops.first : trip.trip.name;
    final fromLabel = it.startCity.trim().isEmpty
        ? 'Home'
        : it.startCity.trim();
    final toLabel = it.onwardCity.trim().isNotEmpty
        ? it.onwardCity.trim()
        : dest;

    final startReady = !trip.ended && !live && stage.shouldPromptStart;
    final statusBadge = trip.ended
        ? 'Past'
        : live
        ? 'Live'
        : startReady
        ? 'Ready to start'
        : (tripWhenShort(trip, now) ?? 'Planned');
    final pendingPrompt = it.pendingTransitPrompts.firstOrNull;
    final firstPending = summary.items.firstOrNull;

    final stayDone =
        split.stays.isNotEmpty ||
        it.skippedStays.contains('own') ||
        it.skippedSteps.contains('stay');
    final isQuickOuting =
        it.skippedSteps.contains('arrive') &&
        it.skippedSteps.contains('stay') &&
        it.skippedSteps.contains('depart');
    final readiness = computeTripReadiness(
      summary: summary,
      doses: doses,
      hasCareDoses: doses.$2 > 0,
    );
    final journey = computeLiveJourneyStatus(
      trip: trip,
      it: it,
      bookings: bookings,
      now: now,
    );

    return TravelPageShell(
      eyebrow: isQuickOuting
          ? (live ? 'Local outing · Live' : 'Local outing')
          : 'Trip overview',
      title: trip.trip.name,
      scrollable: true,
      onBack: () => Navigator.of(context).canPop()
          ? context.pop()
          : context.go('/travel'),
      trailing: [
        Builder(
          builder: (ctx) {
            final upcoming = tripsInPlayCore(
              ref.watch(tripsProvider).value ?? const [],
              now,
            );
            if (upcoming.length < 2) return const SizedBox.shrink();
            return IconButton(
              key: const ValueKey('cockpit_switch_trip_btn'),
              tooltip: 'Switch trip',
              onPressed: () async {
                final picked = await showAscentActionMenu<String>(
                  context: ctx,
                  title: 'Switch trip',
                  actions: [
                    for (final tv in upcoming)
                      AscentAction(
                        tv.id,
                        tv.trip.name,
                        tv.id == trip.id
                            ? AppIcons.check
                            : AppIcons.flightTakeoff,
                      ),
                  ],
                );
                if (picked != null && picked != trip.id && ctx.mounted) {
                  ctx.open('/travel/trip?id=$picked');
                }
              },
              icon: Icon(AppIcons.swapHoriz, color: t.label),
              style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
            );
          },
        ),
        IconButton(
          key: const ValueKey('cockpit_quick_ids_btn'),
          tooltip: 'IDs & Docs',
          onPressed: () {
            AscentHaptics.selectionClick();
            context.open('/travel/docs?id=${trip.id}');
          },
          icon: Icon(AppIcons.badge, color: t.label),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
        IconButton(
          tooltip: 'Edit trip',
          onPressed: () {
            AscentHaptics.selectionClick();
            context.open('/travel/new?id=${trip.id}&step=summary');
          },
          icon: Icon(AppIcons.edit, color: t.label),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
        IconButton(
          tooltip: 'More',
          onPressed: () => _openMore(trip, it),
          icon: Icon(AppIcons.moreHoriz, color: t.label),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),

          // ── Multi-City Chapter Rail (Active → Done/Locked → Upcoming) ────
          if (it.cityChapters.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  for (final ch in it.cityChapters) ...[
                    TravelQuickChip(
                      label: ch.city,
                      icon: ch.isDone
                          ? AppIcons.lock
                          : ch.isActive
                          ? AppIcons.myLocation
                          : AppIcons.mapPin,
                      selected:
                          (_viewingCityId ?? it.activeCityChapter?.id) == ch.id,
                      onTap: () => setState(() => _viewingCityId = ch.id),
                    ),
                    const SizedBox(width: 6),
                  ],
                  TravelQuickChip(
                    label: '+ City',
                    onTap: () => _addCityChapter(trip.id),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s10),
          ],

          // Locked Done-City Snapshot Banner (prevents accidental edits!).
          Builder(
            builder: (_) {
              final selected = it.cityChapters
                  .where(
                    (c) => c.id == (_viewingCityId ?? it.activeCityChapter?.id),
                  )
                  .firstOrNull;
              if (selected == null) return const SizedBox.shrink();
              if (selected.isReadOnly) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.s10),
                  child: TravelWhiteCard(
                    tinted: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s12,
                      vertical: AppSpace.s10,
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.lock, size: 16, color: t.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${selected.city} saved & fixed · read-only snapshot',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _unlockCity(trip.id, selected),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(44, 34),
                          ),
                          child: Text(
                            'Unlock',
                            style: AscentTextStyles.meta.copyWith(
                              color: t.action,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              if (it.cityChapters.length > 1 && !selected.isDone) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.s10),
                  child: TravelWhiteCard(
                    borderColor: t.action.withValues(alpha: 0.3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s12,
                      vertical: AppSpace.s8,
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.myLocation, size: 16, color: t.action),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'In ${selected.city}${selected.needsStay ? '' : ' · day trip'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        AscentButton.tonal(
                          label: 'Finish city',
                          compact: true,
                          onPressed: () =>
                              _finishCityAndAdvance(trip.id, selected, it),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),

          // ── Architectural Harbor Navy Boarding-Pass Hero ─────────────────
          AscentEntrance(
            index: 0,
            child: TravelHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppSpace.s6,
                    runSpacing: AppSpace.s4,
                    children: [
                      TravelHeroPill(
                        label: it.purpose.label,
                        icon: tripPurposeIcon(it.purpose),
                      ),
                      TravelHeroPill(
                        label: it.isInternational
                            ? 'International'
                            : 'Domestic',
                      ),
                      TravelHeroPill(label: statusBadge, live: live),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              trip.trip.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.greeting.copyWith(
                                color: tr.heroInk,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                dates.primary,
                                if (dates.transitNote != null)
                                  dates.transitNote!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: tr.heroMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      TripReadinessRing(
                        ratio: readiness.ratio,
                        size: 52,
                        strokeWidth: 4.5,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s16),
                  TravelRouteArc(
                    fromLabel: fromLabel,
                    fromCode: (split.arrive?.row.fromPlace?.trim().length == 3)
                        ? split.arrive!.row.fromPlace!.trim().toUpperCase()
                        : TravelRouteArc.deriveCode(fromLabel),
                    toLabel: toLabel,
                    toCode: (split.arrive?.row.toPlace?.trim().length == 3)
                        ? split.arrive!.row.toPlace!.trim().toUpperCase()
                        : null,
                    progress:
                        journey?.progress ??
                        (live
                            ? 0.56
                            : trip.ended
                            ? 1.0
                            : 0.34),
                    live: journey?.isLive ?? live,
                  ),
                  if (journey != null) ...[
                    const SizedBox(height: AppSpace.s12),
                    LiveJourneyStrip(status: journey),
                  ],
                  const SizedBox(height: AppSpace.s14),
                  const TravelTicketDivider(),
                  const SizedBox(height: AppSpace.s8),

                  // Inline live stage bar right inside the boarding pass.
                  if (live)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              AppIcons.myLocation,
                              size: 16,
                              color: tr.heroInk,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                pendingPrompt?.title ?? 'Live ride check-ins',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: tr.heroInk,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            AscentSwitch(
                              value: it.watchEnabled,
                              onChanged: (v) async {
                                await ref
                                    .read(
                                      tripItineraryProvider(trip.id).notifier,
                                    )
                                    .setWatchEnabled(v);
                                if (v) {
                                  await ref
                                      .read(tripFollowProvider.notifier)
                                      .start(trip.id);
                                } else {
                                  await ref
                                      .read(tripFollowProvider.notifier)
                                      .stop();
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.s8),
                        Row(
                          children: [
                            Expanded(
                              child: _HeroActionButton(
                                key: const ValueKey('cockpit_im_here'),
                                label: "I'm here",
                                filled: true,
                                onTap: () => showLogCurrentPlaceSheet(
                                  context,
                                  ref,
                                  tripId: trip.id,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.s8),
                            Expanded(
                              child: _HeroActionButton(
                                label: pendingPrompt != null
                                    ? 'Log ride'
                                    : 'Add bill',
                                filled: false,
                                onTap: () => context.open(
                                  pendingPrompt != null
                                      ? '/travel/scan?id=${trip.id}&kind=${pendingPrompt.kind.name}'
                                      : '/travel/bills?id=${trip.id}',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  else if (startReady)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Opt-in ride check-ins',
                                style: AscentTextStyles.meta.copyWith(
                                  color: tr.heroInk,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            AscentSwitch(
                              value: _watchChoice,
                              onChanged: (v) =>
                                  setState(() => _watchChoice = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.s6),
                        _HeroActionButton(
                          label: 'Start trip',
                          filled: true,
                          onTap: () => _startTrip(trip),
                        ),
                      ],
                    )
                  else if (trip.ended)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Trip completed · ready to recap',
                            style: AscentTextStyles.meta.copyWith(
                              color: tr.heroMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _HeroActionButton(
                          label: 'Recap',
                          filled: true,
                          onTap: () =>
                              context.open('/travel/recap?id=${trip.id}'),
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tripWhenShort(trip, now) ?? 'Planned',
                                style: AscentTextStyles.label.copyWith(
                                  color: tr.heroInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                summary.allClear
                                    ? 'All essentials ready'
                                    : summary.shortLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: tr.heroMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpace.s10),
                        _HeroActionButton(
                          label: 'Start',
                          filled: true,
                          onTap: () => _startTrip(trip),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: AppSpace.s12),

          // ── 1-Tap Urgency Quick Bar (Ticket · Spend · Bookings · IDs) ────
          Builder(
            builder: (_) {
              final nextBooking = bookings
                  .where((b) => !b.cancelled && b.kind.moves)
                  .firstOrNull;
              final spentText = spent > 0
                  ? '₹${spent.round()}'
                  : (budget != null && budget > 0
                        ? '₹0/${budget.round()}'
                        : '₹0');
              return Row(
                children: [
                  Expanded(
                    child: _UrgencyTile(
                      key: const ValueKey('cockpit_urgent_ticket'),
                      icon: AppIcons.ticket,
                      label: 'Ticket',
                      meta: nextBooking != null ? 'Open' : 'Add',
                      onTap: () => nextBooking != null
                          ? context.open('/travel/booking?id=${nextBooking.id}')
                          : context.open('/travel/bookings?id=${trip.id}'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  Expanded(
                    child: _UrgencyTile(
                      key: const ValueKey('cockpit_urgent_spend'),
                      icon: AppIcons.receiptLong,
                      label: 'Spend',
                      meta: spentText,
                      onTap: () => context.open('/travel/bills?id=${trip.id}'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  Expanded(
                    child: _UrgencyTile(
                      key: const ValueKey('cockpit_urgent_plan'),
                      icon: AppIcons.mapPin,
                      label: isQuickOuting ? 'Stops' : 'Plan',
                      meta: '${it.events.length}',
                      onTap: () => context.open('/travel/plan?id=${trip.id}'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s8),
                  Expanded(
                    child: _UrgencyTile(
                      key: const ValueKey('cockpit_urgent_ids'),
                      icon: AppIcons.badge,
                      label: 'IDs',
                      meta: '${summary.docsReady}/${summary.docsTotal}',
                      onTap: () => context.open('/travel/docs?id=${trip.id}'),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpace.s12),

          // ── Structured Journey Ledger (actual tickets, PNR, stay/host ✓) ──
          if (!isQuickOuting) ...[
            TravelWhiteCard(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
              child: Column(
                children: [
                  _LedgerRow(
                    label: 'ARRIVE',
                    icon: AppIcons.train,
                    title: split.arrive?.row.title ?? 'Add arrival ticket',
                    subtitle: split.arrive != null
                        ? [
                            if ((split.arrive!.row.ref ?? '').isNotEmpty)
                              'PNR ${split.arrive!.row.ref}',
                            if (split.arrive!.files.isNotEmpty) 'PDF ✓',
                          ].join(' · ')
                        : 'Train, flight, or bus',
                    done: split.arrive != null,
                    onTap: () => split.arrive != null
                        ? context.open('/travel/booking?id=${split.arrive!.id}')
                        : context.open('/travel/new?id=${trip.id}&step=arrive'),
                  ),
                  Divider(height: 1, color: tr.line),
                  _LedgerRow(
                    label: 'STAY',
                    icon: AppIcons.hotel,
                    title: split.stays.isNotEmpty
                        ? split.stays.first.row.title
                        : stayDone
                        ? 'Staying with host / own stay'
                        : 'Where are you staying?',
                    subtitle: split.stays.isNotEmpty
                        ? (split.stays.first.files.isNotEmpty
                              ? 'Hotel saved · PDF ✓'
                              : 'Hotel saved')
                        : stayDone
                        ? 'No hotel PDF needed'
                        : 'Hotel or mark self-host',
                    done: stayDone,
                    onTap: () => split.stays.isNotEmpty
                        ? context.open(
                            '/travel/booking?id=${split.stays.first.id}',
                          )
                        : context.open('/travel/new?id=${trip.id}&step=stay'),
                  ),
                  Divider(height: 1, color: tr.line),
                  _LedgerRow(
                    label: 'RETURN',
                    icon: AppIcons.flightTakeoff,
                    title: split.depart?.row.title ?? 'Add return / onward',
                    subtitle: split.depart != null
                        ? [
                            if ((split.depart!.row.ref ?? '').isNotEmpty)
                              'PNR ${split.depart!.row.ref}',
                            if (split.depart!.files.isNotEmpty) 'PDF ✓',
                          ].join(' · ')
                        : 'Optional return leg',
                    done: split.depart != null,
                    onTap: () => split.depart != null
                        ? context.open('/travel/booking?id=${split.depart!.id}')
                        : context.open('/travel/new?id=${trip.id}&step=depart'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s12),
          ],

          // ── Smart "Next up" interactive action banner (zero dead gap!) ──
          if (!trip.ended && firstPending != null) ...[
            TravelWhiteCard(
              tinted: true,
              borderColor: t.warning.withValues(alpha: 0.45),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s14,
                vertical: AppSpace.s12,
              ),
              onTap: () => context.open(firstPending.route),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: t.warning.withValues(alpha: 0.16),
                      borderRadius: AppGeometry.roundedr10,
                    ),
                    child: Icon(AppIcons.bolt, size: 18, color: t.warning),
                  ),
                  const SizedBox(width: AppSpace.s10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NEXT UP · ${summary.totalPending} LEFT',
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: t.warning,
                            letterSpacing: 0.9,
                          ),
                        ),
                        Text(
                          firstPending.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TravelTag(label: 'Fix', tone: TravelTagTone.warning),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s14),
          ],

          // ── Asymmetric Editorial Bento Workspace ─────────────────────────
          const TravelSectionLabel(label: 'Workspace'),
          const SizedBox(height: AppSpace.s8),
          // Featured full-width Bookings & Journey rail card.
          AscentEntrance(
            index: 1,
            child: TravelWhiteCard(
              padding: const EdgeInsets.all(AppSpace.s14),
              onTap: () => context.open('/travel/bookings?id=${trip.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: t.actionTint,
                          borderRadius: AppGeometry.roundedr12,
                        ),
                        child: Icon(AppIcons.ticket, size: 19, color: t.action),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bookings & PDFs',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.label.copyWith(
                                color: t.label,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${summary.bookingsDone}/${summary.bookingsTotal} sorted · tap to manage',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: t.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        AppIcons.chevronRight,
                        size: 18,
                        color: t.labelTertiary,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s12),
                  TravelMiniProgress(
                    value: summary.bookingsTotal == 0
                        ? 1
                        : summary.bookingsDone / summary.bookingsTotal,
                    color:
                        summary.bookingsTotal > 0 &&
                            summary.bookingsDone >= summary.bookingsTotal
                        ? t.success
                        : t.action,
                    height: 5,
                  ),
                  const SizedBox(height: AppSpace.s10),
                  // Interactive Arrive → Stay → Depart inline pills.
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s6,
                      vertical: AppSpace.s4,
                    ),
                    decoration: BoxDecoration(
                      color: tr.wash,
                      borderRadius: AppGeometry.roundedr12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _JourneyNode(
                            label: 'Arrive',
                            done: split.arrive != null,
                            onTap: () => split.arrive != null
                                ? context.open(
                                    '/travel/booking?id=${split.arrive!.id}',
                                  )
                                : context.open(
                                    '/travel/new?id=${trip.id}&step=arrive',
                                  ),
                          ),
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 14,
                          color: t.labelTertiary,
                        ),
                        Expanded(
                          child: _JourneyNode(
                            label: 'Stay',
                            done: stayDone,
                            onTap: () => split.stays.isNotEmpty
                                ? context.open(
                                    '/travel/booking?id=${split.stays.first.id}',
                                  )
                                : context.open(
                                    '/travel/new?id=${trip.id}&step=stay',
                                  ),
                          ),
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 14,
                          color: t.labelTertiary,
                        ),
                        Expanded(
                          child: _JourneyNode(
                            label: it.onwardCity.trim().isNotEmpty
                                ? 'Onward'
                                : 'Depart',
                            done: split.depart != null,
                            onTap: () => split.depart != null
                                ? context.open(
                                    '/travel/booking?id=${split.depart!.id}',
                                  )
                                : context.open(
                                    '/travel/new?id=${trip.id}&step=depart',
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s10),
          AscentEntrance(
            index: 2,
            child: Row(
              children: [
                Expanded(
                  child: _CockpitTile(
                    icon: AppIcons.shield,
                    title: 'Documents',
                    meta: '${summary.docsReady}/${summary.docsTotal} safe',
                    progress: summary.docsTotal == 0
                        ? 1
                        : summary.docsReady / summary.docsTotal,
                    locked: true,
                    onTap: () => context.open('/travel/docs?id=${trip.id}'),
                  ),
                ),
                const SizedBox(width: AppSpace.s10),
                Expanded(
                  child: _CockpitTile(
                    icon: AppIcons.checklist,
                    title: 'Checklists',
                    meta: () {
                      final openCount =
                          it.prepItems.where((p) => !p.done).length +
                          summary.items
                              .where((x) => !x.isPrep && !x.isPack)
                              .length;
                      final lists = it.customLists.length + 2;
                      return openCount > 0
                          ? '$openCount missing · $lists lists'
                          : 'All clear · $lists lists';
                    }(),
                    highlight: summary.beforeCount > 0,
                    onTap: () =>
                        context.open('/travel/checklist?id=${trip.id}'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s10),
          AscentEntrance(
            index: 3,
            child: Row(
              children: [
                Expanded(
                  child: _CockpitTile(
                    icon: tripPurposeIcon(it.purpose),
                    title: 'Plan & Local',
                    meta: it.events.isEmpty
                        ? 'Rides & stops'
                        : live
                        ? '${it.events.where((e) => e.isGpsLog).length} visited · ${it.events.where((e) => !e.isGpsLog).length} plan'
                        : '${it.events.length} scheduled',
                    accentColor: t.think,
                    onTap: () => context.open('/travel/plan?id=${trip.id}'),
                  ),
                ),
                const SizedBox(width: AppSpace.s10),
                Expanded(
                  child: _CockpitTile(
                    icon: AppIcons.receiptLong,
                    title: 'Bills & split',
                    meta: () {
                      final settlements = trip.settlements;
                      final spentStr = formatTripMoney(
                        spent,
                        currencyCode: it.currencyCode,
                      );
                      if (settlements.isNotEmpty) {
                        return '$spentStr · ${settlements.length} to settle';
                      }
                      if (spent > 0) {
                        return budget != null && budget > 0
                            ? '$spentStr / ${formatTripMoney(budget, currencyCode: it.currencyCode)}'
                            : spentStr;
                      }
                      return budget != null && budget > 0
                          ? 'Budget ${formatTripMoney(budget, currencyCode: it.currencyCode)}'
                          : 'Track & split';
                    }(),
                    accentColor: t.success,
                    progress: budget != null && budget > 0
                        ? (spent / budget).clamp(0.0, 1.0)
                        : null,
                    onTap: () => context.open('/travel/bills?id=${trip.id}'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s10),
          // Sleek full-width Add or book command strip.
          AscentEntrance(
            index: 4,
            child: TravelWhiteCard(
              tinted: true,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s14,
                vertical: AppSpace.s12,
              ),
              onTap: () => context.open('/travel/scan?id=${trip.id}'),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: t.action,
                      borderRadius: AppGeometry.roundedr10,
                    ),
                    child: Icon(AppIcons.add, size: 20, color: t.onAction),
                  ),
                  const SizedBox(width: AppSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add or book',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.label.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Upload PDF, SMS, QR · or open booking apps',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
                ],
              ),
            ),
          ),

          // ── 1-Tap Travel-Day Ticket Shortcut & PNR Copy ──────────────────
          if (split.arrive != null || split.depart != null) ...[
            const SizedBox(height: AppSpace.s12),
            Builder(
              builder: (_) {
                final ticket = split.arrive ?? split.depart!;
                final pnr = (ticket.row.ref ?? '').trim();
                return TravelWhiteCard(
                  tinted: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s10,
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.ticket, size: 17, color: t.action),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ticket.row.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (pnr.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        TravelQuickChip(
                          label: 'Copy PNR',
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: pnr));
                            AscentSnackBar.show(
                              context,
                              message: 'PNR copied: $pnr',
                            );
                          },
                        ),
                      ],
                      const SizedBox(width: 6),
                      TravelQuickChip(
                        label: 'Show',
                        selected: true,
                        onTap: () =>
                            context.open('/travel/booking?id=${ticket.id}'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],

          // ── Care Medicines Bridge (scheduled Ascent Care doses) ─────────
          if (!trip.ended && doses.$2 > 0) ...[
            const SizedBox(height: AppSpace.s12),
            TravelWhiteCard(
              tinted: true,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s12,
                vertical: AppSpace.s10,
              ),
              onTap: () =>
                  context.open('/travel/checklist?id=${trip.id}&tab=pack'),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: t.success.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      AppIcons.medication,
                      size: 16,
                      color: t.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      live
                          ? 'Care meds: ${doses.$1}/${doses.$2} doses logged'
                          : '${doses.$2} Care doses during trip — pack medicines',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
                ],
              ),
            ),
          ],

          // ── International Country Essentials (offline directory!) ────────
          if (it.isInternational) ...[
            Builder(
              builder: (_) {
                final info = detectCountryInfo([...it.stops, trip.trip.name]);
                if (info == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s14),
                  child: TravelWhiteCard(
                    padding: const EdgeInsets.all(AppSpace.s14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TravelSectionLabel(
                          label: '${info.country} essentials · offline',
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            TravelTag(label: info.currency),
                            TravelTag(label: 'SOS ${info.emergencyNumber}'),
                            TravelTag(label: info.timezoneNote),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          info.visaHint,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],

          const SizedBox(height: AppSpace.s24),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.label,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: () {
        AscentHaptics.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s12,
          vertical: AppSpace.s10,
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: done ? t.success.withValues(alpha: 0.14) : t.actionTint,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                done ? AppIcons.check : icon,
                size: 16,
                color: done ? t.success : t.action,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: done ? t.success : t.labelTertiary,
                      fontSize: 9.8,
                      letterSpacing: 0.8,
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: t.label,
                      fontSize: 13.8,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 17, color: t.labelTertiary),
          ],
        ),
      ),
    );
  }
}

class _UrgencyTile extends StatelessWidget {
  const _UrgencyTile({
    super.key,
    required this.icon,
    required this.label,
    required this.meta,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return TravelWhiteCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      radius: 16,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: t.action),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: t.label,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.tabular(
              AscentTextStyles.caption,
            ).copyWith(color: t.labelSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    super.key,
    required this.label,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    return Material(
      color: filled ? tr.heroInk : tr.heroPill,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () {
          AscentHaptics.lightImpact();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: filled
                ? null
                : Border.all(
                    color: tr.heroInk.withValues(alpha: 0.25),
                    width: 1,
                  ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.label.copyWith(
              color: filled ? tr.heroTop : tr.heroInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _CockpitTile extends StatelessWidget {
  const _CockpitTile({
    required this.icon,
    required this.title,
    required this.meta,
    required this.onTap,
    this.progress,
    this.accentColor,
    this.locked = false,
    this.highlight = false,
  });

  final IconData icon;
  final String title;
  final String meta;
  final VoidCallback onTap;
  final double? progress;
  final Color? accentColor;
  final bool locked;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = highlight ? t.warning : (accentColor ?? t.action);
    return TravelWhiteCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      borderColor: highlight ? t.warning.withValues(alpha: 0.45) : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: AppGeometry.roundedr10,
                ),
                child: Icon(icon, size: 18, color: tint),
              ),
              const Spacer(),
              if (locked)
                Icon(AppIcons.lock, size: 14, color: t.labelTertiary)
              else
                Icon(AppIcons.chevronRight, size: 16, color: t.labelTertiary),
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.label.copyWith(
              color: t.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(
              color: highlight ? t.warning : t.labelSecondary,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: AppSpace.s8),
            TravelMiniProgress(
              value: progress!,
              color: progress! >= 1 ? t.success : t.action,
            ),
          ],
        ],
      ),
    );
  }
}

class _JourneyNode extends StatelessWidget {
  const _JourneyNode({
    required this.label,
    required this.done,
    required this.onTap,
  });

  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: () {
        AscentHaptics.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              done ? AppIcons.checkCircle : AppIcons.radioButtonUnchecked,
              size: 16,
              color: done ? t.success : t.labelTertiary,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: done ? t.label : t.labelSecondary,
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
