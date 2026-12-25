import 'dart:math' as math;

import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/media/media_history.dart';
import '../../../core/promises/promise_meta.dart';
import '../../../core/promises/promise_providers.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_resume.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../calendar/your_days.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../medicine/medicine_today.dart';
import '../../travel/journey/trip_at_hand.dart';
import '../../travel/journey/trip_journey.dart' show tripWhen;
import '../../travel/travel_ui.dart' show tripDates;
import '../../travel/v2/trip_bookings_v2_screen.dart' show TripBookingStatus;
import '../model/home_day_provider.dart';
import '../widgets/home_weather.dart';
import 'home_header_v7.dart';

/// Home Header v9 — Merged Informative Glass Screen (25 Dec).
/// - Zero cramped box-in-box micro-tiles
/// - Big 1px-bordered Today overview card merged via crisp hairlines
/// - Rich informative Travel card (dates, crew, booking status like "Pending")
/// - Compact "Back to it" resume strip right inside the header card
/// - Quiet single inline dose pill ONLY during the real 30-min due window
class HomeGlassHeader extends ConsumerStatefulWidget {
  const HomeGlassHeader({super.key, this.fullBleed = true});
  final bool fullBleed;

  @override
  ConsumerState<HomeGlassHeader> createState() => _HomeGlassHeaderState();
}

class _HomeGlassHeaderState extends ConsumerState<HomeGlassHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _aurora = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  // Dismissed header notices for the current view; a brand-new item gets a new
  // key so it smoothly expands back into the header card.
  final Set<String> _dismissed = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _aurora.stop();
    } else if (!_aurora.isAnimating) {
      _aurora.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _aurora.dispose();
    super.dispose();
  }

  String _compactRupees(double v) {
    if (v <= 0) return '₹0';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}k';
    return '₹${v.round()}';
  }

  String _compactLiters(int ml) {
    if (ml <= 0) return '0L';
    final l = ml / 1000;
    return l == l.roundToDouble()
        ? '${l.round()}L'
        : '${l.toStringAsFixed(1)}L';
  }

  Future<void> _addWater() async {
    AscentHaptics.lightImpact();
    final dao = ref.read(waterDaoProvider);
    final id = await dao.addWater(250);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: 'Added 250 ml water',
      actionLabel: 'Undo',
      onAction: () => dao.deleteWater(id),
    );
  }

  Future<void> _takeDueDoses(List<MedicineLog> due) async {
    if (due.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    final ids = [for (final l in due) l.id];
    await service.setDoses(ids, true);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: ids.length == 1
          ? 'Dose marked taken'
          : '${ids.length} doses marked taken',
      actionLabel: 'Undo',
      onAction: () => service.setDoses(ids, false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = widget.fullBleed
        ? MediaQuery.paddingOf(context).top + 10
        : 14.0;
    final profile = ref.watch(userProfileStreamProvider).value;
    final name = (profile?.name ?? '').trim();
    final first = name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
    final display = first.isEmpty
        ? 'Your day'
        : '${first[0].toUpperCase()}${first.substring(1)}';
    final period = ref.watch(homePeriodProvider);
    final greet = switch (period) {
      DayPeriod.morning => 'Good morning',
      DayPeriod.afternoon => 'Good afternoon',
      DayPeriod.evening => 'Good evening',
      DayPeriod.night => 'Good night',
    };

    final on = ref.watch(unlockedFeaturesProvider);
    final hasThings = on.contains(AscentFeature.things);
    final hasCare = on.contains(AscentFeature.care);
    final hasMoney = on.contains(AscentFeature.money);
    final hasTravel = on.contains(AscentFeature.travel);

    final activities =
        ref.watch(todayActivitiesProvider).value ?? const <TodayActivityItem>[];
    final nonDose = activities.where((a) => !a.isDose).toList();
    final thingsOpen = nonDose
        .where((a) => a.status != TodayActivityStatus.done)
        .toList();
    final thingsDone = nonDose.length - thingsOpen.length;

    final waterMl = ref.watch(todayWaterMlStreamProvider).value ?? 0;
    final waterGoal = ref.watch(dailyWaterGoalStreamProvider).value ?? 2000;

    final spent = hasMoney
        ? (ref.watch(currentMonthSpendingStreamProvider).value ?? 0.0)
        : 0.0;

    final meds =
        ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[];
    final medById = {for (final m in meds) m.id: m};
    final medLogs =
        ref.watch(todayMedicineLogsStreamProvider).value ??
        const <MedicineLog>[];
    final activeLogs = medLogs
        .where((l) => medById[l.medicineId]?.isActive == true)
        .toList();
    final now = DateTime.now();
    // Only surface a tiny inline pill when a dose is actively due (0–30 min).
    final dueNow = dueDoses(activeLogs, now);

    final liveTrip = hasTravel ? ref.watch(liveTripProvider) : null;
    final aheadTrip = hasTravel && liveTrip == null
        ? ref.watch(tripAtHandProvider)
        : null;
    final activeTrip = liveTrip ?? aheadTrip;
    final tripBookings = activeTrip == null
        ? const <BookingView>[]
        : (ref.watch(tripBookingsProvider(activeTrip.id)).value ??
              const <BookingView>[]);
    final tripStatus = activeTrip == null
        ? null
        : TripBookingStatus.of(activeTrip, tripBookings);
    final tripItinerary = activeTrip == null
        ? null
        : ref.watch(tripItineraryProvider(activeTrip.id));
    final tripSummaryLine = (tripStatus == null)
        ? ''
        : (tripItinerary != null && tripItinerary.isMultiCity)
        ? tripItinerary.readinessLine(tripBookings)
        : (tripItinerary != null && tripItinerary.isInternational)
        ? '${tripStatus.allBooked ? 'Booked' : '${tripStatus.requiredDone}/${tripStatus.requiredTotal} booked'} · Docs ${tripItinerary.readiness(tripBookings).docsDone}/${tripItinerary.readiness(tripBookings).docsTotal}'
        : tripStatus.conciseStatusLine();

    final recentMedia = ref.watch(recentMediaProvider).value ?? const [];
    final mediaNow = continueItem(recentMedia, now);

    final activePromises =
        ref.watch(activePromisesProvider).value ?? const [];
    final firstPromise = activePromises.firstOrNull;
    final promiseCodeWord = firstPromise == null
        ? null
        : safePromiseLabel(
            firstPromise,
            ref.watch(promiseMetaProvider(firstPromise.id)),
          );

    final hasOverview = hasThings || hasCare || hasMoney;
    final summaryParts = <String>[
      if (hasThings)
        nonDose.isEmpty ? 'No tasks' : '$thingsDone/${nonDose.length} tasks',
      if (hasCare)
        '${_compactLiters(waterMl)} / ${_compactLiters(waterGoal)} water',
      if (hasMoney) '${_compactRupees(spent)} spent',
    ];
    final nextTask = thingsOpen.firstOrNull;

    final rimColor = appDark
        ? CalmBluePalette.glassHeaderRimDark
        : CalmBluePalette.glassHeaderRimLight;
    final baseColor = appDark
        ? CalmBluePalette.glassHeaderBaseDark
        : CalmBluePalette.glassHeaderBaseLight;

    Future<void> resumeMedia(MediaItem item) async {
      AscentHaptics.lightImpact();
      final media = ref.read(mediaHistoryProvider);
      final played = await media.resume(item.package);
      final opened = await ref.read(openAppsProvider).launch(item.package);
      if (!played && !opened && context.mounted) {
        AscentSnackBar.show(context, message: 'Couldn’t open ${item.source}');
      }
    }

    Future<void> mediaMenu() async {
      final pick = await showAscentActionMenu<String>(
        context: context,
        title: 'Back to it',
        actions: const [
          AscentAction(
            'forget',
            'Forget what I played',
            AppIcons.deleteOutline,
            destructive: true,
          ),
        ],
      );
      if (pick == 'forget') {
        await ref.read(mediaHistoryProvider).forget();
        ref.invalidate(recentMediaProvider);
      }
    }

    return Container(
      key: const ValueKey('home_now_panel'),
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
        border: Border(bottom: BorderSide(color: rimColor, width: 1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: HomeAppBrightnessScope(
        dark: appDark,
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _aurora,
                  builder: (_, _) => CustomPaint(
                    painter: _ChromaticGlassPainter(
                      t: _aurora.value,
                      dark: appDark,
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(32),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        CalmBluePalette.glassHeaderInk.withValues(
                          alpha: appDark ? 0.04 : 0.08,
                        ),
                        Colors.transparent,
                        CalmBluePalette.glassHeaderInk.withValues(
                          alpha: appDark ? 0.01 : 0.03,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(18, topPad, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GlassTopBar(initial: first.isEmpty ? null : first[0]),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    child: Text(
                      '$greet, $display',
                      key: const ValueKey('home_headline'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.greeting.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        height: 1.12,
                      ),
                    ),
                  ),
                  // Dynamic, swipe-dismissible header stack: smoothly shrinks
                  // when items are swiped away and expands when new ones arrive.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (dueNow.isNotEmpty &&
                            !_dismissed.contains(
                              'dose:${dueNow.map((d) => d.id).join(",")}',
                            )) ...[
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final doseKey =
                                  'dose:${dueNow.map((d) => d.id).join(",")}';
                              return Dismissible(
                                key: ValueKey('dismiss_$doseKey'),
                                direction: DismissDirection.horizontal,
                                onDismissed: (_) =>
                                    setState(() => _dismissed.add(doseKey)),
                                child: InkWell(
                                  key: const ValueKey('home_due_dose_pill'),
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => _takeDueDoses(dueNow),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          CalmBluePalette.glassHeaderPanelFill,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: rimColor.withValues(alpha: 0.55),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          AppIcons.medication,
                                          size: 14,
                                          color:
                                              CalmBluePalette.glassHeaderInkSoft,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            dueNow.length == 1
                                                ? 'Dose due now'
                                                : '${dueNow.length} doses due now',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AscentTextStyles.meta
                                                .copyWith(
                                                  color: CalmBluePalette
                                                      .glassHeaderInk,
                                                  fontSize: 12.2,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          'Take',
                                          style: AscentTextStyles.meta.copyWith(
                                            color:
                                                CalmBluePalette.glassHeaderInk,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        GestureDetector(
                                          onTap: () => setState(
                                            () => _dismissed.add(doseKey),
                                          ),
                                          child: Icon(
                                            AppIcons.close,
                                            size: 14,
                                            color: CalmBluePalette
                                                .glassHeaderInkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                        // 1. Merged Today Overview Card (calm anchor)
                        if (hasOverview) ...[
                          const SizedBox(height: 12),
                          _MergedTodayCard(
                            rimColor: rimColor,
                            summaryLine: summaryParts.join('  ·  '),
                            nextTitle: nextTask?.title,
                            promiseCodeWord: promiseCodeWord,
                            hasCare: hasCare,
                            onOpenThings: () => context.open(AscentTabs.things),
                            onOpenPromise: () => context.open('/promises'),
                            onAddWater: _addWater,
                            onOpenNext: nextTask == null
                                ? () => context.open(AscentTabs.things)
                                : () => context.open(
                                    '/things?focus=${nextTask.id}',
                                  ),
                          ),
                        ],
                        // 2. Dismissible informative Travel Card
                        if (activeTrip != null &&
                            tripStatus != null &&
                            !_dismissed.contains(
                              'trip:${activeTrip.id}:$tripSummaryLine',
                            )) ...[
                          const SizedBox(height: 9),
                          Builder(
                            builder: (_) {
                              final tripKey =
                                  'trip:${activeTrip.id}:$tripSummaryLine';
                              return Dismissible(
                                key: ValueKey('dismiss_$tripKey'),
                                direction: DismissDirection.horizontal,
                                onDismissed: (_) =>
                                    setState(() => _dismissed.add(tripKey)),
                                child: _InformativeTravelHeaderCard(
                                  rimColor: rimColor,
                                  trip: activeTrip,
                                  status: tripStatus,
                                  itinerary: tripItinerary,
                                  bookings: tripBookings,
                                  isLive: liveTrip != null,
                                  now: now,
                                  onDismiss: () =>
                                      setState(() => _dismissed.add(tripKey)),
                                  onOpen: () {
                                    final resume = resolveTripResume(
                                      trip: activeTrip,
                                      bookings: tripBookings,
                                      itinerary: tripItinerary,
                                      isLive: liveTrip != null,
                                    );
                                    context.open(resume.route);
                                  },
                                ),
                              );
                            },
                          ),
                        ],
                        // 3. Dismissible slim "Back to it" card
                        if (mediaNow != null &&
                            !_dismissed.contains('media:${mediaNow.title}')) ...[
                          const SizedBox(height: 9),
                          Builder(
                            builder: (_) {
                              final mediaKey = 'media:${mediaNow.title}';
                              return Dismissible(
                                key: ValueKey('dismiss_$mediaKey'),
                                direction: DismissDirection.horizontal,
                                onDismissed: (_) =>
                                    setState(() => _dismissed.add(mediaKey)),
                                child: _HeaderBackToItCard(
                                  rimColor: rimColor,
                                  item: mediaNow,
                                  ago: playedAgo(mediaNow.at, now),
                                  onResume: () => resumeMedia(mediaNow),
                                  onLongPress: mediaMenu,
                                  onDismiss: () =>
                                      setState(() => _dismissed.add(mediaKey)),
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassTopBar extends ConsumerWidget {
  const _GlassTopBar({this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final dateStr = DateFormat('EEE d MMM').format(now);
    final current =
        ref.watch(homeWeatherProvider).value?['current']
            as Map<String, dynamic>?;
    final temp = current == null
        ? null
        : '${(current['temperature_2m'] as num).round()}°';
    final appDark = HomeAppBrightnessScope.of(context);

    return Row(
      children: [
        Flexible(
          child: InkWell(
            key: const ValueKey('home_date'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showYourDays(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: CalmBluePalette.glassHeaderRimDark,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.calendarToday,
                    size: 13,
                    color: CalmBluePalette.glassHeaderInkSoft,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      temp == null ? dateStr : '$dateStr · $temp',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (temp == null)
          InkWell(
            key: const ValueKey('home_weather'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showWeatherForecastSheet(context);
            },
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                shape: BoxShape.circle,
                border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
              ),
              child: Icon(
                AppIcons.wbSunny,
                size: 15,
                color: CalmBluePalette.glassHeaderInkSoft,
              ),
            ),
          ),
        const Spacer(),
        InkWell(
          key: const ValueKey('home_theme_toggle'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            ref
                .read(themeModeProvider.notifier)
                .setThemeMode(appDark ? ThemeMode.light : ThemeMode.dark);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileIdle,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
            ),
            child: AscentIcon(
              appDark ? AscentGlyph.sun : AscentGlyph.moon,
              size: 16,
              color: CalmBluePalette.glassHeaderInkSoft,
            ),
          ),
        ),
        const SizedBox(width: 7),
        InkWell(
          key: const ValueKey('home_avatar'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            context.go(AscentTabs.you);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileActive,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimLight),
            ),
            child: Text(
              initial?.toUpperCase() ?? 'A',
              style: AscentTextStyles.meta.copyWith(
                color: CalmBluePalette.glassHeaderInk,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Single big, clean 1px-bordered Today overview card — merges tasks, water,
/// spend, and next action with subtle hairlines (no cramped box-in-box tiles).
class _MergedTodayCard extends StatelessWidget {
  const _MergedTodayCard({
    required this.rimColor,
    required this.summaryLine,
    required this.nextTitle,
    this.promiseCodeWord,
    required this.hasCare,
    required this.onOpenThings,
    required this.onOpenPromise,
    required this.onAddWater,
    required this.onOpenNext,
  });

  final Color rimColor;
  final String summaryLine;
  final String? nextTitle;
  final String? promiseCodeWord;
  final bool hasCare;
  final VoidCallback onOpenThings;
  final VoidCallback onOpenPromise;
  final VoidCallback onAddWater;
  final VoidCallback onOpenNext;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    return Container(
      key: const ValueKey('home_merged_today_card'),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: rimColor.withValues(alpha: 0.72), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            onTap: onOpenThings,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'TODAY',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: muted,
                          fontSize: 10.5,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Open ›',
                        style: AscentTextStyles.meta.copyWith(
                          color: soft,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    summaryLine,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.tabular(
                      AscentTextStyles.row,
                    ).copyWith(
                      color: ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      height: 1.32,
                    ),
                  ),
                  if (promiseCodeWord != null &&
                      promiseCodeWord!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      key: const ValueKey('home_promise_code_word'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: onOpenPromise,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Text(
                          '◈  $promiseCodeWord',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Container(height: 1, color: rimColor.withValues(alpha: 0.35)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 10, 9),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onOpenNext,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            nextTitle != null
                                ? AppIcons.schedule
                                : AppIcons.checkCircleOutline,
                            size: 15,
                            color: soft,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              nextTitle ?? 'Day is open — add a plan',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AscentTextStyles.meta.copyWith(
                                color: soft,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (hasCare) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    key: const ValueKey('home_header_add_water'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: onAddWater,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: CalmBluePalette.glassHeaderTileActive,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: rimColor.withValues(alpha: 0.7),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '+250 ml',
                        style: AscentTextStyles.meta.copyWith(
                          color: ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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

/// Big, rich, bordered Travel card inside the Home header showing full name,
/// dates, traveller count, and live booking completeness (never just "Delhi").
class _InformativeTravelHeaderCard extends StatelessWidget {
  const _InformativeTravelHeaderCard({
    required this.rimColor,
    required this.trip,
    required this.status,
    required this.itinerary,
    required this.bookings,
    required this.isLive,
    required this.now,
    required this.onOpen,
    required this.onDismiss,
  });

  final Color rimColor;
  final TripView trip;
  final TripBookingStatus status;
  final TripItinerary? itinerary;
  final List<BookingView> bookings;
  final bool isLive;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final dates = tripDates(trip.trip.startDay, trip.trip.endDay);
    final count = trip.people.length;
    final isMulti = itinerary?.isMultiCity ?? false;
    final isIntl = itinerary?.isInternational ?? false;
    final itStats = isMulti ? itinerary!.readiness(bookings) : null;
    final meta = [
      if (dates != null && dates.isNotEmpty) dates,
      if (count > 0) '$count ${count == 1 ? 'traveller' : 'travellers'}',
      if (isIntl) 'International',
    ].join(' · ');
    final routeLine =
        itinerary != null &&
            itinerary!.routeCities.length >= 2 &&
            itinerary!.routeLine.toLowerCase() != trip.trip.name.toLowerCase()
        ? itinerary!.routeLine
        : null;
    final statusLine = isMulti
        ? itinerary!.readinessLine(bookings)
        : isIntl
        ? '${status.allBooked ? 'Booked' : '${status.requiredDone}/${status.requiredTotal} booked'} · Docs ${itinerary!.readiness(bookings).docsDone}/${itinerary!.readiness(bookings).docsTotal}'
        : status.conciseStatusLine();
    final pending =
        !isLive &&
        (isMulti ? !(itStats!.allReady) : status.hasAnyMissing);
    final badgeText = isLive
        ? 'Live'
        : pending
        ? 'Pending'
        : 'Ready';
    final badgeColor = isLive
        ? CalmBluePalette.glassStatusLive
        : pending
        ? CalmBluePalette.glassStatusPending
        : CalmBluePalette.glassStatusReady;

    return InkWell(
      key: const ValueKey('home_header_travel_card'),
      borderRadius: BorderRadius.circular(20),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: rimColor.withValues(alpha: 0.72), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isLive
                        ? 'TRIP · ${(trip.dayLabel(now) ?? 'LIVE NOW').toUpperCase()}'
                        : 'TRIP · ${tripWhen(trip, now).toUpperCase()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 10.5,
                      letterSpacing: 0.85,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: badgeColor.withValues(alpha: 0.45),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    badgeText,
                    style: AscentTextStyles.meta.copyWith(
                      color: badgeColor,
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onDismiss,
                  child: Icon(
                    AppIcons.close,
                    size: 14,
                    color: muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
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
                          color: ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (routeLine != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          routeLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 11.8,
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 12.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  pending ? 'Finish ›' : 'Open ›',
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Builder(
              builder: (_) {
                final resume = resolveTripResume(
                  trip: trip,
                  bookings: bookings,
                  itinerary: itinerary,
                  isLive: isLive,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isLive && resume.badges.isNotEmpty) ...[
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final b in resume.badges)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: b.done
                                    ? CalmBluePalette.glassStatusReady
                                          .withValues(alpha: 0.16)
                                    : CalmBluePalette.glassStatusPending
                                          .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                b.done ? '${b.label} ✓' : '${b.label} pending',
                                style: AscentTextStyles.meta.copyWith(
                                  color: b.done
                                      ? CalmBluePalette.glassStatusReady
                                      : CalmBluePalette.glassStatusPending,
                                  fontSize: 10.2,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                    ],
                    Text(
                      !isLive && !resume.isComplete
                          ? 'Next: ${resume.nextActionLabel} →'
                          : statusLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: pending ? badgeColor : soft,
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Slim "Back to it" resume strip placed inside the Home header card so what
/// was playing is reachable immediately without scrolling down to Life.
class _HeaderBackToItCard extends StatelessWidget {
  const _HeaderBackToItCard({
    required this.rimColor,
    required this.item,
    required this.ago,
    required this.onResume,
    required this.onLongPress,
    required this.onDismiss,
  });

  final Color rimColor;
  final MediaItem item;
  final String ago;
  final VoidCallback onResume;
  final VoidCallback onLongPress;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final sub = [
      if (item.artist.trim().isNotEmpty) item.artist.trim(),
      if (item.source.trim().isNotEmpty) item.source.trim(),
    ].join(' · ');

    return InkWell(
      key: const ValueKey('home_header_back_to_it'),
      borderRadius: BorderRadius.circular(18),
      onTap: onResume,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 10, 11, 10),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: rimColor.withValues(alpha: 0.65), width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileActive,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(AppIcons.playArrow, size: 18, color: ink),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BACK TO IT · ${ago.toUpperCase()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 9.8,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: ink,
                      fontSize: 13.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: soft,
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
                color: CalmBluePalette.glassHeaderTileActive,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: rimColor.withValues(alpha: 0.6),
                  width: 1,
                ),
              ),
              child: Text(
                'Resume',
                style: AscentTextStyles.meta.copyWith(
                  color: ink,
                  fontSize: 11.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: onDismiss,
              child: Icon(AppIcons.close, size: 14, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Subtle, living chromatic liquid glass aurora drift inside the Home header.
class _ChromaticGlassPainter extends CustomPainter {
  const _ChromaticGlassPainter({required this.t, required this.dark});
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final shift = (t - 0.5) * 0.14;
    final alphaScale = dark ? 0.52 : 0.78;

    void orb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * alphaScale),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    orb(
      Offset(size.width * (0.18 + shift), size.height * 0.12),
      size.width * 0.72,
      CalmBluePalette.glassHeaderCobalt,
      0.72,
    );
    orb(
      Offset(
        size.width * (0.86 - shift * 0.8),
        size.height * (0.34 + math.sin(t * math.pi) * 0.08),
      ),
      size.width * 0.56,
      CalmBluePalette.glassHeaderTeal,
      0.56,
    );
    orb(
      Offset(size.width * (0.62 + shift * 0.5), size.height * 0.92),
      size.width * 0.58,
      CalmBluePalette.glassHeaderDusk,
      0.42,
    );
  }

  @override
  bool shouldRepaint(covariant _ChromaticGlassPainter old) =>
      old.t != t || old.dark != dark;
}
