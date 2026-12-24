import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import 'catalog_service.dart';

/// Sens d'un ajustement : réception, sortie, ou recompte d'inventaire.
enum StockMove { reception, exit, inventory }

/// Ajustements manuels du stock (FR-014, FR-015). Le serveur reçoit toujours un écart signé :
/// deux téléphones hors ligne s'additionnent au lieu de s'écraser.
class StockService {
  StockService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  static const receptionReasons = ['Réception fournisseur', 'Retour client', 'Autre'];
  static const exitReasons = ['Casse', 'Périmé', 'Perte ou vol', 'Consommation personnelle', 'Autre'];
  static const inventoryReason = 'Inventaire';

  static const typeLabels = {
    'initial': 'Stock initial',
    'in': 'Réception',
    'out': 'Sortie',
    'adjust': 'Inventaire',
    'sale': 'Vente',
    'sale_cancel': 'Vente annulée',
    'import': 'Import',
  };

  /// [quantity] : quantité reçue ou sortie (positive), ou stock compté pour un inventaire.
  /// Renvoie l'écart appliqué en millièmes.
  Future<int> adjust(Actor actor, String productId, StockMove move, {required String quantity, required String reason, int? unitCost}) async {
    final why = reason.trim();
    if (why.isEmpty) throw CatalogError('reason', 'Indique le motif.');
    final int qty;
    try {
      qty = Qty.toMilli(quantity.trim().isEmpty ? '0' : quantity);
    } on FormatException {
      throw CatalogError('qty', 'Quantité invalide.');
    }
    if (qty < 0) throw CatalogError('qty', 'La quantité ne peut pas être négative.');
    final product = await db.row('SELECT stock_milli FROM products WHERE id = ? AND shop_id = ?', [productId, actor.shopId]);
    if (product == null) throw CatalogError('qty', 'Produit introuvable.');
    final current = product['stock_milli'] as int;
    final delta = switch (move) {
      StockMove.reception => qty,
      StockMove.exit => -qty,
      StockMove.inventory => qty - current,
    };
    if (delta == 0) {
      throw CatalogError('qty', move == StockMove.inventory ? 'Le stock compté est déjà celui de l’application.' : 'Indique une quantité.');
    }
    if (unitCost != null && unitCost < 0) throw CatalogError('unit_cost', 'Prix d’achat invalide.');
    final type = switch (move) { StockMove.reception => 'in', StockMove.exit => 'out', StockMove.inventory => 'adjust' };
    final id = events.newId();
    final now = events.now();
    final cost = move == StockMove.reception ? unitCost : null;
    await events.record(actor, 'stock.adjusted', {
      'movement_id': id, 'product_id': productId, 'type': type, 'qty': Qty.fromMilli(delta), 'reason': why, 'unit_cost': ?cost,
    }, apply: () async {
      // Relu dans la transaction : une vente faite entre-temps compte aussi.
      final left = ((await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [productId])) as int) + delta;
      await db.exec('UPDATE products SET stock_milli = ?, updated_at = ?${cost == null ? '' : ', last_purchase_price = ?'} WHERE id = ?',
          [left, now, ?cost, productId]);
      await db.insertRow('stock_movements', {
        'id': id, 'shop_id': actor.shopId, 'product_id': productId, 'type': type, 'qty_milli': delta,
        'resulting_milli': left, 'reason': why, 'user_id': actor.userId, 'ref_type': 'event', 'occurred_at': now,
      });
    });
    return delta;
  }

  /// Import CSV (T105) : amène le stock au nombre du fichier ; l'écart part comme mouvement « import ».
  Future<int> importGap(Actor actor, String productId, int targetMilli) async {
    final current = (await db.scalar('SELECT stock_milli FROM products WHERE id = ? AND shop_id = ?', [productId, actor.shopId])) as int;
    final delta = targetMilli - current;
    if (delta == 0) return 0;
    final id = events.newId();
    final now = events.now();
    await events.record(actor, 'stock.adjusted', {
      'movement_id': id, 'product_id': productId, 'type': 'import', 'qty': Qty.fromMilli(delta), 'reason': importReason,
    }, apply: () async {
      final left = ((await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [productId])) as int) + delta;
      await db.exec('UPDATE products SET stock_milli = ?, updated_at = ? WHERE id = ?', [left, now, productId]);
      await db.insertRow('stock_movements', {
        'id': id, 'shop_id': actor.shopId, 'product_id': productId, 'type': 'import', 'qty_milli': delta,
        'resulting_milli': left, 'reason': importReason, 'user_id': actor.userId, 'ref_type': 'event', 'occurred_at': now,
      });
    });
    return delta;
  }

  static const importReason = 'Ajustement import';

  /// Historique d'un produit, le plus récent d'abord, avec le nom de la personne.
  Future<List<Map<String, Object?>>> history(String productId, {int limit = 200}) => db.rows(
        'SELECT m.*, b.name AS operator FROM stock_movements m '
        'LEFT JOIN members b ON b.user_id = m.user_id AND b.shop_id = m.shop_id '
        'WHERE m.product_id = ? ORDER BY m.occurred_at DESC, m.rowid DESC LIMIT $limit',
        [productId],
      );
}
