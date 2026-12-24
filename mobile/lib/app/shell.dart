import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/permissions.dart';
import '../features/catalog/expiry_alerts.dart';
import '../features/catalog/stock_alerts.dart';
import 'l10n/strings.dart';
import 'providers.dart';

/// Coquille à 5 onglets : Jour, Vendre, Stock, Clients, Rapports.
class KoloShell extends ConsumerWidget {
  const KoloShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final can = Permissions(ref.watch(sessionProvider).value?.role);
    final low = ref.watch(lowStockProvider).value ?? 0;
    ref.watch(expiryCheckProvider); // alertes J-30, J-7, J-1 à l'ouverture et après chaque écriture
    Widget stockIcon(IconData icon) => Badge(isLabelVisible: low > 0, label: Text('$low'), child: Icon(icon));
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.today_outlined), selectedIcon: const Icon(Icons.today), label: s.t('tab.day')),
          NavigationDestination(icon: const Icon(Icons.point_of_sale_outlined), selectedIcon: const Icon(Icons.point_of_sale), label: s.t('tab.sell')),
          NavigationDestination(
              icon: stockIcon(Icons.inventory_2_outlined), selectedIcon: stockIcon(Icons.inventory_2), label: s.t('tab.stock'), tooltip: low > 0 ? '$low sous le seuil' : null),
          NavigationDestination(icon: const Icon(Icons.people_outline), selectedIcon: const Icon(Icons.people), label: s.t('tab.customers')),
          if (can.seeReports) NavigationDestination(icon: const Icon(Icons.bar_chart_outlined), selectedIcon: const Icon(Icons.bar_chart), label: s.t('tab.reports')),
        ],
      ),
    );
  }
}

/// Écran provisoire des onglets pas encore construits.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.titleKey});
  final String titleKey;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t(titleKey))),
      body: Center(child: Text(s.t('soon'))),
    );
  }
}
