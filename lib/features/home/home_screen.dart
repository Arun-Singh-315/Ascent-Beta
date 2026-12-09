import 'dart:async';
import 'package:ascent/shared/widgets/ascent_snack_bar.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import '../../core/theme/app_colors.dart';
import 'widgets/home_content_transition.dart';
import 'widgets/home_reveal.dart';
import '../../core/providers/local_day_provider.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../app/theme/surface_tokens.dart';

import 'package:flutter/rendering.dart'
    show RenderSliverMultiBoxAdaptor, SliverMultiBoxAdaptorParentData;
import 'package:flutter/material.dart';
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
import '../capture/capture_card.dart';
import '../capture/capture_sheet.dart';
import '../rituals/home_ritual_row.dart';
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
import '../../shared/widgets/ascent_backdrop.dart';
import 'widgets/home_feed_entrance.dart';
import '../vault/widgets/vault_home_preview.dart';
import 'widgets/planning_notification_handler.dart';
import 'widgets/welcome_back_banner.dart';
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
  final _headerKey = GlobalKey();
  final _headerCollapse = ValueNotifier<double>(0);
  double _expandedHeaderHeight = 280;

  /// Sections the compact bar's tabs can jump to.
  static const _tabTitles = {
    'now': 'Now',
    'things': 'Things',
    'thoughts': 'Thoughts',
    'life': 'Life',
  };

  /// The tabs shown now: Now, then the jumpable sections in Home's order.
  List<String> _tabIds = const ['now', 'things', 'thoughts', 'life'];

  /// Home's quick capture bar, hidden until its place is decided.
  static const _showCapture = false;

  final _sectionKeys = {for (final id in _tabTitles.keys) id: GlobalKey()};
  final _sectionTops = <String, double>{};
  final _tab = ValueNotifier<int>(0);

  /// Height of the compact bar below the top inset, so a jump lands the
  /// section just under it.
  static const _barHeight = 150.0;

  void _updateCompactHeader() {
    final render = _headerKey.currentContext?.findRenderObject();
    if (render is RenderBox && render.hasSize) {
      _expandedHeaderHeight = render.size.height;
    }
    if (!_homeScroll.hasClients) return;
    final start = (_expandedHeaderHeight - 120).clamp(0.0, double.infinity);
    final value = ((_homeScroll.offset - start) / 80).clamp(0.0, 1.0);
    if (_headerCollapse.value != value) _headerCollapse.value = value;
    // Scroll-spy: the last section whose top has passed under the bar.
    // Children laid out by this scroll only get their real offsets after
    // the frame, so look once more then.
    if (!_spyAgainScheduled) {
      _spyAgainScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _spyAgainScheduled = false;
        if (mounted) _spy();
      });
    }
    _spy();
  }

  bool _spyAgainScheduled = false;

  /// Tops are remembered because the list drops boxes far off-screen.
  void _spy() {
    if (!_homeScroll.hasClients) return;
    final offset = _homeScroll.offset;
    for (final MapEntry(:key, :value) in _sectionKeys.entries) {
      final top = _scrollTop(value);
      if (top != null) _sectionTops[key] = top;
    }
    var current = 0;
    for (final (i, id) in _tabIds.indexed) {
      final top = _sectionTops[id];
      if (top != null && top - offset <= _barHeight + 24) current = i;
    }
    if (_tab.value != current) _tab.value = current;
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
    return data is SliverMultiBoxAdaptorParentData ? data.layoutOffset : null;
  }

  void _jumpTo(int i) {
    if (!_homeScroll.hasClients) return;
    final id = _tabIds[i];
    final top = _scrollTop(_sectionKeys[id]!) ?? _sectionTops[id];
    // Not measured yet (never scrolled to): head for the end; the spy
    // measures it on the way.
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
    _homeScroll.addListener(_updateCompactHeader);
    final daysAway = ref.read(daysSinceLastOpenProvider);
    if (!_welcomeBackShownThisLaunch && daysAway >= 3 && daysAway < 999) {
      _welcomeBackShownThisLaunch = true;
      _welcomeBackDays = daysAway;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _heavierModulesReady = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Home never opens pop-ups on entry (CLAUDE.md §1): no daily welcome,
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
    WidgetsBinding.instance.removeObserver(this);
    _homeScroll.removeListener(_updateCompactHeader);
    _homeScroll.dispose();
    _headerCollapse.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileStreamProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateCompactHeader();
    });
    final layout = ref.watch(homeLayoutProvider);
    final shown = layout.shown;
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
                      child: ListView(
                        key: const ValueKey('home_scroll'),
                        controller: _homeScroll,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.zero,
                        // Sections stay built once seen: rebuilt ones start
                        // empty until their data streams back, and the list
                        // jumps when they grow (the shake near Promises).
                        children: _keptAlive([
                          // Hello, the add pill, your apps, now and rings.
                          KeyedSubtree(
                            key: _headerKey,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.s16,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  HomeMasthead(name: profile?.name ?? ''),
                                  const SizedBox(height: AppSpace.s16),
                                  // One pill to add anything or ask.
                                  if (_showCapture)
                                    const CaptureCard(bar: true)
                                  else
                                    const HomeAskPill(),
                                  const SizedBox(height: AppSpace.s24),
                                  // Your features as soft 3D icons.
                                  if (shown.contains('apps')) ...[
                                    const HomeSectionMenu(
                                      id: 'apps',
                                      child: HomeAppRow(),
                                    ),
                                    const SizedBox(height: AppSpace.s24),
                                  ],
                                  // What to do now, then the day in rings.
                                  KeyedSubtree(
                                    key: _sectionKeys['now'],
                                    child: const TourTarget(
                                      id: 'home_summary',
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          HomeNowPanel(),
                                          HomeRitualRow(),
                                          SizedBox(height: AppSpace.s12),
                                          HomeRingCards(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: AppSpace.s16),

                          // Home's cards in the person's order (Your Home).
                          for (final (i, id) in shown.indexed) ?_section(id, i),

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
                              onAction: () => context.push('/home-layout'),
                            ),

                          // Suggests the next feature; comes and goes.
                          const HomeUnlockNextCard(),

                          Center(
                            child: AscentButton.ghost(
                              key: const ValueKey('home_customize'),
                              onPressed: () => context.push('/home-layout'),
                              icon: AppIcons.tune,
                              label: 'Customize Home',
                            ),
                          ),

                          // Scroll bottom padding = bottom nav height (64) + safe-area inset + 16
                          SizedBox(
                            height:
                                64 + MediaQuery.paddingOf(context).bottom + 16,
                          ),
                        ]),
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
              // Return-user greeting: floats at the top for a few seconds and
              // never pushes the Dayboard down, positioned below header controls.
              if (_welcomeBackDays != null)
                Positioned(
                  top: 96,
                  left: AppSpace.s24,
                  right: AppSpace.s24,
                  child: WelcomeBackBanner(
                    days: _welcomeBackDays!,
                    visibleFor: const Duration(seconds: 3),
                    onDismissed: () {
                      if (mounted) setState(() => _welcomeBackDays = null);
                    },
                  ),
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
    Widget module(Widget child) => HomeSectionMenu(
      id: id,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: HomeReveal(child: HomeContentTransition(child: child)),
      ),
    );
    final jumpKey = _sectionKeys[id];
    final Widget? card = switch (id) {
      'buddy' => entrance(const HomeBuddySection()),
      'wrapup' => entrance(const HomeWrapUpSection()),
      'things' => entrance(const HomeThingsSection()),
      'thoughts' => entrance(const HomeThoughtsSection()),
      'life' => entrance(const HomeLifeSection()),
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
