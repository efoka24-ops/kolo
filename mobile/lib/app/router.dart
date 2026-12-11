import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/cash_session/cash_session_screens.dart';
import '../features/catalog/catalog_screens.dart';
import '../features/catalog/scan_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/sale/sale_screens.dart';
import 'providers.dart';
import 'session.dart';
import 'shell.dart';
import 'widgets/sync_widgets.dart';

const _publicPaths = {'/bienvenue', '/inscription', '/connexion', '/confirmation', '/mot-de-passe'};

/// Où envoyer la personne selon l'état de sa session.
String? redirectFor(SessionData? s, String path) {
  if (s == null) return null; // session en cours de chargement
  if (!s.signedIn) return _publicPaths.contains(path) ? null : '/bienvenue';
  if (!s.ready) return path == '/commerce' ? null : '/commerce';
  if (_publicPaths.contains(path) || path == '/commerce') return '/jour';
  return null;
}

GoRouter buildRouter(Ref ref) {
  final refresh = ValueNotifier(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);
  return GoRouter(
    initialLocation: '/jour',
    refreshListenable: refresh,
    redirect: (context, state) => redirectFor(ref.read(sessionProvider).value, state.matchedLocation),
    routes: [
      GoRoute(path: '/bienvenue', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/inscription', builder: (_, _) => const SignupScreen()),
      GoRoute(path: '/connexion', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/mot-de-passe', builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(path: '/confirmation', builder: (_, state) => ConfirmCodeScreen(pending: state.extra! as PendingAuth)),
      GoRoute(path: '/commerce', builder: (_, _) => const ShopFormScreen()),
      GoRoute(path: '/caisse/ouvrir', builder: (_, _) => const OpenSessionScreen()),
      GoRoute(path: '/caisse/cloturer', builder: (_, _) => const ClosingScreen()),
      GoRoute(path: '/caisse/mouvement', builder: (_, _) => const CashMovementScreen()),
      GoRoute(path: '/scanner', builder: (_, _) => const ScanScreen()),
      GoRoute(path: '/stock/nouveau', builder: (_, _) => const ProductFormScreen()),
      GoRoute(path: '/vendre/encaisser', builder: (_, _) => const CashPaymentScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AutoSync(child: KoloShell(shell: shell)),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/jour', builder: (_, _) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/vendre', builder: (_, _) => const NewSaleScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/stock', builder: (_, _) => const ProductsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/clients', builder: (_, _) => const PlaceholderScreen(titleKey: 'tab.customers'))]),
          StatefulShellBranch(routes: [GoRoute(path: '/rapports', builder: (_, _) => const PlaceholderScreen(titleKey: 'tab.reports'))]),
        ],
      ),
    ],
  );
}

final routerProvider = Provider<GoRouter>(buildRouter);
