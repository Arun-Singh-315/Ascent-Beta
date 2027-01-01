import 'dart:math' as math;

import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/calendar/special_occasion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/features/feature_registry.dart';
import '../../../core/finance/fin_providers.dart';
import '../../../core/library/library_providers.dart';
import '../../../core/media/continue_items.dart';
import '../../../core/media/media_history.dart';
import '../../../core/promises/promise_meta.dart';
import '../../../core/promises/promise_providers.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/streak/study_streak_provider.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_resume.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_logo.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../buddy/morning_checkin_sheet.dart';
import '../../capture/capture_sheet.dart';
import '../../calendar/your_days.dart';
import '../../money/money_act_today_screen.dart';
import '../../money/money_activity.dart' show categoryIcon;
import '../../money/money_leaving.dart';
import '../../money/money_more_screens.dart'
    show MoneySubscriptionsScreen, pushMoney;
import '../../money/money_payment_screen.dart';
import '../../money/money_review.dart' show MoneyReviewScreen;
import '../../money/money_sort_screen.dart' show MoneySortScreen;
import '../../money/money_verify_screen.dart';
import '../../travel/bill_sheet.dart' show showBillSheet;
import '../../../core/travel/trip_checklist_engine.dart';
import '../../travel/travel_ui.dart' show rupees, tripDates;
import '../model/home_day_provider.dart';
import '../widgets/home_weather.dart';
import 'home_header_dismissed.dart';
import 'home_header_feed.dart';
import 'home_header_v7.dart';
import 'home_occasion_banner.dart';

/// Home Header v11 — Compact Parallel Live Updates & Attention Glass Header.
///
/// - Pairs categorized feature cards **half-half side-by-side** with a crisp
///   vertical separator so vertical height stays tight.
/// - Every row (including Money!) is swipe-dismissible, and every card header
///   has a 1-tap `×` clear button persisted for today.
/// - When everything is cleared (or empty), shows a tiny parallel Stats window
///   (Tasks · Water · Focus · Spent today) with zero static clutter while live
///   updates are present.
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
  HeaderFeedCategory _selected = HeaderFeedCategory.all;

  void _dismissIds(Iterable<String> ids) =>
      ref.read(headerFeedDismissedProvider.notifier).dismissAll(ids);

  void _undismissIds(Iterable<String> ids) =>
      ref.read(headerFeedDismissedProvider.notifier).undismissAll(ids);

  void _restoreDismissed() {
    AscentHaptics.selectionClick();
    ref.read(headerFeedDismissedProvider.notifier).restoreAll();
  }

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

  Future<void> _addWater({String? dismissId}) async {
    AscentHaptics.lightImpact();
    final dao = ref.read(waterDaoProvider);
    final id = await dao.addWater(250);
    if (dismissId != null) _dismissIds([dismissId]);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: 'Added 250 ml water',
      actionLabel: 'Undo',
      onAction: () {
        dao.deleteWater(id);
        if (dismissId != null) _undismissIds([dismissId]);
        ref.invalidate(buddyPulseProvider);
      },
    );
  }

  Future<void> _takeDoseIds(List<int> ids, {String? dismissId}) async {
    if (ids.isEmpty) return;
    AscentHaptics.lightImpact();
    final service = ref.read(medicineServiceProvider);
    await service.setDoses(ids, true);
    if (dismissId != null) _dismissIds([dismissId]);
    ref.invalidate(buddyPulseProvider);
    if (!mounted) return;
    AscentSnackBar.show(
      context,
      message: ids.length == 1
          ? 'Dose marked taken'
          : '${ids.length} doses marked taken',
      actionLabel: 'Undo',
      onAction: () {
        service.setDoses(ids, false);
        if (dismissId != null) _undismissIds([dismissId]);
        ref.invalidate(buddyPulseProvider);
      },
    );
  }

  void _handleItemAction(HeaderFeedItem item) {
    AscentHaptics.selectionClick();
    // Auto-clear entertained items dynamically so returning to Home shows a
    // clean, up-to-date header (keep active live focus sessions visible).
    final shouldAutoClear =
        item.category != HeaderFeedCategory.live &&
        item.actionKind != HeaderActionKind.openFocus;

    switch (item.actionKind) {
      case HeaderActionKind.openThings:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open(AscentTabs.things);
      case HeaderActionKind.openTask:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open(
          item.routeId == null
              ? AscentTabs.things
              : '/things?focus=${item.routeId}',
        );
      case HeaderActionKind.openReminders:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open('/reminders');
      case HeaderActionKind.openFocus:
        context.open('/focus');
      case HeaderActionKind.openCareMedicine:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open('/medicine');
      case HeaderActionKind.takeDose:
        _takeDoseIds(item.doseIds, dismissId: item.id);
      case HeaderActionKind.addWater:
        _addWater(dismissId: item.id);
      case HeaderActionKind.openMoney:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open('/money');
      case HeaderActionKind.openPayment:
        if (shouldAutoClear) _dismissIds([item.id]);
        if (item.intId != null) {
          pushMoney(context, MoneyPaymentScreen(id: item.intId!));
        } else {
          context.open('/money');
        }
      case HeaderActionKind.openMoneyReview:
        if (shouldAutoClear) _dismissIds([item.id]);
        pushMoney(context, const MoneyReviewScreen());
      case HeaderActionKind.openMoneySort:
        if (shouldAutoClear) _dismissIds([item.id]);
        pushMoney(context, const MoneySortScreen());
      case HeaderActionKind.openMoneyVerify:
        if (shouldAutoClear) _dismissIds([item.id]);
        if (item.intId != null) {
          pushMoney(context, MoneyVerifyScreen(txId: item.intId!));
        } else {
          context.open('/money');
        }
      case HeaderActionKind.openMoneyDispute:
        if (shouldAutoClear) _dismissIds([item.id]);
        if (item.intId != null) {
          pushMoney(context, MoneyActTodayScreen(txId: item.intId!));
        } else {
          context.open('/money');
        }
      case HeaderActionKind.openMoneyBills:
        if (shouldAutoClear) _dismissIds([item.id]);
        pushMoney(context, const MoneySubscriptionsScreen());
      case HeaderActionKind.openThought:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open(
          item.intId == null
              ? '/thought-wall'
              : '/thought-wall?thought=${item.intId}',
        );
      case HeaderActionKind.openPromises:
        if (shouldAutoClear) _dismissIds([item.id]);
        context.open('/promises');
    }
    if (shouldAutoClear &&
        item.actionKind != HeaderActionKind.takeDose &&
        item.actionKind != HeaderActionKind.addWater) {
      ref.invalidate(buddyPulseProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dismissed = ref.watch(headerFeedDismissedProvider);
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
    final hasNourish = on.contains(AscentFeature.nourish);
    final hasMoney = on.contains(AscentFeature.money);
    final hasMind = on.contains(AscentFeature.mind);
    final hasFocus = on.contains(AscentFeature.focus);
    final hasTravel = on.contains(AscentFeature.travel);

    final now = ref.watch(homeMinuteProvider).value ?? DateTime.now();

    final activities = hasThings
        ? (ref.watch(todayActivitiesProvider).value ??
              const <TodayActivityItem>[])
        : const <TodayActivityItem>[];
    final reminders = hasThings
        ? ref.watch(homeVisibleRemindersProvider)
        : const <Reminder>[];

    final liveSession = (hasFocus || hasThings)
        ? ref.watch(
            timeTrackingProvider.select(
              (s) => (
                session: s.activeSession,
                running: s.isRunning,
                paused: s.isPaused,
              ),
            ),
          )
        : (session: null, running: false, paused: false);

    final waterMl = hasNourish
        ? (ref.watch(todayWaterMlStreamProvider).value ?? 0)
        : 0;
    final waterGoal = hasNourish
        ? (ref.watch(dailyWaterGoalStreamProvider).value ?? 2000)
        : 2000;
    final meds = hasCare
        ? (ref.watch(allMedicinesStreamProvider).value ?? const <Medicine>[])
        : const <Medicine>[];
    final medById = {for (final m in meds) m.id: m};
    final medLogs = hasCare
        ? (ref.watch(todayMedicineLogsStreamProvider).value ??
              const <MedicineLog>[])
        : const <MedicineLog>[];
    final activeLogs = medLogs
        .where((l) => medById[l.medicineId]?.isActive == true)
        .toList();

    final recentTxns = hasMoney
        ? (ref.watch(recentTransactionsStreamProvider).value ??
              const <FinanceTransaction>[])
        : const <FinanceTransaction>[];
    final moneyReviews = hasMoney
        ? (ref.watch(finReviewItemsProvider).value ?? const <FinReviewItem>[])
        : const <FinReviewItem>[];
    final moneyLeaving = hasMoney
        ? ref.watch(leavingNowProvider)
        : const <Leaving>[];

    final recentThoughts = hasMind
        ? (ref.watch(recentThoughtsStreamProvider).value ?? const <Thought>[])
        : const <Thought>[];

    final activePromises = ref.watch(activePromisesProvider).value ?? const [];
    final promiseLabels = <String, String>{
      for (final p in activePromises)
        p.id: safePromiseLabel(p, ref.watch(promiseMetaProvider(p.id))),
    };

    final feed = buildHomeHeaderFeed(
      now: now,
      hasThings: hasThings,
      hasCare: hasCare,
      hasNourish: hasNourish,
      hasMoney: hasMoney,
      hasMind: hasMind,
      hasFocus: hasFocus,
      dismissedIds: dismissed,
      activities: activities,
      reminders: reminders,
      activeSession: liveSession.session,
      sessionRunning: liveSession.running,
      sessionPaused: liveSession.paused,
      activeDoseLogs: activeLogs,
      medicinesById: medById,
      waterMl: waterMl,
      waterGoal: waterGoal,
      recentTransactions: recentTxns,
      moneyReviews: moneyReviews,
      moneyLeaving: moneyLeaving,
      recentThoughts: recentThoughts,
      activePromises: activePromises,
      safePromiseLabelOf: (p) => promiseLabels[p.id] ?? '',
    );

    final liveTrip = hasTravel ? ref.watch(liveTripProvider) : null;
    final aheadTrip = hasTravel && liveTrip == null
        ? ref.watch(tripAtHandProvider)
        : null;
    final activeTrip = liveTrip ?? aheadTrip;
    final tripBookings = activeTrip == null
        ? const <BookingView>[]
        : (ref.watch(tripBookingsProvider(activeTrip.id)).value ??
              const <BookingView>[]);
    final tripItinerary = activeTrip == null
        ? null
        : ref.watch(tripItineraryProvider(activeTrip.id));
    final tripPending = (activeTrip == null || tripItinerary == null)
        ? null
        : computeTripPendingSummary(
            trip: activeTrip,
            it: tripItinerary,
            bookings: tripBookings,
            now: now,
          );
    final tripSummaryLine = tripPending?.shortLine ?? '';
    final tripVisible =
        activeTrip != null &&
        tripPending != null &&
        !dismissed.contains('trip:${activeTrip.id}:$tripSummaryLine');

    final occasion = specialOccasionFor(
      now,
      dateOfBirth: profile?.dateOfBirth,
      firstName: first,
    );
    final occasionVisible =
        occasion != null && !dismissed.contains('occasion:${occasion.id}');

    final recentMedia = ref.watch(recentMediaProvider).value ?? const [];
    final libraryDocs =
        ref.watch(libraryItemsProvider).value ?? const <LibraryItemRow>[];
    final continuePrefs = ref.watch(continuePrefsProvider);
    final pausedFocus = liveSession.paused ? liveSession.session : null;
    final continueList = buildContinueShelf(
      now: now,
      media: recentMedia,
      libraryItems: libraryDocs,
      pausedFocus: pausedFocus,
      pinnedIds: continuePrefs.pinned,
      dismissedIds: continuePrefs.dismissed,
    );
    final topContinue = continueList.isEmpty ? null : continueList.first;
    final mediaVisible = topContinue != null;

    final availableTabs = <HeaderFeedCategory>[
      HeaderFeedCategory.all,
      if (feed.urgent.isNotEmpty) HeaderFeedCategory.urgent,
      if (feed.inProgress.isNotEmpty) HeaderFeedCategory.live,
      if (feed.countFor(HeaderFeedCategory.money) > 0) HeaderFeedCategory.money,
      if (feed.countFor(HeaderFeedCategory.tasks) > 0) HeaderFeedCategory.tasks,
      if (feed.countFor(HeaderFeedCategory.care) > 0) HeaderFeedCategory.care,
      if (feed.countFor(HeaderFeedCategory.nourish) > 0)
        HeaderFeedCategory.nourish,
      if (feed.mindAll.isNotEmpty) HeaderFeedCategory.mind,
      if (feed.countFor(HeaderFeedCategory.promises) > 0)
        HeaderFeedCategory.promises,
      if (tripVisible) HeaderFeedCategory.trip,
    ];
    final activeTab = availableTabs.contains(_selected)
        ? _selected
        : HeaderFeedCategory.all;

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

    Widget buildTravelCard() {
      final tripKey = 'trip:${activeTrip!.id}:$tripSummaryLine';
      return Dismissible(
        key: ValueKey('dismiss_$tripKey'),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => _dismissIds([tripKey]),
        child: _InformativeTravelHeaderCard(
          rimColor: rimColor,
          trip: activeTrip,
          pendingSummary: tripPending!,
          itinerary: tripItinerary,
          bookings: tripBookings,
          isLive: liveTrip != null,
          now: now,
          onDismiss: () => _dismissIds([tripKey]),
          onOpen: () {
            // Dismiss this trip nudge snapshot once entertained; if anything
            // changes inside Travel, the new summary key brings it back live.
            _dismissIds([tripKey]);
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
    }

    Future<void> resumeContinue(ContinueItem item) async {
      AscentHaptics.lightImpact();
      if (item.kind == ContinueKind.media && item.media != null) {
        await resumeMedia(item.media!);
      } else if (item.route != null) {
        context.open(item.route!);
      }
    }

    Future<void> dismissContinue(ContinueItem item) async {
      AscentHaptics.selectionClick();
      await ref.read(continuePrefsProvider.notifier).dismiss(item.id);
    }

    Future<void> openContinueSheet() async {
      await showAscentSheet<void>(
        context: context,
        builder: (sheetCtx) => Consumer(
          builder: (ctx, sheetRef, _) {
            final prefs = sheetRef.watch(continuePrefsProvider);
            final list = buildContinueShelf(
              now: DateTime.now(),
              media: sheetRef.watch(recentMediaProvider).value ?? const [],
              libraryItems:
                  sheetRef.watch(libraryItemsProvider).value ??
                  const <LibraryItemRow>[],
              pausedFocus: liveSession.paused ? liveSession.session : null,
              pinnedIds: prefs.pinned,
              dismissedIds: prefs.dismissed,
            );
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Back to it',
                          style: AscentTextStyles.cardTitle.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(AppIcons.close),
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Nothing to resume right now.',
                        style: AscentTextStyles.meta,
                      ),
                    )
                  else
                    for (final entry in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              resumeContinue(entry);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(switch (entry.kind) {
                                    ContinueKind.media => AppIcons.playArrow,
                                    ContinueKind.library => AppIcons.menuBook,
                                    ContinueKind.focus => AppIcons.timer,
                                  }, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          entry.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.row.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${entry.subtitle} · ${playedAgo(entry.at, now)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AscentTextStyles.caption,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: entry.pinned ? 'Unpin' : 'Pin',
                                    icon: Icon(
                                      AppIcons.pushPin,
                                      size: 18,
                                      color: entry.pinned
                                          ? CalmBluePalette.glassStatusLive
                                          : null,
                                    ),
                                    onPressed: () => sheetRef
                                        .read(continuePrefsProvider.notifier)
                                        .togglePin(entry.id),
                                  ),
                                  IconButton(
                                    tooltip: 'Hide',
                                    icon: const Icon(AppIcons.close, size: 17),
                                    onPressed: () => sheetRef
                                        .read(continuePrefsProvider.notifier)
                                        .dismiss(entry.id),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  if (recentMedia.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    AscentButton.destructive(
                      compact: true,
                      label: 'Forget media history',
                      icon: AppIcons.deleteOutline,
                      onPressed: () async {
                        await sheetRef.read(mediaHistoryProvider).forget();
                        sheetRef.invalidate(recentMediaProvider);
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                      },
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    }

    Widget buildMediaCard() {
      final item = topContinue!;
      return Dismissible(
        key: ValueKey('dismiss_${item.id}'),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => dismissContinue(item),
        child: _HeaderBackToItCard(
          rimColor: rimColor,
          item: item,
          extraCount: continueList.length - 1,
          ago: playedAgo(item.at, now),
          onResume: () => resumeContinue(item),
          onOpenAll: openContinueSheet,
          onLongPress: mediaMenu,
          onDismiss: () => dismissContinue(item),
        ),
      );
    }

    final showAnyContent = feed.hasAny || tripVisible || mediaVisible;
    // Fallback compact stats window data (only rendered when everything is cleared/empty).
    final nonDose = hasThings
        ? activities.where((a) => !a.isDose).toList()
        : const <TodayActivityItem>[];
    final thingsDone = nonDose
        .where((a) => a.status == TodayActivityStatus.done)
        .length;
    final focusMinutes = !showAnyContent && hasFocus
        ? ref.watch(studyStreakProvider.select((s) => s.todaySeconds ~/ 60))
        : 0;
    final spentToday = !showAnyContent && hasMoney
        ? (ref.watch(todaySpendingStreamProvider).value ?? 0.0)
        : 0.0;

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
              padding: EdgeInsets.fromLTRB(16, topPad, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GlassTopBar(initial: first.isEmpty ? null : first[0]),
                  const SizedBox(height: 12),
                  Semantics(
                    header: true,
                    child: Text(
                      '$greet, $display',
                      key: const ValueKey('home_headline'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.greeting.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        height: 1.12,
                      ),
                    ),
                  ),
                  if (occasionVisible) ...[
                    const SizedBox(height: 10),
                    HomeOccasionBanner(
                      occasion: occasion,
                      onAction: () => context.open(occasion.actionRoute),
                      onDismiss: () => _dismissIds(['occasion:${occasion.id}']),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _QuickEntryStrip(
                    rimColor: rimColor,
                    onQuickCapture: () => showCaptureSheet(context),
                    onCheckIn: () => showMorningCheckIn(context),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (availableTabs.length >= 3) ...[
                          const SizedBox(height: 10),
                          _CategoryFilterStrip(
                            tabs: availableTabs,
                            selected: activeTab,
                            feed: feed,
                            rimColor: rimColor,
                            onSelect: (tab) {
                              AscentHaptics.selectionClick();
                              setState(() => _selected = tab);
                            },
                          ),
                        ],
                        if (!showAnyContent) ...[
                          const SizedBox(height: 11),
                          _EmptyStatsWindow(
                            rimColor: rimColor,
                            hasThings: hasThings,
                            thingsDone: thingsDone,
                            thingsTotal: nonDose.length,
                            hasCare: hasCare || hasNourish,
                            waterMl: waterMl,
                            waterGoal: waterGoal,
                            hasFocus: hasFocus,
                            focusMinutes: focusMinutes,
                            hasMoney: hasMoney,
                            spentToday: spentToday,
                            canRestore: dismissed.isNotEmpty,
                            onRestore: _restoreDismissed,
                          ),
                        ] else if (activeTab == HeaderFeedCategory.all) ...[
                          ..._buildAllSections(
                            context: context,
                            feed: feed,
                            rimColor: rimColor,
                            tripCard: tripVisible ? buildTravelCard() : null,
                            mediaCard: mediaVisible ? buildMediaCard() : null,
                          ),
                        ] else if (activeTab == HeaderFeedCategory.trip &&
                            tripVisible) ...[
                          const SizedBox(height: 9),
                          buildTravelCard(),
                        ] else ...[
                          const SizedBox(height: 9),
                          _buildFocusedSection(
                            tab: activeTab,
                            feed: feed,
                            rimColor: rimColor,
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

  List<_HeaderSectionSpec> _buildSectionSpecs({
    required HomeHeaderFeed feed,
    required Color rimColor,
  }) {
    final specs = <_HeaderSectionSpec>[];

    if (feed.urgent.isNotEmpty) {
      final shown = feed.urgent.take(2).toList();
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_urgent',
          icon: AppIcons.warningAmber,
          title: 'URGENT',
          badgeText: '${feed.urgent.length}',
          accent: CalmBluePalette.glassStatusUrgent,
          fill: CalmBluePalette.glassStatusUrgentFill,
          rimColor: CalmBluePalette.glassStatusUrgent.withValues(alpha: 0.36),
          items: shown,
          allIds: [for (final i in feed.urgent) i.id],
          showFeatureTags: true,
          moreCount: feed.urgent.length - shown.length,
          onMore: () => setState(() => _selected = HeaderFeedCategory.urgent),
        ),
      );
    }

    if (feed.inProgress.isNotEmpty) {
      final shown = feed.inProgress.take(2).toList();
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_live',
          icon: AppIcons.timer,
          title: 'LIVE',
          badgeText: 'Now',
          accent: CalmBluePalette.glassStatusLive,
          fill: CalmBluePalette.glassStatusLiveFill,
          rimColor: CalmBluePalette.glassStatusLive.withValues(alpha: 0.36),
          items: shown,
          allIds: [for (final i in feed.inProgress) i.id],
          showFeatureTags: true,
          moreCount: feed.inProgress.length - shown.length,
          onMore: () => setState(() => _selected = HeaderFeedCategory.live),
        ),
      );
    }

    if (feed.money.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_money',
          icon: AppIcons.accountBalanceWallet,
          title: 'MONEY',
          badgeText: feed.moneyHasAction ? 'Action' : null,
          accent: feed.moneyHasAction
              ? CalmBluePalette.glassStatusPending
              : CalmBluePalette.glassHeaderInkSoft,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.money.take(2).toList(),
          allIds: [for (final i in feed.moneyAll) i.id],
          onHeaderTap: () => context.open('/money'),
          moreCount: feed.moneyAll.length > 2 ? feed.moneyAll.length - 2 : 0,
          onMore: () => setState(() => _selected = HeaderFeedCategory.money),
        ),
      );
    }

    if (feed.tasks.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_tasks',
          icon: AppIcons.checklist,
          title: 'TASKS',
          accent: CalmBluePalette.glassHeaderInkSoft,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.tasks.take(2).toList(),
          allIds: [for (final i in feed.tasksAll) i.id],
          showFeatureTags: true,
          onHeaderTap: () => context.open(AscentTabs.things),
          moreCount: feed.tasksAll.length > 2 ? feed.tasksAll.length - 2 : 0,
          onMore: () => setState(() => _selected = HeaderFeedCategory.tasks),
        ),
      );
    }

    if (feed.care.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_care',
          icon: AppIcons.medication,
          title: 'CARE',
          accent: CalmBluePalette.glassStatusLive,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.care.take(2).toList(),
          allIds: [for (final i in feed.careAll) i.id],
          onHeaderTap: () => context.open('/medicine'),
          moreCount: feed.careAll.length > 2 ? feed.careAll.length - 2 : 0,
          onMore: () => setState(() => _selected = HeaderFeedCategory.care),
        ),
      );
    }

    if (feed.nourish.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_nourish',
          icon: AppIcons.eco,
          title: 'NOURISH',
          accent: CalmBluePalette.glassStatusReady,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.nourish.take(2).toList(),
          allIds: [for (final i in feed.nourishAll) i.id],
          onHeaderTap: () => context.open('/nourish'),
          moreCount: feed.nourishAll.length > 2
              ? feed.nourishAll.length - 2
              : 0,
          onMore: () => setState(() => _selected = HeaderFeedCategory.nourish),
        ),
      );
    }

    if (feed.mind.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_mind',
          icon: AppIcons.lightbulbOutline,
          title: 'MINDSPACE',
          accent: CalmBluePalette.glassStatusMind,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.mind.take(1).toList(),
          allIds: [for (final i in feed.mindAll) i.id],
          onHeaderTap: () => context.open('/thought-wall'),
          moreCount: feed.mindAll.length > 1 ? feed.mindAll.length - 1 : 0,
          onMore: () => setState(() => _selected = HeaderFeedCategory.mind),
        ),
      );
    }

    if (feed.promises.isNotEmpty) {
      specs.add(
        _HeaderSectionSpec(
          keyName: 'home_header_section_promises',
          icon: AppIcons.autoAwesome,
          title: 'PROMISES',
          accent: CalmBluePalette.glassHeaderInkSoft,
          fill: CalmBluePalette.glassHeaderPanelFill,
          rimColor: rimColor.withValues(alpha: 0.72),
          items: feed.promises.take(1).toList(),
          allIds: [for (final i in feed.promisesAll) i.id],
          onHeaderTap: () => context.open('/promises'),
        ),
      );
    }

    return specs;
  }

  List<Widget> _buildAllSections({
    required BuildContext context,
    required HomeHeaderFeed feed,
    required Color rimColor,
    required Widget? tripCard,
    required Widget? mediaCard,
  }) {
    final specs = _buildSectionSpecs(feed: feed, rimColor: rimColor);
    final screenW = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final canSplit = screenW >= 340 && textScale <= 1.35;

    final out = <Widget>[];
    void add(Widget w) {
      out.add(const SizedBox(height: 8));
      out.add(w);
    }

    if (canSplit) {
      for (var i = 0; i < specs.length; i += 2) {
        if (i + 1 < specs.length) {
          add(
            _PairedSectionCard(
              left: specs[i],
              right: specs[i + 1],
              rimColor: rimColor,
              onTapItem: _handleItemAction,
              onDismissItem: (id) => _dismissIds([id]),
              onDismissSection: _dismissIds,
            ),
          );
        } else {
          add(
            _HeaderSectionCard(
              key: ValueKey(specs[i].keyName),
              spec: specs[i],
              compact: false,
              onTapItem: _handleItemAction,
              onDismissItem: (id) => _dismissIds([id]),
              onDismissSection: () => _dismissIds(specs[i].allIds),
            ),
          );
        }
      }
    } else {
      for (final spec in specs) {
        add(
          _HeaderSectionCard(
            key: ValueKey(spec.keyName),
            spec: spec,
            compact: false,
            onTapItem: _handleItemAction,
            onDismissItem: (id) => _dismissIds([id]),
            onDismissSection: () => _dismissIds(spec.allIds),
          ),
        );
      }
    }

    if (tripCard != null) add(tripCard);
    if (mediaCard != null) add(mediaCard);
    return out;
  }

  Widget _buildFocusedSection({
    required HeaderFeedCategory tab,
    required HomeHeaderFeed feed,
    required Color rimColor,
  }) {
    final items = feed.expandedFor(tab);
    final (icon, title, accent, fill, rim, route, showTags) = switch (tab) {
      HeaderFeedCategory.urgent => (
        AppIcons.warningAmber,
        'NEEDS ATTENTION',
        CalmBluePalette.glassStatusUrgent,
        CalmBluePalette.glassStatusUrgentFill,
        CalmBluePalette.glassStatusUrgent.withValues(alpha: 0.36),
        null,
        true,
      ),
      HeaderFeedCategory.live => (
        AppIcons.timer,
        'IN PROGRESS',
        CalmBluePalette.glassStatusLive,
        CalmBluePalette.glassStatusLiveFill,
        CalmBluePalette.glassStatusLive.withValues(alpha: 0.36),
        '/focus',
        true,
      ),
      HeaderFeedCategory.money => (
        AppIcons.accountBalanceWallet,
        'MONEY · RECENT & ACTIONS',
        feed.moneyHasAction
            ? CalmBluePalette.glassStatusPending
            : CalmBluePalette.glassHeaderInkSoft,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        '/money',
        false,
      ),
      HeaderFeedCategory.tasks => (
        AppIcons.checklist,
        'TASKS & REMINDERS',
        CalmBluePalette.glassHeaderInkSoft,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        AscentTabs.things,
        true,
      ),
      HeaderFeedCategory.care => (
        AppIcons.medication,
        'ASCENT CARE',
        CalmBluePalette.glassStatusLive,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        '/medicine',
        false,
      ),
      HeaderFeedCategory.nourish => (
        AppIcons.eco,
        'ASCENT NOURISH',
        CalmBluePalette.glassStatusReady,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        '/nourish',
        false,
      ),
      HeaderFeedCategory.mind => (
        AppIcons.lightbulbOutline,
        'MINDSPACE · TODAY',
        CalmBluePalette.glassStatusMind,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        '/thought-wall',
        false,
      ),
      HeaderFeedCategory.promises => (
        AppIcons.autoAwesome,
        'PROMISES',
        CalmBluePalette.glassHeaderInkSoft,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        '/promises',
        false,
      ),
      _ => (
        AppIcons.inbox,
        'UPDATES',
        CalmBluePalette.glassHeaderInkSoft,
        CalmBluePalette.glassHeaderPanelFill,
        rimColor.withValues(alpha: 0.72),
        null,
        true,
      ),
    };

    final spec = _HeaderSectionSpec(
      keyName: 'home_header_section_${tab.name}',
      icon: icon,
      title: title,
      accent: accent,
      fill: fill,
      rimColor: rim,
      items: items,
      allIds: [for (final i in items) i.id],
      showFeatureTags: showTags,
      onHeaderTap: route == null ? null : () => context.open(route),
    );
    return _HeaderSectionCard(
      key: ValueKey(spec.keyName),
      spec: spec,
      compact: false,
      onTapItem: _handleItemAction,
      onDismissItem: (id) => _dismissIds([id]),
      onDismissSection: () => _dismissIds(spec.allIds),
    );
  }
}

class _HeaderSectionSpec {
  const _HeaderSectionSpec({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.accent,
    required this.fill,
    required this.rimColor,
    required this.items,
    required this.allIds,
    this.badgeText,
    this.showFeatureTags = false,
    this.onHeaderTap,
    this.moreCount = 0,
    this.onMore,
  });

  final String keyName;
  final IconData icon;
  final String title;
  final String? badgeText;
  final Color accent;
  final Color fill;
  final Color rimColor;
  final List<HeaderFeedItem> items;
  final List<String> allIds;
  final bool showFeatureTags;
  final VoidCallback? onHeaderTap;
  final int moreCount;
  final VoidCallback? onMore;
}

/// Two categorized cards side-by-side (50/50 split) separated by a crisp 1px
/// vertical divider so the Home header stays short vertically.
class _PairedSectionCard extends StatelessWidget {
  const _PairedSectionCard({
    required this.left,
    required this.right,
    required this.rimColor,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final _HeaderSectionSpec left;
  final _HeaderSectionSpec right;
  final Color rimColor;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final ValueChanged<List<String>> onDismissSection;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: rimColor.withValues(alpha: 0.72), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: left.fill == CalmBluePalette.glassHeaderPanelFill
                    ? Colors.transparent
                    : left.fill,
                child: _SectionColumn(
                  key: ValueKey(left.keyName),
                  spec: left,
                  compact: true,
                  onTapItem: onTapItem,
                  onDismissItem: onDismissItem,
                  onDismissSection: () => onDismissSection(left.allIds),
                ),
              ),
            ),
            Container(
              width: 1,
              color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.9),
            ),
            Expanded(
              child: ColoredBox(
                color: right.fill == CalmBluePalette.glassHeaderPanelFill
                    ? Colors.transparent
                    : right.fill,
                child: _SectionColumn(
                  key: ValueKey(right.keyName),
                  spec: right,
                  compact: true,
                  onTapItem: onTapItem,
                  onDismissItem: onDismissItem,
                  onDismissSection: () => onDismissSection(right.allIds),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderSectionCard extends StatelessWidget {
  const _HeaderSectionCard({
    super.key,
    required this.spec,
    required this.compact,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final _HeaderSectionSpec spec;
  final bool compact;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final VoidCallback onDismissSection;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: spec.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: spec.rimColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: _SectionColumn(
        spec: spec,
        compact: compact,
        onTapItem: onTapItem,
        onDismissItem: onDismissItem,
        onDismissSection: onDismissSection,
      ),
    );
  }
}

class _SectionColumn extends StatelessWidget {
  const _SectionColumn({
    super.key,
    required this.spec,
    required this.compact,
    required this.onTapItem,
    required this.onDismissItem,
    required this.onDismissSection,
  });

  final _HeaderSectionSpec spec;
  final bool compact;
  final ValueChanged<HeaderFeedItem> onTapItem;
  final ValueChanged<String> onDismissItem;
  final VoidCallback onDismissSection;

  @override
  Widget build(BuildContext context) {
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 10 : 13,
            compact ? 8 : 9,
            compact ? 6 : 8,
            compact ? 6 : 7,
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: spec.onHeaderTap,
                  child: Row(
                    children: [
                      Icon(
                        spec.icon,
                        size: compact ? 12 : 13.5,
                        color: spec.accent,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          spec.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: muted,
                            fontSize: compact ? 9.6 : 10.2,
                            letterSpacing: 0.75,
                          ),
                        ),
                      ),
                      if (spec.badgeText != null) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: spec.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            spec.badgeText!,
                            style: AscentTextStyles.meta.copyWith(
                              color: spec.accent,
                              fontSize: 9.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      if (!compact && spec.onHeaderTap != null) ...[
                        const Spacer(),
                        Text(
                          'Open ›',
                          style: AscentTextStyles.meta.copyWith(
                            color: soft,
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                key: ValueKey('home_header_clear_${spec.keyName}'),
                borderRadius: BorderRadius.circular(999),
                onTap: onDismissSection,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(AppIcons.close, size: 13, color: muted),
                ),
              ),
            ],
          ),
        ),
        for (final item in spec.items) ...[
          Container(
            height: 1,
            color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.65),
          ),
          Dismissible(
            key: ValueKey('dismiss_${item.id}'),
            direction: DismissDirection.horizontal,
            onDismissed: (_) => onDismissItem(item.id),
            child: compact
                ? _CompactHalfRow(
                    key: ValueKey('home_header_item_${item.id}'),
                    item: item,
                    showFeatureTag: spec.showFeatureTags,
                    rimColor: spec.rimColor,
                    onTap: () => onTapItem(item),
                  )
                : _HeaderFeedRow(
                    key: ValueKey('home_header_item_${item.id}'),
                    item: item,
                    showFeatureTag: spec.showFeatureTags,
                    rimColor: spec.rimColor,
                    onTap: () => onTapItem(item),
                  ),
          ),
        ],
        if (spec.moreCount > 0 && spec.onMore != null) ...[
          Container(
            height: 1,
            color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.5),
          ),
          InkWell(
            onTap: spec.onMore,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 13,
                vertical: compact ? 6 : 7,
              ),
              child: Text(
                compact
                    ? '+${spec.moreCount} more ›'
                    : 'Show ${spec.moreCount} more ›',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: CalmBluePalette.glassStatusLive,
                  fontSize: compact ? 10.6 : 11.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ultra-compact row designed for 50/50 split half-width cards: title + amount
/// on top, subtitle + tiny pill underneath so titles never truncate to 4 chars.
class _CompactHalfRow extends StatelessWidget {
  const _CompactHalfRow({
    super.key,
    required this.item,
    required this.showFeatureTag,
    required this.rimColor,
    required this.onTap,
  });

  final HeaderFeedItem item;
  final bool showFeatureTag;
  final Color rimColor;
  final VoidCallback onTap;

  Color _toneColor() => switch (item.tone) {
    HeaderItemTone.urgent => CalmBluePalette.glassStatusUrgent,
    HeaderItemTone.pending => CalmBluePalette.glassStatusPending,
    HeaderItemTone.live => CalmBluePalette.glassStatusLive,
    HeaderItemTone.positive => CalmBluePalette.glassStatusReady,
    HeaderItemTone.mind => CalmBluePalette.glassStatusMind,
    HeaderItemTone.neutral => CalmBluePalette.glassHeaderInkSoft,
  };

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final tint = _toneColor();
    final sub = showFeatureTag
        ? '${item.featureTag} · ${item.subtitle}'
        : item.subtitle;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 9, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: tint,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: ink,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ),
                if (item.trailingText != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    item.trailingText!,
                    maxLines: 1,
                    style: AscentTextStyles.tabular(AscentTextStyles.meta)
                        .copyWith(
                          color: item.tone == HeaderItemTone.positive
                              ? CalmBluePalette.glassStatusReady
                              : ink,
                          fontSize: 11.4,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.meta.copyWith(
                      color: soft,
                      fontSize: 10.3,
                      height: 1.1,
                    ),
                  ),
                ),
                if (item.trailingText == null && item.actionLabel != null) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent.withValues(
                              alpha: 0.18,
                            )
                          : CalmBluePalette.glassHeaderTileActive,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: item.tone == HeaderItemTone.urgent
                            ? CalmBluePalette.glassStatusUrgent.withValues(
                                alpha: 0.45,
                              )
                            : rimColor.withValues(alpha: 0.5),
                        width: 0.7,
                      ),
                    ),
                    child: Text(
                      item.actionLabel!,
                      maxLines: 1,
                      style: AscentTextStyles.meta.copyWith(
                        color: item.tone == HeaderItemTone.urgent
                            ? CalmBluePalette.glassStatusUrgent
                            : ink,
                        fontSize: 9.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderFeedRow extends StatelessWidget {
  const _HeaderFeedRow({
    super.key,
    required this.item,
    required this.showFeatureTag,
    required this.rimColor,
    required this.onTap,
  });

  final HeaderFeedItem item;
  final bool showFeatureTag;
  final Color rimColor;
  final VoidCallback onTap;

  Color _toneColor() => switch (item.tone) {
    HeaderItemTone.urgent => CalmBluePalette.glassStatusUrgent,
    HeaderItemTone.pending => CalmBluePalette.glassStatusPending,
    HeaderItemTone.live => CalmBluePalette.glassStatusLive,
    HeaderItemTone.positive => CalmBluePalette.glassStatusReady,
    HeaderItemTone.mind => CalmBluePalette.glassStatusMind,
    HeaderItemTone.neutral => CalmBluePalette.glassHeaderInkSoft,
  };

  IconData _leadingIcon() {
    if (item.txCategory != null) return categoryIcon(item.txCategory!);
    return switch (item.actionKind) {
      HeaderActionKind.openFocus => AppIcons.timer,
      HeaderActionKind.takeDose ||
      HeaderActionKind.openCareMedicine => AppIcons.medication,
      HeaderActionKind.addWater => AppIcons.waterDrop,
      HeaderActionKind.openReminders => AppIcons.alarm,
      HeaderActionKind.openMoneyBills => AppIcons.repeat,
      HeaderActionKind.openMoneyReview ||
      HeaderActionKind.openMoneyVerify ||
      HeaderActionKind.openMoneyDispute => AppIcons.errorOutline,
      HeaderActionKind.openMoneySort => AppIcons.receiptLong,
      HeaderActionKind.openMoney ||
      HeaderActionKind.openPayment => AppIcons.accountBalanceWallet,
      HeaderActionKind.openThought => AppIcons.lightbulbOutline,
      HeaderActionKind.openPromises => AppIcons.autoAwesome,
      HeaderActionKind.openThings || HeaderActionKind.openTask =>
        item.tone == HeaderItemTone.positive
            ? AppIcons.checkCircleOutline
            : AppIcons.checklist,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final tint = _toneColor();
    final sub = showFeatureTag
        ? '${item.featureTag} · ${item.subtitle}'
        : item.subtitle;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 11, 7),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(_leadingIcon(), size: 14.5, color: tint),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.18,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: soft,
                        fontSize: 11.1,
                        height: 1.12,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.trailingText != null) ...[
                const SizedBox(width: 8),
                Text(
                  item.trailingText!,
                  maxLines: 1,
                  style: AscentTextStyles.tabular(AscentTextStyles.meta)
                      .copyWith(
                        color: item.tone == HeaderItemTone.positive
                            ? CalmBluePalette.glassStatusReady
                            : ink,
                        fontSize: 12.4,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ] else if (item.actionLabel != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: item.tone == HeaderItemTone.urgent
                        ? CalmBluePalette.glassStatusUrgent.withValues(
                            alpha: 0.18,
                          )
                        : CalmBluePalette.glassHeaderTileActive,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent.withValues(
                              alpha: 0.5,
                            )
                          : rimColor.withValues(alpha: 0.6),
                      width: 0.9,
                    ),
                  ),
                  child: Text(
                    item.actionLabel!,
                    maxLines: 1,
                    style: AscentTextStyles.meta.copyWith(
                      color: item.tone == HeaderItemTone.urgent
                          ? CalmBluePalette.glassStatusUrgent
                          : ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact parallel Stats window shown ONLY once all live notifications/cards
/// are cleared or there are none right now.
class _EmptyStatsWindow extends StatelessWidget {
  const _EmptyStatsWindow({
    required this.rimColor,
    required this.hasThings,
    required this.thingsDone,
    required this.thingsTotal,
    required this.hasCare,
    required this.waterMl,
    required this.waterGoal,
    required this.hasFocus,
    required this.focusMinutes,
    required this.hasMoney,
    required this.spentToday,
    required this.canRestore,
    required this.onRestore,
  });

  final Color rimColor;
  final bool hasThings;
  final int thingsDone;
  final int thingsTotal;
  final bool hasCare;
  final int waterMl;
  final int waterGoal;
  final bool hasFocus;
  final int focusMinutes;
  final bool hasMoney;
  final double spentToday;
  final bool canRestore;
  final VoidCallback onRestore;

  String _compactLiters(int ml) {
    if (ml <= 0) return '0L';
    final l = ml / 1000;
    return l == l.roundToDouble()
        ? '${l.round()}L'
        : '${l.toStringAsFixed(1)}L';
  }

  String _compactRupees(double v) {
    if (v <= 0) return '₹0';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}k';
    return '₹${v.round()}';
  }

  @override
  Widget build(BuildContext context) {
    final cells = <({String label, String value, String route, Color color})>[
      if (hasThings)
        (
          label: 'Tasks',
          value: thingsTotal == 0 ? '0' : '$thingsDone/$thingsTotal',
          route: AscentTabs.things,
          color: CalmBluePalette.glassHeaderInk,
        ),
      if (hasCare)
        (
          label: 'Water',
          value: '${_compactLiters(waterMl)}/${_compactLiters(waterGoal)}',
          route: '/hydration',
          color: CalmBluePalette.glassStatusLive,
        ),
      if (hasFocus)
        (
          label: 'Focus',
          value: '${focusMinutes}m',
          route: '/focus',
          color: CalmBluePalette.glassStatusMind,
        ),
      if (hasMoney)
        (
          label: 'Today',
          value: _compactRupees(spentToday),
          route: '/money',
          color: CalmBluePalette.glassHeaderInk,
        ),
    ];

    return Container(
      key: const ValueKey('home_header_empty_state'),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: rimColor.withValues(alpha: 0.65), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 7),
            child: Row(
              children: [
                Icon(
                  AppIcons.checkCircleOutline,
                  size: 13.5,
                  color: CalmBluePalette.glassStatusReady,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'ALL CAUGHT UP',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: CalmBluePalette.glassHeaderInkMuted,
                      fontSize: 10,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                if (canRestore)
                  InkWell(
                    key: const ValueKey('home_header_restore'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: onRestore,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Show updates',
                        style: AscentTextStyles.meta.copyWith(
                          color: CalmBluePalette.glassStatusLive,
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (cells.isNotEmpty) ...[
            Container(
              height: 1,
              color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.65),
            ),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, cell) in cells.indexed) ...[
                    if (i > 0)
                      Container(
                        width: 1,
                        color: CalmBluePalette.glassHeaderRimDark.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          AscentHaptics.selectionClick();
                          context.open(cell.route);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 9,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                cell.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AscentTextStyles.tabular(
                                      AscentTextStyles.meta,
                                    ).copyWith(
                                      color: cell.color,
                                      fontSize: 13.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                cell.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: CalmBluePalette.glassHeaderInkSoft,
                                  fontSize: 10.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryFilterStrip extends StatelessWidget {
  const _CategoryFilterStrip({
    required this.tabs,
    required this.selected,
    required this.feed,
    required this.rimColor,
    required this.onSelect,
  });

  final List<HeaderFeedCategory> tabs;
  final HeaderFeedCategory selected;
  final HomeHeaderFeed feed;
  final Color rimColor;
  final ValueChanged<HeaderFeedCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (final (i, tab) in tabs.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Builder(
              builder: (_) {
                final active = tab == selected;
                final dotColor = switch (tab) {
                  HeaderFeedCategory.urgent =>
                    CalmBluePalette.glassStatusUrgent,
                  HeaderFeedCategory.live => CalmBluePalette.glassStatusLive,
                  HeaderFeedCategory.money when feed.moneyHasAction =>
                    CalmBluePalette.glassStatusPending,
                  _ => null,
                };
                final count = tab == HeaderFeedCategory.urgent
                    ? feed.urgent.length
                    : null;
                return InkWell(
                  key: ValueKey('home_header_filter_${tab.name}'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onSelect(tab),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? CalmBluePalette.glassHeaderTileActive
                          : CalmBluePalette.glassHeaderTileIdle,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active
                            ? (dotColor ?? rimColor).withValues(alpha: 0.72)
                            : rimColor.withValues(alpha: 0.38),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (dotColor != null) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          count != null ? '${tab.label} · $count' : tab.label,
                          maxLines: 1,
                          style: AscentTextStyles.meta.copyWith(
                            color: active ? ink : soft,
                            fontSize: 11.4,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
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
        const AscentLogo(
          key: ValueKey('home_brand_mark'),
          size: 32,
          borderRadius: 9,
          showShadow: false,
        ),
        const SizedBox(width: 8),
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

/// Rich, bordered Travel card inside the Home header.
class _InformativeTravelHeaderCard extends StatelessWidget {
  const _InformativeTravelHeaderCard({
    required this.rimColor,
    required this.trip,
    required this.pendingSummary,
    required this.itinerary,
    required this.bookings,
    required this.isLive,
    required this.now,
    required this.onOpen,
    required this.onDismiss,
  });

  final Color rimColor;
  final TripView trip;
  final TripPendingSummary pendingSummary;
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
    final tripDays = trip.trip.startDay == null
        ? 0
        : (trip.trip.endDay == null
              ? 1
              : (calendarDays(trip.trip.startDay!, trip.trip.endDay!) + 1)
                    .clamp(1, 366));
    final count = trip.people.length;
    final isIntl = itinerary?.isInternational ?? false;
    final meta = [
      if (dates != null && dates.isNotEmpty)
        tripDays > 0
            ? '$dates ($tripDays ${tripDays == 1 ? 'day' : 'days'})'
            : dates,
      if (count == 1) 'Just you' else if (count > 1) '$count going',
      if (isIntl) 'Intl',
    ].join(' · ');
    final routeLine =
        itinerary != null &&
            itinerary!.routeCities.length >= 2 &&
            itinerary!.routeLine.toLowerCase() != trip.trip.name.toLowerCase()
        ? itinerary!.routeLine
        : null;
    final billCount = trip.expenses.where((e) => e.kind == 'expense').length;
    final docCount = bookings
        .where((b) => !b.cancelled && isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final pdfCount = bookings
        .where((b) => !b.cancelled && !isDocBooking(b) && b.files.isNotEmpty)
        .length;
    final summaryParts = <String>[
      if (billCount > 0)
        '${rupees(trip.total)} ($billCount ${billCount == 1 ? 'bill' : 'bills'})'
      else
        'No bills yet',
      '$pdfCount ${pdfCount == 1 ? 'PDF' : 'PDFs'}',
      if (docCount > 0) '$docCount ${docCount == 1 ? 'doc' : 'docs'}',
    ];
    final resume = resolveTripResume(
      trip: trip,
      bookings: bookings,
      itinerary: itinerary,
      isLive: isLive,
    );
    final pending = !isLive && !pendingSummary.allClear;
    final badgeText = isLive
        ? 'Live'
        : pending
        ? '${pendingSummary.totalPending} left'
        : 'Ready';
    final badgeColor = isLive
        ? CalmBluePalette.glassStatusLive
        : pending
        ? CalmBluePalette.glassStatusPending
        : CalmBluePalette.glassStatusReady;

    return InkWell(
      key: const ValueKey('home_header_travel_card'),
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(18),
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
                        : 'TRIP · ${(tripWhenShort(trip, now) ?? 'PLANNED').toUpperCase()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 10.2,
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
                      fontSize: 10,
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
            const SizedBox(height: 4),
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
                          fontSize: 15.2,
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
                            fontSize: 11.2,
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: ink.withValues(alpha: 0.88),
                            fontSize: 11.8,
                            fontWeight: FontWeight.w500,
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
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (!isLive && resume.badges.isNotEmpty) ...[
              const SizedBox(height: 6),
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
                            ? CalmBluePalette.glassStatusReady.withValues(
                                alpha: 0.16,
                              )
                            : b.skipped
                            ? CalmBluePalette.glassHeaderTileIdle
                            : CalmBluePalette.glassStatusPending.withValues(
                                alpha: 0.12,
                              ),
                        borderRadius: BorderRadius.circular(6),
                        border: b.skipped
                            ? Border.all(
                                color: rimColor.withValues(alpha: 0.35),
                                width: 0.8,
                              )
                            : null,
                      ),
                      child: Text(
                        b.done
                            ? '${b.label} ✓'
                            : b.skipped
                            ? '${b.label} · ${b.label == 'Hotel' ? 'Own stay' : 'Skipped'}'
                            : '${b.label} pending',
                        style: AscentTextStyles.meta.copyWith(
                          color: b.done
                              ? CalmBluePalette.glassStatusReady
                              : b.skipped
                              ? soft
                              : CalmBluePalette.glassStatusPending,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Text(
              summaryParts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: soft,
                fontSize: 11.4,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                _TripCardActionPill(
                  icon: AppIcons.add,
                  label: 'Bill',
                  rimColor: rimColor,
                  onTap: () => showBillSheet(context, tripId: trip.id),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.description,
                  label: 'Docs',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/docs?id=${trip.id}'),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.ticket,
                  label: 'Bookings',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/bookings?id=${trip.id}'),
                ),
                const SizedBox(width: 6),
                _TripCardActionPill(
                  icon: AppIcons.checklist,
                  label: 'Checklist',
                  rimColor: rimColor,
                  onTap: () => context.open('/travel/checklist?id=${trip.id}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TripCardActionPill extends StatelessWidget {
  const _TripCardActionPill({
    required this.icon,
    required this.label,
    required this.rimColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color rimColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6.5, horizontal: 4),
          decoration: BoxDecoration(
            color: CalmBluePalette.glassHeaderTileIdle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: rimColor.withValues(alpha: 0.48),
              width: 0.9,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: ink),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Slim unified **“Back to it”** resume strip placed inside the Home header
/// card — covers external media (48h) + Library docs (7d, with progress) +
/// paused Focus sessions, with per-item dismiss & Pin.
class _HeaderBackToItCard extends StatelessWidget {
  const _HeaderBackToItCard({
    required this.rimColor,
    required this.item,
    required this.extraCount,
    required this.ago,
    required this.onResume,
    required this.onOpenAll,
    required this.onLongPress,
    required this.onDismiss,
  });

  final Color rimColor;
  final ContinueItem item;
  final int extraCount;
  final String ago;
  final VoidCallback onResume;
  final VoidCallback onOpenAll;
  final VoidCallback onLongPress;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    final muted = CalmBluePalette.glassHeaderInkMuted;
    final icon = switch (item.kind) {
      ContinueKind.media => AppIcons.playArrow,
      ContinueKind.library => AppIcons.menuBook,
      ContinueKind.focus => AppIcons.timer,
    };
    final actionLabel = item.kind == ContinueKind.media ? 'Resume' : 'Open';
    final eyebrow = [
      'BACK TO IT',
      if (item.pinned) 'PINNED',
      ago.toUpperCase(),
      if (extraCount > 0) '+$extraCount MORE',
    ].join(' · ');

    return InkWell(
      key: const ValueKey('home_header_back_to_it'),
      borderRadius: BorderRadius.circular(18),
      onTap: extraCount > 0 ? onOpenAll : onResume,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: rimColor.withValues(alpha: 0.65), width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileActive,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: ink),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: muted,
                      fontSize: 9.6,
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
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (item.subtitle.isNotEmpty)
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: soft,
                        fontSize: 11.2,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onResume,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4.5,
                ),
                decoration: BoxDecoration(
                  color: CalmBluePalette.glassHeaderTileActive,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: rimColor.withValues(alpha: 0.6),
                    width: 1,
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: AscentTextStyles.meta.copyWith(
                    color: ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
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

/// Crisp, 1-tap quick data entry strip sitting directly inside the Home header:
/// opens the shared global Capture sheet or the interactive Buddy check-in.
class _QuickEntryStrip extends StatelessWidget {
  const _QuickEntryStrip({
    required this.rimColor,
    required this.onQuickCapture,
    required this.onCheckIn,
  });

  final Color rimColor;
  final VoidCallback onQuickCapture;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Quick log anything',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('home_quick_capture_bar'),
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                AscentHaptics.selectionClick();
                onQuickCapture();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: CalmBluePalette.glassHeaderPanelFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: rimColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        AppIcons.addCircleOutline,
                        size: 17,
                        color: CalmBluePalette.glassStatusLive,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Log spend, task or note…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: CalmBluePalette.glassHeaderInkSoft,
                            fontSize: 12.6,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: 'Open morning check-in',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('home_quick_checkin_btn'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              AscentHaptics.selectionClick();
              onCheckIn();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, maxWidth: 152),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: CalmBluePalette.glassHeaderTileActive,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: rimColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      AppIcons.sparkleFill,
                      size: 15,
                      color: CalmBluePalette.glassStatusPending,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Check-in',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: CalmBluePalette.glassHeaderInk,
                          fontSize: 12.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
