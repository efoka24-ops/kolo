import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../catalog/catalog_service.dart';
import '../catalog/stock_service.dart';

/// Alertes reçues du serveur (constater, jamais accuser) : affichées au gérant, closes par lui.
class AlertService {
  AlertService(this.db, this.events, this.stock);
  final KoloDatabase db;
  final EventStore events;
  final StockService stock;

  /// Alertes ouvertes visibles pour ce rôle : le propriétaire voit tout, le gérant ce qui lui est adressé.
  Future<List<Map<String, Object?>>> open(String shopId, String? role) {
    if (role != 'owner' && role != 'manager') return Future.value(const []);
    return db.rows(
      'SELECT a.*, p.name AS product_name, p.stock_milli FROM alerts a '
      "LEFT JOIN products p ON a.type = 'oversell' AND p.id = a.subject_ref "
      "WHERE a.shop_id = ? AND a.status = 'open'${role == 'owner' ? '' : " AND COALESCE(a.recipient_role, 'manager') <> 'owner'"} "
      'ORDER BY a.raised_at DESC LIMIT 20',
      [shopId],
    );
  }

  Future<void> close(Actor actor, String alertId) => events.record(actor, 'alert.closed', {'alert_id': alertId},
      apply: () => db.exec("UPDATE alerts SET status = 'closed' WHERE id = ?", [alertId]));

  /// Quantité à recevoir pour ramener le stock à zéro (millièmes), 0 si plus rien à régulariser.
  static int missing(Map<String, Object?> alert) {
    final s = alert['stock_milli'] as int?;
    return s == null || s >= 0 ? 0 : -s;
  }

  /// « Régulariser (+N reçus du fournisseur) » (T096) : réception du manque, puis clôture de l'alerte.
  Future<void> regularize(Actor actor, Map<String, Object?> alert) async {
    final n = missing(alert);
    if (n > 0) {
      await stock.adjust(actor, alert['subject_ref'] as String, StockMove.reception,
          quantity: '${n ~/ 1000}.${(n % 1000).toString().padLeft(3, '0')}', reason: 'Réception fournisseur');
    } else if (alert['subject_ref'] == null) {
      throw CatalogError('alert', 'Produit introuvable sur ce téléphone.');
    }
    await close(actor, alert['id'] as String);
  }
}
