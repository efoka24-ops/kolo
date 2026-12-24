import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/db/database.dart';
import '../../core/money/fcfa.dart';
import 'expiry_alerts.dart';

/// « Produits à écouler » (FR-018) : produits en stock qui périment sous 30 jours ou déjà périmés,
/// les plus proches d'abord.
Future<List<Map<String, Object?>>> productsToSell(KoloDatabase db, String shopId, DateTime today) async {
  final limit = DateTime(today.year, today.month, today.day + 30).toIso8601String().substring(0, 10);
  return db.rows(
    'SELECT id, name, expiry_date, stock_milli, sale_price, unit FROM products '
    'WHERE shop_id = ? AND active = 1 AND stock_milli > 0 AND expiry_date IS NOT NULL AND expiry_date <= ? '
    'ORDER BY expiry_date, name COLLATE NOCASE',
    [shopId, limit],
  );
}

final productsToSellProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final session = await ref.watch(sessionProvider.future);
  return productsToSell(ref.watch(databaseProvider), session.shopId!, ref.read(todayProvider)());
});

/// Liste des péremptions : onglet de « Produits et stock » et rapport plein écran.
class ExpiryList extends ConsumerWidget {
  const ExpiryList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider)();
    return ref.watch(productsToSellProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (list) {
            if (list.isEmpty) {
              return const Center(child: Text('Aucun produit ne périme dans les 30 jours.', style: TextStyle(color: KoloColors.muted)));
            }
            final value = list.fold<int>(0, (s, p) => s + Qty.lineTotal(p['sale_price'] as int, p['stock_milli'] as int));
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
              Text('${list.length} produit${list.length > 1 ? 's' : ''} à écouler · ${Fcfa.format(value)} au prix de vente',
                  style: const TextStyle(color: KoloColors.muted)),
              const SizedBox(height: 8),
              for (final p in list) _ExpiryTile(product: p, today: today),
            ]);
          },
        );
  }
}

class _ExpiryTile extends StatelessWidget {
  const _ExpiryTile({required this.product, required this.today});
  final Map<String, Object?> product;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final date = product['expiry_date'] as String;
    final days = ExpiryAlerts.daysLeft(date, today)!;
    final urgent = days <= 7;
    final when = ExpiryAlerts.when(days);
    return Card(
      child: ListTile(
        onTap: () => context.push('/produit/${product['id']}'),
        leading: Icon(days < 0 ? Icons.dangerous_outlined : Icons.event_busy_outlined, color: urgent ? KoloColors.danger : KoloColors.muted),
        title: Text(product['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${ExpiryAlerts.display(date)} · ${when[0].toUpperCase()}${when.substring(1)}',
            style: TextStyle(color: urgent ? KoloColors.danger : null, fontWeight: urgent ? FontWeight.w600 : null)),
        trailing: Text('Stock ${Qty.display(product['stock_milli'] as int)}'),
      ),
    );
  }
}

/// Rapport « Produits à écouler » en plein écran.
class ExpiryScreen extends StatelessWidget {
  const ExpiryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Produits à écouler')), body: const ExpiryList());
}
