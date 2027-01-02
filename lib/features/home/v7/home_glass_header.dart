import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../../../core/providers/time_tracking_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/streak/study_streak_provider.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/travel/trip_resume.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../../buddy/buddy_pulse_card.dart';
import '../../money/money_act_today_screen.dart';
import '../../money/money_leaving.dart';
import '../../money/money_more_screens.dart'
    show MoneySubscriptionsScreen, pushMoney;
import '../../money/money_payment_screen.dart';
import '../../money/money_review.dart' show MoneyReviewScreen;
import '../../money/money_sort_screen.dart' show MoneySortScreen;
import '../../money/money_verify_screen.dart';
import '../../../core/travel/trip_checklist_engine.dart';
import '../../medicine/medicine_today.dart' show dueDoses;
import '../model/home_day_provider.dart';
import 'home_header_chrome.dart';
import 'home_header_continue.dart';
import 'home_header_dismissed.dart';
import 'home_header_feed.dart';
import 'home_header_sections.dart';
import 'home_header_stats.dart';
import 'home_header_trip.dart';
import 'home_header_v7.dart';
import 'home_momentum_hero.dart';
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
        child: InformativeTravelHeaderCard(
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
        child: HeaderBackToItCard(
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

    // Home v12: Live Tri-Metric Momentum Ring + Dynamic Context Capsule.
    final careMoments = <String, List<MedicineLog>>{};
    for (final l in activeLogs) {
      (careMoments[l.timeSlot] ??= []).add(l);
    }
    final careDone = careMoments.values
        .where((g) => g.every((d) => d.isTaken))
        .length;
    final careTotal = careMoments.length;
    final dueNowCount = hasCare ? dueDoses(activeLogs, now).length : 0;
    final openTasks = nonDose
        .where((a) => a.status != TodayActivityStatus.done)
        .toList();

    final (
      String ctxEyebrow,
      String ctxTitle,
      String ctxSubtitle,
      Color ctxAccent,
      VoidCallback ctxOnTap,
    ) = liveSession.session != null && liveSession.running
        ? (
            'LIVE FOCUS',
            'Focus session running',
            'Tap to return to timer',
            CalmBluePalette.glassStatusLive,
            () => context.open('/focus'),
          )
        : dueNowCount > 0
        ? (
            'DUE NOW · CARE',
            dueNowCount == 1 ? '1 medicine due' : '$dueNowCount medicines due',
            'Tap to review & log',
            CalmBluePalette.glassStatusUrgent,
            () => context.open('/medicine'),
          )
        : openTasks.isNotEmpty
        ? (
            'NEXT UP · PLAN',
            openTasks.first.title,
            openTasks.length == 1
                ? '1 task left today'
                : '${openTasks.length} tasks left today',
            CalmBluePalette.glassStatusReady,
            () => context.open('/your-plans'),
          )
        : (
            'TODAY',
            'Clear runway ahead',
            'Tap to plan your day & meals',
            CalmBluePalette.glassStatusPending,
            () => context.open('/your-plans'),
          );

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
                    painter: ChromaticGlassPainter(
                      t: _aurora.value,
                      dark: appDark,
                      period: dayPeriodAt(now),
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
                  GlassTopBar(initial: first.isEmpty ? null : first[0]),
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
                  const SizedBox(height: 12),
                  HomeMomentumHero(
                    planDone: thingsDone,
                    planTotal: nonDose.length,
                    waterMl: waterMl,
                    waterGoalMl: waterGoal,
                    careDone: careDone,
                    careTotal: careTotal,
                    showCare: hasCare,
                    contextEyebrow: ctxEyebrow,
                    contextTitle: ctxTitle,
                    contextSubtitle: ctxSubtitle,
                    contextAccent: ctxAccent,
                    onTapContext: ctxOnTap,
                    onTapRing: () => context.open('/your-plans'),
                  ),
                  if (occasionVisible) ...[
                    const SizedBox(height: 10),
                    HomeOccasionBanner(
                      occasion: occasion,
                      onAction: () => context.open(occasion.actionRoute),
                      onDismiss: () => _dismissIds(['occasion:${occasion.id}']),
                    ),
                  ],
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (availableTabs.length >= 3) ...[
                          const SizedBox(height: 10),
                          CategoryFilterStrip(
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
                          EmptyStatsWindow(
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

  List<HeaderSectionSpec> _buildSectionSpecs({
    required HomeHeaderFeed feed,
    required Color rimColor,
  }) {
    final specs = <HeaderSectionSpec>[];

    if (feed.urgent.isNotEmpty) {
      final shown = feed.urgent.take(2).toList();
      specs.add(
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
        HeaderSectionSpec(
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
            PairedSectionCard(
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
            HeaderSectionCard(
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
          HeaderSectionCard(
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

    final spec = HeaderSectionSpec(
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
    return HeaderSectionCard(
      key: ValueKey(spec.keyName),
      spec: spec,
      compact: false,
      onTapItem: _handleItemAction,
      onDismissItem: (id) => _dismissIds([id]),
      onDismissSection: () => _dismissIds(spec.allIds),
    );
  }
}
