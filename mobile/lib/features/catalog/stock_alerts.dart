import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/db/database.dart';
import '../../core/money/fcfa.dart';
import '../../core/notify/local_notifier.dart';

final localNotifierProvider = Provider<LocalNotifier>((ref) => PluginNotifier());
final stockAlertsProvider = Provider((ref) => StockAlerts(ref.watch(databaseProvider), ref.watch(localNotifierProvider)));

/// Nombre de produits sous le seuil, pour le badge de l'onglet Stock. Recalculé après chaque
/// écriture locale ou synchro ; prévient au passage des produits qui viennent d'atteindre le seuil.
final lowStockProvider = FutureProvider<int>((ref) async {
  ref.watch(dataVersionProvider);
  final shopId = ref.watch(sessionProvider.select((s) => s.value?.shopId));
  if (shopId == null) return 0;
  return ref.read(stockAlertsProvider).check(shopId);
});

/// Alerte de stock bas (FR-016) : badge et notification locale quand le stock atteint le seuil.
/// Une seule notification par passage sous le seuil : le produit est marqué, puis démarqué quand
/// il remonte au-dessus (réception, inventaire), pour prévenir à nouveau la fois suivante.
class StockAlerts {
  StockAlerts(this.db, this.notifier);
  final KoloDatabase db;
  final LocalNotifier notifier;

  static const _mark = 'stock.low.';

  /// Renvoie le nombre de produits actifs sous le seuil.
  Future<int> check(String shopId) async {
    final low = await db.rows(
      'SELECT id, name, stock_milli FROM products WHERE shop_id = ? AND active = 1 AND stock_milli <= alert_threshold ORDER BY name',
      [shopId],
    );
    final marked = {
      for (final r in await db.rows('SELECT key FROM sync_state WHERE key LIKE ?', ['$_mark%'])) (r['key'] as String).substring(_mark.length),
    };
    final lowIds = {for (final p in low) p['id'] as String};
    final fresh = [for (final p in low) if (!marked.contains(p['id'])) p];
    for (final id in marked.difference(lowIds)) {
      await db.exec('DELETE FROM sync_state WHERE key = ?', ['$_mark$id']);
    }
    for (final p in fresh) {
      await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['$_mark${p['id']}', '1']);
    }
    if (fresh.isNotEmpty) await notifier.show(NoticeIds.lowStock, title(fresh.length), body(fresh));
    return low.length;
  }

  static String title(int n) => n == 1 ? 'Stock bas' : 'Stock bas : $n produits';

  static String body(List<Map<String, Object?>> products) {
    if (products.length == 1) {
      final p = products.single;
      final left = p['stock_milli'] as int;
      return left <= 0 ? '${p['name']} : plus de stock.' : '${p['name']} : il en reste ${Qty.display(left)}.';
    }
    final names = products.take(3).map((p) => p['name']).join(', ');
    return products.length > 3 ? '$names et ${products.length - 3} autre(s).' : '$names.';
  }
}
