import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../core/haptics/pf_haptics.dart';
import '../core/switches/app_switches.dart';
import '../features/account/presentation/account_screen.dart';
import '../features/atlas/presentation/atlas_screen.dart';
import '../features/atlas/presentation/congress_directory_screen.dart';
import '../features/atlas/presentation/executive_orders_screen.dart';
import '../features/atlas/presentation/person_screen.dart';
import '../features/atlas/presentation/politician_detail_screen.dart';
import '../features/atlas/presentation/recent_laws_screen.dart';
import '../features/atlas/presentation/vocabulary_screen.dart';
import '../features/class_inbox/presentation/class_inbox_screen.dart';
import '../features/daily_five/presentation/daily_five_result_screen.dart';
import '../features/daily_five/presentation/daily_five_screen.dart';
import '../features/decks/presentation/deck_browser_screen.dart';
import '../features/duel/presentation/duel_screen.dart';
import '../features/endless/presentation/endless_result_screen.dart';
import '../features/endless/presentation/endless_review_screen.dart';
import '../features/endless/presentation/endless_screen.dart';
import '../features/fcle/domain/mock_engine.dart';
import '../features/fcle/presentation/fcle_blueprint_screen.dart';
import '../features/fcle/presentation/fcle_hub_screen.dart';
import '../features/fcle/presentation/mock_exam_screen.dart';
import '../features/fcle/presentation/mock_result_screen.dart';
import '../features/fcle/presentation/practice_screen.dart';
import '../features/government/presentation/node_detail_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/leaderboard/presentation/leaderboard_screen.dart';
import '../features/live/application/live_session_controller.dart';
import '../features/live/presentation/live_session_screen.dart';
import '../features/memory/presentation/card_retention_detail_screen.dart';
import '../features/memory/presentation/memory_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/pulse/presentation/action_detail_screen.dart';
import '../features/pulse/presentation/bill_detail_screen.dart';
import '../features/pulse/presentation/order_reader_screen.dart';
import '../features/pulse/presentation/pulse_screen.dart';
import '../features/round/presentation/daily_round_screen.dart';
import '../features/round/presentation/round_review_screen.dart';
import '../features/session/presentation/session_screen.dart';
import '../features/session/presentation/summary_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import 'shell_scaffold.dart';
import 'tab_scroll_to_top.dart';

/// Lets code outside the widget tree (a notification tap) navigate through
/// the app's single GoRouter instance — see NotificationService.onSelectRoute
/// and its wiring in main.dart.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// A route whose screen is built from an in-memory argument ([T], passed as
/// `extra` by the screen that navigates there) rather than from its URL.
///
/// The argument exists only on an in-app push. A deep link, a notification
/// payload, an initial route, or a route restored by the system arrives
/// with no `extra` (or with whatever another route left there), and the
/// old `state.extra! as T` crashed on that. Such an arrival is redirected
/// to [fallback], a screen that needs nothing, instead. The builder also
/// refuses to cast blindly, so a wrong `extra` can never throw even if a
/// redirect is bypassed.
GoRoute argsRoute<T extends Object>({
  required String path,
  required String fallback,
  required Widget Function(T args) builder,
}) =>
    GoRoute(
      path: path,
      redirect: (context, state) => state.extra is T ? null : fallback,
      builder: (context, state) {
        final extra = state.extra;
        return extra is T ? builder(extra) : const SizedBox.shrink();
      },
    );

GoRouter buildRouter({String initialLocation = '/'}) => GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: initialLocation,
      // A light tick when a new screen has arrived (see PfHaptics.screen).
      observers: [PfHapticRouteObserver()],
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (context, state) => const OnboardingScreen(),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              ShellScaffold(navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              observers: [PfHapticRouteObserver()],
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, state) =>
                      const TabScrollToTop(tab: 0, child: HomeScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              observers: [PfHapticRouteObserver()],
              routes: [
                GoRoute(
                  path: '/fcle',
                  builder: (context, state) =>
                      const TabScrollToTop(tab: 1, child: FcleHubScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              observers: [PfHapticRouteObserver()],
              routes: [
                GoRoute(
                  path: '/map',
                  builder: (context, state) =>
                      const TabScrollToTop(tab: 2, child: AtlasScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              observers: [PfHapticRouteObserver()],
              routes: [
                GoRoute(
                  path: '/leaderboard',
                  builder: (context, state) => const TabScrollToTop(
                    tab: 3,
                    child: LeaderboardScreen(),
                  ),
                ),
              ],
            ),
          ],
        ),
        // Washington and Memory open over the tabs, from Today and Learn.
        GoRoute(
          path: '/memory',
          builder: (context, state) => const MemoryScreen(),
        ),
        GoRoute(
          path: '/pulse',
          // A Washington notification opens '/pulse?alert=<id>' so the
          // screen can go straight to that alert.
          builder: (context, state) => PulseScreen(
            alertId: state.uri.queryParameters['alert'],
          ),
        ),
        // Full-screen routes — render without the bottom navigation bar.
        GoRoute(
          path: '/node/:id',
          builder: (context, state) =>
              NodeDetailScreen(nodeId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/politician/:cardId',
          builder: (context, state) =>
              PoliticianDetailScreen(cardId: state.pathParameters['cardId']!),
        ),
        GoRoute(
          path: '/session',
          builder: (context, state) => const SessionScreen(),
        ),
        GoRoute(
          path: '/round',
          builder: (context, state) => const DailyRoundScreen(),
        ),
        // Today's 5: the same five questions for everyone, one try a day.
        GoRoute(
          path: '/five',
          builder: (context, state) => const DailyFiveScreen(),
        ),
        argsRoute<DailyFiveResultArgs>(
          path: '/five/result',
          fallback: '/',
          builder: (args) => DailyFiveResultScreen(args: args),
        ),
        GoRoute(
          path: '/summary',
          builder: (context, state) => const SummaryScreen(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(),
        ),
        GoRoute(
          path: '/account',
          builder: (context, state) => const AccountScreen(),
        ),
        GoRoute(
          path: '/decks',
          builder: (context, state) => const DeckBrowserScreen(),
        ),
        GoRoute(
          path: '/endless',
          builder: (context, state) => const EndlessScreen(),
        ),
        // Best of three against a practice bot. One route for the whole duel.
        GoRoute(
          path: '/duel',
          builder: (context, state) => const SwitchGate(
            feature: AppSwitch.duel,
            child: DuelScreen(),
          ),
        ),
        GoRoute(
          path: '/round/review',
          builder: (context, state) => RoundReviewScreen(
            runId: state.uri.queryParameters['runId'],
          ),
        ),
        GoRoute(
          path: '/endless/result',
          builder: (context, state) => const EndlessResultScreen(),
        ),
        GoRoute(
          path: '/endless/review',
          builder: (context, state) => EndlessReviewScreen(
            runId: state.uri.queryParameters['runId'],
          ),
        ),
        GoRoute(
          path: '/memory/history',
          builder: (context, state) => const HistoryScreen(),
        ),
        GoRoute(
          path: '/atlas/congress',
          builder: (context, state) => const CongressDirectoryScreen(),
        ),
        GoRoute(
          path: '/person/:id',
          builder: (context, state) =>
              PersonScreen(personId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/atlas/orders',
          builder: (context, state) => const ExecutiveOrdersScreen(),
        ),
        GoRoute(
          path: '/atlas/laws',
          builder: (context, state) => const RecentLawsScreen(),
        ),
        GoRoute(
          path: '/atlas/vocabulary',
          builder: (context, state) => const VocabularyScreen(),
        ),
        argsRoute<BillDetailArgs>(
          path: '/pulse/bill',
          fallback: '/pulse',
          builder: (args) => BillDetailScreen(args: args),
        ),
        argsRoute<OrderReaderArgs>(
          path: '/pulse/order',
          fallback: '/pulse',
          builder: (args) => OrderReaderScreen(args: args),
        ),
        // In-app taps pass extra; notification deep links carry query
        // parameters, so both shapes must build the screen.
        GoRoute(
          path: '/pulse/action',
          builder: (context, state) => ActionDetailScreen(
            args: state.extra as ActionDetailArgs? ??
                ActionDetailArgs.fromQuery(state.uri.queryParameters),
          ),
        ),
        argsRoute<LiveSessionArgs>(
          path: '/live',
          fallback: '/',
          builder: (args) => SwitchGate(
            feature: AppSwitch.live,
            child: LiveSessionScreen(args: args),
          ),
        ),
        GoRoute(
          path: '/class',
          builder: (context, state) => const ClassInboxScreen(),
        ),
        GoRoute(
          path: '/fcle/mock',
          builder: (context, state) => const MockExamScreen(),
        ),
        argsRoute<MockResult>(
          path: '/fcle/result',
          fallback: '/fcle',
          builder: (result) => MockResultScreen(result: result),
        ),
        GoRoute(
          path: '/fcle/blueprint',
          builder: (context, state) => const FcleBlueprintScreen(),
        ),
        GoRoute(
          path: '/fcle/practice',
          builder: (context, state) => PracticeScreen(
            domainCode: state.uri.queryParameters['domain'] ?? '',
            objective: state.uri.queryParameters['objective'],
          ),
        ),
        GoRoute(
          path: '/memory/card/:cardId',
          builder: (context, state) => CardRetentionDetailScreen(
            cardId: state.pathParameters['cardId']!,
          ),
        ),
      ],
    );
