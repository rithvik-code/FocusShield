import 'package:go_router/go_router.dart';

import '../screens/home_screen.dart';
import '../screens/blocker_screen.dart';
import '../screens/timer_screen.dart';
import '../screens/timer_session_screen.dart';
import '../screens/stats_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/paywall_screen.dart';
import '../screens/purchase_screen.dart';
import '../screens/upi_checkout_screen.dart';
import '../screens/restore_screen.dart';
import '../screens/privacy_screen.dart';
import '../screens/terms_screen.dart';
import '../screens/licenses_screen.dart';
import '../screens/onboarding/onboarding_screen.dart';

class AppRouter {
  AppRouter._();

  static final GoRouter router = GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
      GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
      GoRoute(path: '/blocker', builder: (_, __) => const BlockerScreen()),
      GoRoute(path: '/timer', builder: (_, __) => const TimerScreen()),
      GoRoute(path: '/timer/session', builder: (_, __) => const TimerSessionScreen()),
      GoRoute(path: '/stats', builder: (_, __) => const StatsScreen()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
      GoRoute(path: '/paywall', builder: (_, __) => const PaywallScreen()),
      GoRoute(path: '/purchase', builder: (_, __) => const PurchaseScreen()),
      GoRoute(path: '/upi-checkout', builder: (_, __) => const UpiCheckoutScreen()),
      GoRoute(path: '/restore', builder: (_, __) => const RestoreScreen()),
      GoRoute(path: '/privacy', builder: (_, __) => const PrivacyScreen()),
      GoRoute(path: '/terms', builder: (_, __) => const TermsScreen()),
      GoRoute(path: '/licenses', builder: (_, __) => const LicensesScreen()),
    ],
  );
}
