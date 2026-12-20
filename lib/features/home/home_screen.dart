import 'dart:async';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import 'widgets/home_content_transition.dart';
import '../../core/providers/local_day_provider.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../app/theme/surface_tokens.dart';

import 'package:flutter/rendering.dart'
    show
        RenderSliver,
        RenderSliverMultiBoxAdaptor,
        ScrollCacheExtent,
        SliverMultiBoxAdaptorParentData;
import 'package:flutter/material.dart';

import 'widgets/home_continue_row.dart';
import '../tour/feature_tour.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/providers/home_layout_provider.dart';
import '../../core/features/feature_registry.dart';
import 'widgets/home_unlock_next_card.dart';
import 'daily_checkin_card.dart';
import '../../core/providers/time_tracking_provider.dart';
import '../../core/streak/study_streak_provider.dart';
import '../capture/capture_sheet.dart';
import 'v7/home_airy.dart';
import 'v7/home_header_v7.dart';
import 'v7/home_life_v7.dart';
import 'v7/home_promise_v7.dart';
import 'v7/home_things_v7.dart';
import 'v7/home_thoughts_v7.dart';
import 'v7/home_buddy_v7.dart';
import 'v7/home_wrap_up_v7.dart';
import 'widgets/home_section_menu.dart';
import 'widgets/home_pull_actions.dart';
import 'widgets/home_scroll_motion.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import 'widgets/home_feed_entrance.dart';
import '../vault/widgets/vault_home_preview.dart';
import 'widgets/planning_notification_handler.dart';
import 'widgets/welcome_back_card.dart';
import '../../core/travel/booking_providers.dart';
import '../travel/home_travel_card.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;

/// A focused daily workspace with distinct places for action, thought and life.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.notificationUri});
  final Uri? notificationUri;

  // Home uses the app's one theme. It used to wrap itself in a second,
  // separately animated theme, which made day/night switches flicker.
  @override
  Widget build(BuildContext context) =>
      _HomeContent(notificationUri: notificationUri);
}

class _HomeContent extends ConsumerStatefulWidget {
  const _HomeContent({this.notificationUri});
  final Uri? notificationUri;

  @override
  ConsumerState<_HomeContent> createState() => _HomeScreenState();
}

/// The welcome-back greeting is shown once per app launch, not on every visit
/// to the Home tab.
bool _welcomeBackShownThisLaunch = false;

class _HomeScreenState extends ConsumerState<_HomeContent>
    with WidgetsBindingObserver {
  final _homeScroll = ScrollController();

  /// The only things that follow the scroll: the header's motion, the
  /// compact bar's fade and its current tab. None of them rebuilds Home.
  final _headerOffset = ValueNotifier<double>(0);
  final _headerCollapse = ValueNotifier<double>(0);

  /// Sections the compact bar's tabs can jump to.
  static const _tabTitles = {
    'now': 'Now',
    'things': 'Things',
    'thoughts': 'Thoughts',
    'life': 'Life',
  };

  /// The tabs shown now: Now, then the jumpable sections in Home's order.
  List<String> _tabIds = const ['now', 'things', 'thoughts', 'life'];

  final _sectionKeys = {
    for (final id in _tabTitles.keys)
      if (id != 'now') id: GlobalKey(),
  };
  // The top card is in the header, always at the very start.
  final _sectionTops = <String, double>{'now': 0};
  final _tab = ValueNotifier<int>(0);

  /// Height of the compact bar below the top inset, so a jump lands the
  /// section just under it.
  static const _barHeight = 150.0;

  void _onScroll() {
    final offset = _homeScroll.offset;
    _headerOffset.value = HomeScrollMotion.clamp(offset);
    _headerCollapse.value = HomeScrollMotion.barOpacity(
      offset,
      headerHeight: _headerHeight,
    );
    // The last section whose top has passed under the bar.
    var current = 0;
    for (final (i, id) in _tabIds.indexed) {
      final top = _sectionTops[id];
      if (top != null && top - offset <= _barHeight + 24) current = i;
    }
    _tab.value = current;
  }

  final _headerKey = GlobalKey();
  double _headerHeight = 480;

  /// Notes where each section starts. Runs only when the list's size
  /// changed (a section was built, grew, moved or went), never per frame.
  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final header = _headerKey.currentContext?.findRenderObject();
    if (header is RenderBox && header.hasSize) {
      _headerHeight = header.size.height;
    }
    for (final MapEntry(:key, :value) in _sectionKeys.entries) {
      final top = _scrollTop(value);
      if (top != null) _sectionTops[key] = top;
    }
    if (mounted && _homeScroll.hasClients) _onScroll();
    return false;
  }

  /// A section's top in scroll coordinates (the list's own layout offset,
  /// which stays right for sections scrolled away), or null before it has
  /// ever been laid out.
  double? _scrollTop(GlobalKey key) {
    RenderObject? node = key.currentContext?.findRenderObject();
    while (node != null && node.parent is! RenderSliverMultiBoxAdaptor) {
      node = node.parent;
    }
    final data = node?.parentData;
    final list = node?.parent;
    if (data is! SliverMultiBoxAdaptorParentData || list is! RenderSliver) {
      return null;
    }
    final top = data.layoutOffset;
    return top == null ? null : list.constraints.precedingScrollExtent + top;
  }

  void _jumpTo(int i) {
    if (!_homeScroll.hasClients) return;
    final id = _tabIds[i];
    final top = _sectionTops[id];
    // Not measured yet (never scrolled to): head for the end; it is
    // measured on the way.
    final target = (top == null ? double.infinity : top - _barHeight + 8).clamp(
      0.0,
      _homeScroll.position.maxScrollExtent,
    );
    _homeScroll.animateTo(
      target,
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 380,
      ),
      curve: Curves.easeOutCubic,
    );
  }

  /// How far past the screen Home builds its sections. It grows step by
  /// step once Home has settled, so every section is ready before the first
  /// fling reaches it, then goes back to normal (built sections stay).
  static const _buildAhead = 250.0;
  final _ahead = ValueNotifier<double>(_buildAhead);
  Timer? _aheadTimer;

  void _buildRestQuietly() {
    _aheadTimer = Timer(const Duration(milliseconds: 900), () {
      _aheadTimer = Timer.periodic(const Duration(milliseconds: 120), (timer) {
        if (!_homeScroll.hasClients) return;
        final position = _homeScroll.position;
        if (_ahead.value >= position.extentAfter) {
          timer.cancel();
          _ahead.value = _buildAhead;
        } else {
          _ahead.value += 400;
        }
      });
    });
  }

  int? _welcomeBackDays;
  bool _heavierModulesReady = false;

  /// The home-screen Capture widget opens Home with `mode=capture`.
  void _maybeCapture() {
    if (widget.notificationUri?.queryParameters['mode'] != 'capture') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showCaptureSheet(context);
    });
  }

  @override
  void didUpdateWidget(covariant _HomeContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notificationUri != widget.notificationUri) _maybeCapture();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _maybeCapture();
    _homeScroll.addListener(_onScroll);
    _buildRestQuietly();
    final daysAway = ref.read(daysSinceLastOpenProvider);
    if (!_welcomeBackShownThisLaunch && daysAway >= 2 && daysAway < 999) {
      _welcomeBackShownThisLaunch = true;
      _welcomeBackDays = daysAway;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _heavierModulesReady = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Home never opens pop-ups on entry (docs/PRODUCT.md §1): no daily welcome,
      // catch-up or celebration dialogs. Only a restore notice, and once,
      // right after onboarding, the guided tour of what is where.
      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      final preferences = ref.read(sharedPreferencesProvider);
      final notice = preferences.getString('ascent_restore_notice_v1');
      if (notice != null) {
        preferences.remove('ascent_restore_notice_v1');
        AscentSnackBar.show(
          context,
          message: notice,
          duration: const Duration(seconds: 8),
        );
      }
      if (preferences.getBool('ascent_quick_start_v1') == true &&
          preferences.getBool(featureTourSeenKey) != true) {
        _tourTimer = Timer(const Duration(milliseconds: 700), () {
          if (!mounted) return;
          startFeatureTour(
            context,
            steps: ascentTourSteps(ref.read(assistantNameProvider)),
            prefs: preferences,
          );
        });
      }
    });
  }

  Timer? _tourTimer;

  @override
  void dispose() {
    _tourTimer?.cancel();
    _aheadTimer?.cancel();
    _ahead.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _homeScroll.removeListener(_onScroll);
    _homeScroll.dispose();
    _headerOffset.dispose();
    _headerCollapse.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileStreamProvider);
    final layout = ref.watch(homeLayoutProvider);
    // Their order, with Travel first while a trip is close or under way.
    final shown =
        layout.shown.contains('travel') && ref.watch(travelComesFirstProvider)
        ? ['travel', ...layout.shown.where((id) => id != 'travel')]
        : layout.shown;
    _tabIds = [
      'now',
      for (final id in shown)
        if (_tabTitles.containsKey(id)) id,
    ];
    ref.watch(localHourProvider);

    final c = context.c;

    return Scaffold(
      backgroundColor: c.bg,
      extendBody: true,
      body: SafeArea(
        child: AscentBackdrop(
          tone: BackdropTone.homeWhite,
          child: Stack(
            children: [
              Positioned.fill(
                child: profileAsync.when(
                  skipLoadingOnReload: true,
                  skipLoadingOnRefresh: true,
                  skipError: true,
                  loading: () => const _HomeLoadingView(),
                  error: (err, _) {
                    debugPrint('Home profile load failed: $err');
                    return EmptyState(
                      icon: AppIcons.cloudOff,
                      title: "Couldn't load your Home",
                      subtitle:
                          'Something went wrong while loading. Please try again.',
                      actionLabel: 'Try again',
                      onAction: () => ref.invalidate(userProfileStreamProvider),
                    );
                  },
                  data: (profile) {
                    final isValidProfile = canEnterWorkspace(
                      profile,
                      ref.read(sharedPreferencesProvider),
                    );

                    if (!isValidProfile) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        final router = GoRouter.maybeOf(context);
                        if (router != null) {
                          router.go('/onboarding');
                        }
                      });
                      return const Center(
                        child: CupertinoActivityIndicator(
                          key: ValueKey('blockage_profile_indicator'),
                        ),
                      );
                    }

                    return HomePullActions(
                      onCapture: () => showCaptureSheet(context),
                      onRefresh: () async {
                        ref.invalidate(userProfileStreamProvider);
                        ref.invalidate(todayFocusTaskProvider);
                        ref.invalidate(currentStreakStreamProvider);
                        ref.invalidate(recentThoughtsStreamProvider);
                        ref.invalidate(latestHomeThoughtProvider);
                        ref.invalidate(todayActivitiesProvider);
                        ref.invalidate(studyStreakProvider);
                        ref.invalidate(allRemindersProvider);
                        ref.invalidate(dismissedTodayReminderIdsProvider);
                        await Future<void>.delayed(
                          const Duration(milliseconds: 500),
                        );
                      },
                      child: NotificationListener<ScrollMetricsNotification>(
                        onNotification: _onMetrics,
                        child: _HomeScrollView(
                          controller: _homeScroll,
                          ahead: _ahead,
                          slivers: [
                            SliverToBoxAdapter(
                              // Hello, now and rings, your apps.
                              child: Padding(
                                key: _headerKey,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.s16,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    // Room for the live pill above the card.
                                    SizedBox(
                                      height:
                                          MediaQuery.paddingOf(context).top +
                                          44,
                                    ),
                                    // One card from the top: the hello, what
                                    // to do now, then the day in numbers.
                                    HomeTopCardMotion(
                                      offset: _headerOffset,
                                      child: TourTarget(
                                        id: 'home_summary',
                                        child: HomeNowPanel(
                                          header: HomeMasthead(
                                            name: profile?.name ?? '',
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Your features, small, in one strip.
                                    if (shown.contains('apps')) ...[
                                      const SizedBox(height: AppSpace.s12),
                                      const HomeSectionMenu(
                                        id: 'apps',
                                        child: HomeAppRow(),
                                      ),
                                    ],
                                    const SizedBox(height: AppSpace.s16),
                                  ],
                                ),
                              ),
                            ),
                            // Each section paints on its own layer (the
                            // sliver list adds the boundaries) and stays
                            // built once seen: rebuilt ones start empty until
                            // their data streams back, and the list jumps
                            // when they grow (the shake near Promises).
                            SliverList.list(
                              children: _keptAlive([
                                // Back after 2+ days: what was missed, folded
                                // into one card until it is opened.
                                if (_welcomeBackDays != null)
                                  WelcomeBackCard(
                                    days: _welcomeBackDays!,
                                    name: profile?.name ?? '',
                                    onClose: () =>
                                        setState(() => _welcomeBackDays = null),
                                  ),

                                // Home's cards in the person's order (Your Home).
                                for (final (i, id) in shown.indexed)
                                  ?_section(id, i),

                                PlanningNotificationHandler(
                                  uri: widget.notificationUri,
                                ),

                                if (shown.isEmpty)
                                  EmptyState(
                                    icon: AppIcons.dashboardCustomize,
                                    title: 'Make this space yours',
                                    subtitle:
                                        'Choose the cards you want to see each day.',
                                    actionLabel: 'Choose cards',
                                    onAction: () =>
                                        context.push('/home-layout'),
                                  ),

                                // Suggests the next feature; comes and goes.
                                const HomeUnlockNextCard(),

                                Center(
                                  child: AscentButton.ghost(
                                    key: const ValueKey('home_customize'),
                                    onPressed: () =>
                                        context.push('/home-layout'),
                                    icon: AppIcons.tune,
                                    label: 'Customize Home',
                                  ),
                                ),

                                // Scroll bottom padding = bottom nav height (64) + safe-area inset + 16
                                SizedBox(
                                  height:
                                      64 +
                                      MediaQuery.paddingOf(context).bottom +
                                      16,
                                ),
                              ]),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _headerCollapse,
                  builder: (context, value, _) {
                    if (value <= 0 || profileAsync.value == null) {
                      return const SizedBox.shrink();
                    }
                    return IgnorePointer(
                      ignoring: value < .8,
                      child: ExcludeSemantics(
                        excluding: value < .8,
                        child: Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, -8 * (1 - value)),
                            child: ValueListenableBuilder<int>(
                              valueListenable: _tab,
                              builder: (context, tab, _) => HomeCompactBar(
                                tabs: [
                                  for (final id in _tabIds) _tabTitles[id]!,
                                ],
                                current: tab,
                                onTab: _jumpTo,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              // The live pill: next thing's countdown or a running timer.
              if (profileAsync.value != null)
                const Positioned(
                  top: 8,
                  left: 0,
                  right: 0,
                  child: Center(child: HomeLivePill()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// One of Home's cards, or null when it has nothing to show right now.
  /// Keys follow the section, so a card keeps its state when it moves.
  Widget? _section(String id, int index) {
    Widget entrance(Widget child) => HomeSectionMenu(
      id: id,
      child: HomeFeedEntrance(index: index + 1, child: child),
    );
    Widget module(Widget child) => entrance(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: HomeContentTransition(child: child),
      ),
    );
    final jumpKey = _sectionKeys[id];
    final Widget? card = switch (id) {
      'buddy' => entrance(const HomeBuddySection()),
      'wrapup' => entrance(const HomeWrapUpSection()),
      'things' => entrance(const HomeThingsSection()),
      'thoughts' => entrance(const HomeThoughtsSection()),
      'life' => entrance(
        const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [HomeLifeSection(), HomeContinueRow()],
        ),
      ),
      'promises' => entrance(const HomePromiseSection()),
      'travel' => entrance(const HomeTravelCard()),
      'checkin'
          when _heavierModulesReady && ref.watch(localHourProvider) >= 17 =>
        module(const DailyCheckInCard()),
      'vault'
          when _heavierModulesReady &&
              ref
                  .watch(unlockedFeaturesProvider)
                  .contains(AscentFeature.vault) =>
        module(const VaultHomePreview()),
      _ => null,
    };
    if (card == null) return null;
    return KeyedSubtree(
      key: jumpKey ?? ValueKey('home_section_$id'),
      child: card,
    );
  }
}

/// Home's scroll view. A change of [ahead] rebuilds only this shell; the
/// slivers inside stay the same.
class _HomeScrollView extends StatelessWidget {
  const _HomeScrollView({
    required this.controller,
    required this.ahead,
    required this.slivers,
  });
  final ScrollController controller;
  final ValueNotifier<double> ahead;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: ahead,
    builder: (context, pixels, _) => CustomScrollView(
      key: const ValueKey('home_scroll'),
      controller: controller,
      scrollCacheExtent: ScrollCacheExtent.pixels(pixels),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: slivers,
    ),
  );
}

class _HomeLoadingView extends StatelessWidget {
  const _HomeLoadingView();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpace.s24),
      children: [
        SkeletonShimmer.card(
          height: MediaQuery.textScalerOf(context).scale(14) > 21 ? 420 : 260,
        ),
        const SizedBox(height: 20),
        SkeletonShimmer.card(height: 180),
        const SizedBox(height: 20),
        SkeletonShimmer.card(height: 132),
        const SizedBox(height: 24),
        SkeletonShimmer.card(height: 180),
        const SizedBox(height: 24),
        SkeletonShimmer.card(height: 90),
      ],
    );
  }
}

List<Widget> _keptAlive(List<Widget> children) => [
  for (final c in children)
    _KeepAlive(key: c.key == null ? null : ValueKey(c.key), child: c),
];

/// Keeps a Home section's state (and its data) while it is off-screen.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({super.key, required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
