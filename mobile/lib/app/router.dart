import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/permissions.dart';
import '../core/subscription/subscription_status.dart';
import '../features/cash_session/cash_session_screens.dart';
import '../features/catalog/catalog_screens.dart';
import '../features/catalog/csv_import_screen.dart';
import '../features/catalog/expiry_screen.dart';
import '../features/catalog/scan_screen.dart';
import '../features/catalog/stock_history_screen.dart';
import '../features/customers/customer_form_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/customers/debtors_screen.dart';
import '../features/customers/loyalty_settings_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/onboarding/pin_screens.dart';
import '../features/reports/reports_screen.dart';
import '../features/sale/escpos_printer.dart';
import '../features/sale/mixed_payment_screen.dart';
import '../features/sale/sale_screens.dart';
import '../features/sale/sales_history_screens.dart';
import '../features/settings/categories_screen.dart';
import '../features/settings/devices_screen.dart';
import '../features/settings/discounts_screen.dart';
import '../features/settings/settings_screens.dart';
import '../features/settings/support_screen.dart';
import '../features/subscription/subscription_screen.dart';
import 'providers.dart';
import 'session.dart';
import 'shell.dart';
import 'widgets/sync_widgets.dart';

const _publicPaths = {'/activation', '/bienvenue', '/inscription', '/connexion', '/confirmation', '/mot-de-passe'};

/// Pages encore ouvertes quand l'abonnement est échu (spec 002) : finir la vente en cours,
/// clôturer la caisse, consulter les ventes, payer. Tout le reste mène à « Abonnement à renouveler ».
const _openWhenUnpaid = {'/abonnement', '/vendre/encaisser', '/vendre/mixte', '/caisse/cloturer', '/ventes', '/reglages', '/reglages/support', '/verrou'};

bool allowedWhenUnpaid(String path) => _openWhenUnpaid.contains(path) || path.startsWith('/ventes/');

/// Où envoyer la personne selon l'état de sa session.
String? redirectFor(SessionData? s, String path, {bool locked = false, bool unpaid = false}) {
  if (s == null) return null; // session en cours de chargement
  if (!s.signedIn) return _publicPaths.contains(path) ? null : '/bienvenue';
  if (!s.ready) return path == '/commerce' ? null : '/commerce';
  if (s.mustSetPin) return path == '/pin' ? null : '/pin';
  if (s.hasPin && locked) return path == '/verrou' || (_publicPaths.contains(path) && path != '/bienvenue') ? null : '/verrou';
  if (unpaid) return path == '/verrou' || !allowedWhenUnpaid(path) ? '/abonnement' : null;
  if (path == '/abonnement') return null;
  if (path == '/verrou' || !Permissions(s.role).allowsPath(path)) return '/jour';
  if (_publicPaths.contains(path) || path == '/commerce') return '/jour';
  return null;
}

GoRouter buildRouter(Ref ref) {
  final refresh = ValueNotifier(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.listen(appLockProvider, (_, _) => refresh.value++);
  ref.listen(subscriptionStatusProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);
  return GoRouter(
    initialLocation: '/jour',
    refreshListenable: refresh,
    redirect: (context, state) => redirectFor(ref.read(sessionProvider).value, state.matchedLocation,
        locked: ref.read(appLockProvider), unpaid: ref.read(subscriptionStatusProvider).value?.locked ?? false),
    routes: [
      GoRoute(path: '/bienvenue', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/inscription', builder: (_, _) => const SignupScreen()),
      GoRoute(path: '/connexion', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/mot-de-passe', builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(path: '/confirmation', builder: (_, state) => ConfirmCodeScreen(pending: state.extra! as PendingAuth)),
      GoRoute(path: '/activation', builder: (_, _) => const ActivateMemberScreen()),
      GoRoute(path: '/pin', builder: (_, _) => const SetPinScreen()),
      GoRoute(path: '/verrou', builder: (_, _) => const WhoIsCashierScreen()),
      GoRoute(path: '/reglages', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/equipe', builder: (_, _) => const TeamScreen()),
      GoRoute(path: '/produit/:id', builder: (_, state) => ProductStockScreen(productId: state.pathParameters['id']!)),
      GoRoute(path: '/categories', builder: (_, _) => const CategoriesScreen()),
      GoRoute(path: '/remises', builder: (_, _) => const DiscountsScreen()),
      GoRoute(path: '/appareils', builder: (_, _) => const DevicesScreen()),
      GoRoute(path: '/abonnement', builder: (_, _) => const SubscriptionScreen()),
      GoRoute(path: '/ventes', builder: (_, _) => const SalesHistoryScreen()),
      GoRoute(path: '/ventes/:id', builder: (_, state) => SaleDetailScreen(saleId: state.pathParameters['id']!)),
      GoRoute(path: '/commerce', builder: (_, _) => const ShopFormScreen()),
      GoRoute(path: '/caisse/ouvrir', builder: (_, _) => const OpenSessionScreen()),
      GoRoute(path: '/caisse/cloturer', builder: (_, _) => const ClosingScreen()),
      GoRoute(path: '/caisse/mouvement', builder: (_, _) => const CashMovementScreen()),
      GoRoute(path: '/scanner', builder: (_, _) => const ScanScreen()),
      GoRoute(path: '/stock/import', builder: (_, _) => const CsvImportScreen()),
      GoRoute(path: '/stock/a-ecouler', builder: (_, _) => const ExpiryScreen()),
      GoRoute(path: '/clients/relances', builder: (_, _) => const DebtorsScreen()),
      GoRoute(path: '/clients/nouveau', builder: (_, state) => CustomerFormScreen(customerId: state.uri.queryParameters['id'])),
      GoRoute(path: '/clients/:id', builder: (_, state) => CustomerDetailScreen(customerId: state.pathParameters['id']!)),
      GoRoute(path: '/reglages/fidelite', builder: (_, _) => const LoyaltySettingsScreen()),
      GoRoute(path: '/reglages/imprimante', builder: (_, _) => const PrinterSettingsScreen()),
      GoRoute(path: '/reglages/support', builder: (_, _) => const SupportScreen()),
      GoRoute(path: '/stock/nouveau', builder: (_, state) => ProductFormScreen(productId: state.uri.queryParameters['id'])),
      GoRoute(path: '/vendre/encaisser', builder: (_, _) => const CashPaymentScreen()),
      GoRoute(path: '/vendre/mixte', builder: (_, _) => const MixedPaymentScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AutoSync(child: KoloShell(shell: shell)),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/jour', builder: (_, _) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/vendre', builder: (_, _) => const NewSaleScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/stock', builder: (_, _) => const ProductsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/clients', builder: (_, _) => const CustomersScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/rapports', builder: (_, _) => const ReportsScreen())]),
        ],
      ),
    ],
  );
}

final routerProvider = Provider<GoRouter>(buildRouter);
