import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../subscription/subscription_screen.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/sync_widgets.dart';
import '../../core/auth/permissions.dart';
import '../../core/money/fcfa.dart';
import '../catalog/widgets/oversell_alert_card.dart';
import 'dashboard_queries.dart';

final periodProvider = NotifierProvider<PeriodNotifier, Period>(PeriodNotifier.new);

class PeriodNotifier extends Notifier<Period> {
  @override
  Period build() => Period.today;
  void set(Period p) => state = p;
}

final dashboardProvider = FutureProvider<(DayStats, int, Map<String, Object?>?)>((ref) async {
  ref.watch(dataVersionProvider);
  final session = await ref.watch(sessionProvider.future);
  // Le caissier voit ses ventes du jour, pas celles du commerce (annexe A).
  final all = Permissions(session.role).seeAllSales;
  final stats = await ref.watch(dashboardQueriesProvider).stats(session.shopId!, all ? ref.watch(periodProvider) : Period.today, userId: all ? null : session.userId);
  final products = await ref.watch(databaseProvider).scalar('SELECT COUNT(*) FROM products WHERE shop_id = ? AND active = 1', [session.shopId]) as int;
  final open = await ref.watch(cashSessionServiceProvider).openSession(session.shopId!, session.userId!);
  return (stats, products, open);
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final data = ref.watch(dashboardProvider);
    final period = ref.watch(periodProvider);
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(session?.shopName ?? 'Ma boutique', style: Theme.of(context).textTheme.titleLarge),
          Text(session?.userName ?? '', style: const TextStyle(fontSize: 13, color: KoloColors.muted)),
        ]),
        actions: [
          const SyncBadge(),
          IconButton(tooltip: 'Réglages', icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/reglages')),
        ],
      ),
      body: Column(children: [
        const StaleSyncBanner(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => runSync(ref),
            child: data.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (d) {
                final (stats, productCount, openSession) = d;
                final can = Permissions(session?.role);
                if (productCount == 0 && can.editCatalog) return const _EmptyDashboard();
                return ListView(padding: const EdgeInsets.all(16), children: [
                  const SubscriptionBanner(),
                  if (can.seeAllSales) Wrap(spacing: 8, children: [
                    for (final (p, label) in const [(Period.today, "Aujourd'hui"), (Period.yesterday, 'Hier'), (Period.week, 'Semaine'), (Period.month, 'Mois')])
                      ChoiceChip(label: Text(label), selected: period == p, onSelected: (_) => ref.read(periodProvider.notifier).set(p)),
                  ]),
                  const SizedBox(height: 12),
                  for (final a in ref.watch(openAlertsProvider).value ?? const <Map<String, Object?>>[]) AlertCard(alert: a),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: KoloColors.forest, borderRadius: BorderRadius.circular(18)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(can.seeAllSales ? "Chiffre d'affaires" : 'Mes ventes du jour', style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 4),
                      Text(Fcfa.format(stats.revenue), style: KoloTheme.amount(34, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text('${stats.salesCount} vente${stats.salesCount > 1 ? 's' : ''} · panier moyen ${Fcfa.format(stats.averageBasket)}',
                          style: const TextStyle(color: Colors.white70)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: KoloColors.gold, foregroundColor: KoloColors.ink),
                    onPressed: () => context.go('/vendre'),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: Text(openSession == null ? 'Ouvrir la caisse pour vendre' : 'Nouvelle vente'),
                  ),
                  const SizedBox(height: 16),
                  if (stats.top.isNotEmpty) ...[
                    Text('Top produits', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Card(
                      child: Column(children: [
                        for (final t in stats.top)
                          ListTile(
                            title: Text(t['name'] as String),
                            subtitle: Text('× ${Qty.display(t['qty_milli'] as int)}'),
                            trailing: Text(Fcfa.format(t['amount'] as int), style: KoloTheme.amount(16)),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (stats.lowStock > 0)
                    Card(
                      color: const Color(0xFFFCEFD9),
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A5A12)),
                        title: Text('${stats.lowStock} produit${stats.lowStock > 1 ? 's' : ''} sous le seuil'),
                        onTap: () => context.go('/stock'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (openSession != null) ...[
                    OutlinedButton.icon(onPressed: () => context.push('/caisse/mouvement'), icon: const Icon(Icons.swap_vert), label: const Text('Dépense ou apport')),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(onPressed: () => context.push('/ventes'), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Voir les ventes')),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.push(openSession == null ? '/caisse/ouvrir' : '/caisse/cloturer'),
                    icon: Icon(openSession == null ? Icons.lock_open : Icons.lock_outline),
                    label: Text(openSession == null ? 'Ouvrir la caisse' : 'Clôturer la caisse'),
                  ),
                ]);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class _EmptyDashboard extends StatelessWidget {
  const _EmptyDashboard();

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 24),
        const Icon(Icons.storefront_outlined, size: 64, color: KoloColors.leaf),
        const SizedBox(height: 16),
        Text('Crée ton premier produit', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('Ajoute ce que tu vends, puis ouvre la caisse.', textAlign: TextAlign.center, style: TextStyle(color: KoloColors.muted)),
        const SizedBox(height: 24),
        FilledButton.icon(onPressed: () => context.push('/stock/nouveau'), icon: const Icon(Icons.add), label: const Text('+ Produit')),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: () => context.push('/caisse/ouvrir'), icon: const Icon(Icons.lock_open), label: const Text('Ouvrir caisse')),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: () => context.push('/equipe'), icon: const Icon(Icons.person_add_alt), label: const Text('+ Caissier')),
      ]);
}
