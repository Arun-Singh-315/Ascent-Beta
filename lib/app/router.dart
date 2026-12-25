import '../features/library/library_screen.dart';
import '../features/briefing/briefing_screen.dart';
import '../features/buddy/buddy_screen.dart';
import '../shared/widgets/panel_origin.dart';
import '../features/home_widgets/home_widgets_screen.dart';
import '../features/calendar/your_days.dart';
import '../features/history/history_screen.dart';
import '../features/today/things_hub_screen.dart';
import 'theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../features/splash/splash_screen.dart';

import '../features/onboarding/onboarding_shell.dart';
import '../features/home/home_screen.dart';
import '../features/you/you_screen.dart';
import 'app_navigation.dart';
import '../features/settings/phone_access_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/design_lab_screen.dart';
import '../features/settings/make_it_yours_screen.dart';
import '../features/home/home_layout_screen.dart';
import '../features/settings/backup_screen.dart';
import '../features/focus/focus_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/tidy/tidy_up_screen.dart';
import '../features/health/health_connect_screen.dart';
import '../features/insights/your_week_screen.dart';
import '../features/rituals/day_review_screen.dart';
import '../features/money/money_screen.dart';
import '../features/ai_assistant/ai_assistant_screen.dart';
import '../features/medicine/medicine_screen.dart';
import '../features/thought_wall/board/board_logic.dart' show wallCategoryKey;
import '../features/thought_wall/board/board_routes.dart';
import '../features/thought_wall/board/thought_board_screen.dart';
import '../features/thought_wall/board/thought_space_screen.dart';
import '../features/hydration/hydration_screen.dart';
import '../features/buddy/plan_page_screen.dart';
import '../features/buddy/plan_pad_screen.dart';
import '../features/buddy/your_plans_screen.dart';
import '../features/plans/plans_screen.dart';
import '../features/plans/screens/plan_creator_screen.dart';
import '../features/plans/screens/plan_detail_screen.dart';
import '../features/today/screens/add_activity_screen.dart';
import '../features/vault/vault_screen.dart';
import '../shared/widgets/main_scaffold.dart';
import '../shared/widgets/feature_guide.dart';
import '../core/notifications/reminder_button.dart';
import '../features/promises/promises_screen.dart';
import '../features/reminders/remind_later_screen.dart';
import '../core/travel/booking_apps.dart' show BookFor;
import '../core/travel/ticket_parser.dart' show BookingKind;
import '../features/travel/booking/add_booking_screen.dart';
import '../features/travel/booking/booking_screen.dart';
import '../features/travel/booking/bookings_screen.dart';
import '../features/travel/booking/nearby_screen.dart';
import '../features/travel/journey/trip_done.dart';
import '../features/travel/journey/trip_guide.dart';
import '../features/travel/journey/trip_journey.dart' show TripStep;
import '../features/travel/plan/cover_screen.dart';
import '../features/travel/plan/days_screen.dart';
import '../features/travel/plan/places_screen.dart';
import '../features/travel/plan/plan_steps.dart';
import '../features/travel/plan/search_screen.dart';
import '../features/travel/plan/ticket_screen.dart';
import '../features/travel/plan/trip_chat_screen.dart';
import '../features/travel/live/live_screens.dart';
import '../features/travel/money/settle_screens.dart';
import '../features/travel/story/story_screens.dart';
import '../features/travel/ready/go_screens.dart';
import '../features/travel/ready/lists_screen.dart';
import '../features/travel/ready/ready_screen.dart';
import '../features/travel/travel_screen.dart';
import '../features/travel/trip_screen.dart';
import '../features/travel/v2/trip_basics_v2_screen.dart';
import '../features/travel/v2/trip_bookings_v2_screen.dart';
import '../features/travel/v2/trip_intl_prep_screen.dart';

// ── Route name constants ─────────────────────────────────────────────────────

class AscentRoutes {
  static const splash = '/';
  static const onboarding = '/onboarding';
  static const home = AscentTabs.home;
  static const history = '/history';
  static const things = AscentTabs.things;
  static const vault = '/vault';
  static const today = '/today';
  static const money = '/money';
  static const medicine = '/medicine';
  static const aiAssistant = AscentTabs.assistant;
  static const hydration = '/hydration';
  static const thoughtWall = AscentTabs.mind;

  /// Legacy location of the old More tab; redirects to [you].
  static const more = '/more';
  static const you = AscentTabs.you;
  static const settings = '/settings';
  static const appearance = '/appearance';
  static const designLab = '/design-lab';
  static const homeLayout = '/home-layout';
  static const backup = '/backup';
  static const phoneAccess = '/phone-access';
  static const promises = '/promises';
  static const travel = '/travel';
  static const library = '/library';
  static const briefing = '/briefing';
  static const buddy = '/buddy';
  static const yourPlans = yourPlansRoute;

  /// The quick-commands chat (voice, history, reviews), opened from Buddy.
  static const quickCommands = '/quick-commands';
  static const widgets = '/widgets';
  static const trip = '/travel/trip';
  static const addBooking = '/travel/add-booking';
  static const bookings = '/travel/bookings';
  static const booking = '/travel/booking';
  static const nearby = '/travel/nearby';

  /// Planning: `/travel/plan`, then `/travel/plan/<step>?id=<trip>`.
  static const planTrip = '/travel/plan';
  static const focus = '/focus';
  static const reminders = '/reminders';
  static const calendar = '/calendar';
  static const plans = '/plans';
  static const tidy = '/tidy';
  static const review = '/review';
  static const week = '/week';
  static const health = '/health';
  static const createPlan = '/create-plan';
  static const addActivity = '/add-activity';
  static const planDetail = '/plan-detail/:id';
}

// ── Navigator key ─────────────────────────────────────────────────────────────

/// Root navigator key — used by flutter_local_notifications to navigate
/// when a notification is tapped while the app is open.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'rootNav');

// ── Router ────────────────────────────────────────────────────────────────────

final ascentRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: AscentRoutes.splash,
  debugLogDiagnostics: true,

  routes: [
    // ── Splash (no shell — full screen) ──────────────────────────────────────
    GoRoute(
      path: AscentRoutes.splash,
      builder: (context, state) => const SplashScreen(),
    ),

    // ── Onboarding (no shell — full screen flow) ──────────────────────────
    GoRoute(
      path: AscentRoutes.onboarding,
      builder: (context, state) => const OnboardingShell(),
    ),

    GoRoute(
      path: AscentRoutes.calendar,
      // One calendar everywhere (Home's date, You, Things, Riya).
      builder: (context, state) => YourDaysScreen(
        initial: DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
      ),
    ),

    // ── Main shell: Home · Things · Assistant · Mind · You (docs/PRODUCT.md §4) ──
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => MainScaffold(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AscentRoutes.home,
              pageBuilder: (context, state) => NoTransitionPage(
                child: HomeScreen(notificationUri: state.uri),
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AscentRoutes.things,
              // A deep link with new parameters starts a fresh hub; returning
              // to the tab keeps the same location and so keeps its state.
              pageBuilder: (context, state) => NoTransitionPage(
                child: ThingsHubScreen(
                  key: ValueKey('things:${state.uri.query}:${state.extra}'),
                  initialTab: state.uri.queryParameters['tab'],
                  initialFocusId: state.uri.queryParameters['focus'],
                  initialMode: state.uri.queryParameters['mode'],
                ),
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AscentRoutes.aiAssistant,
              // The centre tab is Buddy: one helper that plans with you and
              // takes quick commands. A thought sent here to be turned into
              // something still opens the quick-commands chat.
              pageBuilder: (context, state) => NoTransitionPage(
                child: state.uri.queryParameters.containsKey('thought')
                    ? _quickCommands(context, state)
                    : BuddyScreen(
                        key: ValueKey('buddy-tab:${state.uri.query}'),
                        prompt: state.uri.queryParameters['prompt'],
                      ),
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AscentRoutes.thoughtWall,
              pageBuilder: (context, state) => NoTransitionPage(
                child: ThoughtBoardScreen(
                  key: ValueKey('mind:${state.uri.query}:${state.extra}'),
                  initialThoughtId: int.tryParse(
                    state.uri.queryParameters['thought'] ?? '',
                  ),
                ),
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AscentRoutes.you,
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: YouScreen()),
            ),
          ],
        ),
      ],
    ),
    GoRoute(path: AscentRoutes.more, redirect: (_, _) => AscentRoutes.you),

    // Reminders live inside Things; the screen opens over the shell.
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.reminders,
      // Old "?view=calendar" links open the one shared calendar.
      redirect: (context, state) {
        final q = state.uri.queryParameters;
        if (q['view'] != 'calendar') return null;
        final date = q['date'];
        return Uri(
          path: AscentRoutes.calendar,
          queryParameters: date == null ? null : {'date': date},
        ).toString();
      },
      builder: (context, state) => RemindersScreen(
        initialReminderId: int.tryParse(
          state.uri.queryParameters['reminder'] ?? '',
        ),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.review,
      builder: (context, state) => const DayReviewScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.week,
      builder: (context, state) => const YourWeekScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.health,
      builder: (context, state) => const HealthConnectScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.tidy,
      builder: (context, state) => const TidyUpScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.vault,
      builder: (context, state) => const VaultScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.history,
      builder: (context, state) => HistoryScreen(
        module: state.uri.queryParameters['module'],
        entity: state.uri.queryParameters['entity'],
      ),
    ),

    // ── Parent destinations (pushed over the shell) ───────────────────────
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.medicine,
      builder: (context, state) => const MedicineScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.hydration,
      builder: (context, state) => const HydrationScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: thoughtSpacePath,
      builder: (context, state) => ThoughtSpaceScreen(
        spaceKey: state.uri.queryParameters['key'] ?? wallCategoryKey,
        initialThoughtId: int.tryParse(
          state.uri.queryParameters['thought'] ?? '',
        ),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.plans,
      builder: (context, state) =>
          PlansScreen(initialPlanId: state.uri.queryParameters['id']),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.createPlan,
      builder: (context, state) => const PlanCreatorScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.addActivity,
      builder: (context, state) => const AddActivityScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.planDetail,
      builder: (context, state) {
        final id = state.pathParameters['id'] ?? '';
        return PlanDetailScreen(collectionId: id);
      },
    ),

    // ── Drawer destinations (pushed over the shell, with back arrow) ──────
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.today,
      // The old task board is gone; its links open Things at the same item.
      redirect: (context, state) => currentLocation(state.uri.toString()),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.yourPlans,
      builder: (context, state) => const YourPlansScreen(),
      routes: [
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: 'new',
          builder: (context, state) => PlanPadScreen(
            tomorrow: state.uri.queryParameters['day'] == 'tomorrow',
          ),
        ),
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: 'edit',
          builder: (context, state) => PlanPadScreen(
            key: ValueKey('pad:${state.uri.query}'),
            planId: state.uri.queryParameters['id'],
          ),
        ),
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: 'plan',
          pageBuilder: (context, state) {
            final q = state.uri.queryParameters;
            return MaterialPage(
              key: state.pageKey,
              child: PlanPageScreen(
                key: ValueKey('plan:${state.uri.query}'),
                id: q['id'] ?? '',
                focus: int.tryParse(q['focus'] ?? ''),
              ),
            );
          },
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.settings,
      builder: (context, state) => const SettingsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.appearance,
      builder: (context, state) => const MakeItYoursScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: remindLaterPath,
      pageBuilder: (context, state) => CustomTransitionPage(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Theme.of(context).colorScheme.scrim,
        child: RemindLaterScreen(about: state.uri.queryParameters),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.designLab,
      builder: (context, state) => const DesignLabScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.homeLayout,
      builder: (context, state) => const HomeLayoutScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.phoneAccess,
      builder: (context, state) => const PhoneAccessScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.backup,
      builder: (context, state) => const BackupScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.promises,
      builder: (context, state) => const PromisesScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.travel,
      builder: (context, state) => const TravelScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.planTrip,
      builder: (context, state) => TripSearchScreen(
        weekend: state.uri.queryParameters['weekend'] == '1',
        near: state.uri.queryParameters['near'] == '1',
        tripId: state.uri.queryParameters['trip'],
        text: state.uri.queryParameters['q'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '${AscentRoutes.planTrip}/:step',
      builder: (context, state) {
        final q = state.uri.queryParameters;
        final id = q['id'] ?? '';
        return switch (state.pathParameters['step']) {
          'cover' => const TripCoverScreen(),
          'chat' => TripChatScreen(id: id),
          'guide' => TripGuideScreen(
            id: id,
            saved: TripStep.values.asNameMap()[q['saved']],
            all: q['all'] == '1',
          ),
          'done' => TripDoneScreen(
            id: id,
            what: TripDone.values.asNameMap()[q['what']] ?? TripDone.planned,
          ),
          'way' => WayScreen(id: id, back: q['back'] == '1'),
          'stay' => StayScreen(id: id),
          'places' => PlacesScreen(id: id, back: q['back'] == '1'),
          'place' => PlaceScreen(id: id, name: q['name'] ?? ''),
          'ticket' => TicketScreen(id: id),
          'share' => TripShareScreen(id: id),
          'ready' => ReadyScreen(id: id),
          'lists' => ListsScreen(id: id, tab: q['tab']),
          'check' => LastCheckScreen(id: id),
          'leave' => LeaveScreen(id: id),
          'late' => LateScreen(
            id: id,
            booking: q['booking'] ?? '',
            arrives: DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(q['at'] ?? '') ?? 0,
            ),
          ),
          'papers' => PapersScreen(id: id),
          'hub' => ShareHubScreen(id: id),
          'settle' => SettleScreen(id: id),
          'story' => StoryScreen(id: id),
          'night' => NightScreen(id: id),
          'passport' => const PassportScreen(),
          'pay' => PayScreen(id: id, to: q['to'] ?? ''),
          'bills' => BillsScreen(id: id, who: q['who']),
          'booked' => BookedScreen(
            id: id,
            what: BookFor.values.asNameMap()[q['what']] ?? BookFor.train,
            app: q['app'] ?? 'the app',
          ),
          _ => DaysScreen(id: id, day: int.tryParse(q['day'] ?? '')),
        };
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.addBooking,
      builder: (context, state) {
        final q = state.uri.queryParameters;
        return AddBookingScreen(
          // A new share while this is open starts fresh.
          key: ValueKey(q['share'] ?? q['id'] ?? 'add'),
          tripId: q['trip'],
          next: q['next'] == '1',
          bookingId: q['id'],
          kind: q['kind'] == null ? null : BookingKind.from(q['kind']),
        );
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.bookings,
      builder: (context, state) => BookingsScreen(
        tripId: state.uri.queryParameters['trip'] ?? '',
        built: state.uri.queryParameters['built'] == '1',
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.booking,
      builder: (context, state) =>
          BookingScreen(id: state.uri.queryParameters['id'] ?? ''),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.nearby,
      builder: (context, state) =>
          NearbyScreen(bookingId: state.uri.queryParameters['booking'] ?? ''),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.library,
      builder: (context, state) => const LibraryScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.widgets,
      builder: (context, state) => const HomeWidgetsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.quickCommands,
      builder: _quickCommands,
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.buddy,
      // Grows out of the card that opened it (Home's Buddy card passes its
      // place as `extra`), else rises gently from the centre.
      pageBuilder: (context, state) => CustomTransitionPage(
        child: BuddyScreen(prompt: state.uri.queryParameters['prompt']),
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          if (MediaQuery.disableAnimationsOf(context)) {
            return FadeTransition(opacity: curved, child: child);
          }
          return panelEntrance(
            context: context,
            curved: curved,
            origin: state.extra is Rect ? state.extra as Rect : null,
            child: child,
          );
        },
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.briefing,
      pageBuilder: (context, state) => CustomTransitionPage(
        child: const BriefingScreen(),
        transitionsBuilder: (context, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(begin: .96, end: 1.0).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        ),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/travel/v2/basics',
      builder: (context, state) => TripBasicsV2Screen(
        initialName: state.uri.queryParameters['name'],
        editingTripId: state.uri.queryParameters['id'],
        initialStage: int.tryParse(state.uri.queryParameters['stage'] ?? ''),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/travel/v2/intl-prep',
      builder: (context, state) => TripIntlPrepScreen(
        tripId:
            state.uri.queryParameters['id'] ??
            state.uri.queryParameters['trip'] ??
            '',
        fromBookings: state.uri.queryParameters['from'] == 'bookings',
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/travel/v2/bookings',
      builder: (context, state) => TripBookingsV2Screen(
        tripId:
            state.uri.queryParameters['id'] ??
            state.uri.queryParameters['trip'] ??
            '',
        initialTab: int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0,
        focusSlot: state.uri.queryParameters['focus'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.trip,
      builder: (context, state) => TripScreen(
        id: state.uri.queryParameters['id'] ?? '',
        tab: state.uri.queryParameters['tab'] == 'money'
            ? TripTab.money
            : TripTab.plan,
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.focus,
      builder: (context, state) => const FocusScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AscentRoutes.money,
      builder: (context, state) => const MoneyScreen(),
    ),
  ],
);

/// The quick-commands chat: the assistant's offline commands, voice input,
/// chat history and reviews, one tap from Buddy.
Widget _quickCommands(BuildContext context, GoRouterState state) => Theme(
  data: AscentTheme.assistant(Theme.of(context)),
  child: FeatureGuideHost(
    feature: 'Riya',
    child: AiAssistantScreen(
      key: ValueKey('assistant:${state.uri.query}'),
      initialPrompt: state.uri.queryParameters['prompt'],
      sourceThoughtId: int.tryParse(state.uri.queryParameters['thought'] ?? ''),
    ),
  ),
);
