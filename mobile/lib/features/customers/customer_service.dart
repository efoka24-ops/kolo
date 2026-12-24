import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import '../onboarding/onboarding_api.dart' show normalizeMsisdn;

class CustomerError implements Exception {
  CustomerError(this.field, this.message);
  final String field;
  final String message;
  @override
  String toString() => message;
}

/// Fiches clients et plafonds de crédit (US13, FR-038, FR-039).
class CustomerService {
  CustomerService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  static const maxLimit = 100000000;

  /// Crée ou modifie une fiche (nom obligatoire, numéro camerounais facultatif). Renvoie l'identifiant.
  Future<String> upsert(Actor actor, {String? id, required String name, String? msisdn}) async {
    final clean = name.trim();
    if (clean.isEmpty) throw CustomerError('name', 'Le nom est obligatoire.');
    if (clean.length > 120) throw CustomerError('name', 'Nom trop long.');
    String? phone;
    if ((msisdn ?? '').trim().isNotEmpty) {
      phone = normalizeMsisdn(msisdn!);
      if (phone == null) throw CustomerError('msisdn', 'Numéro camerounais invalide (9 chiffres).');
    }
    final customerId = id ?? events.newId();
    final old = id == null ? null : await db.row('SELECT * FROM customers WHERE id = ? AND shop_id = ?', [id, actor.shopId]);
    if (id != null && old == null) throw CustomerError('name', 'Client introuvable.');
    if (old != null && old['is_default'] == 1) throw CustomerError('name', 'Le client divers ne se modifie pas.');
    if (old != null && old['name'] == clean && old['msisdn'] == phone) return customerId;
    final now = events.now();
    await events.record(actor, 'customer.upserted', {'customer_id': customerId, 'name': clean, 'msisdn': phone},
        apply: () => old == null
            ? db.insertRow('customers', {
                'id': customerId, 'shop_id': actor.shopId, 'name': clean, 'msisdn': phone, 'credit_limit': 0, 'balance': 0,
                'points': 0, 'is_default': 0, 'updated_at': now,
              })
            : db.exec('UPDATE customers SET name = ?, msisdn = ?, updated_at = ? WHERE id = ?', [clean, phone, now, customerId]));
    return customerId;
  }

  /// Plafond de crédit : gérant ou propriétaire (contrôlé aussi par le serveur), tracé.
  Future<void> setLimit(Actor actor, String customerId, {required int limit, required bool isManager}) async {
    if (!isManager) throw CustomerError('limit', 'Seuls le gérant et le propriétaire fixent le plafond.');
    if (limit < 0 || limit > maxLimit) throw CustomerError('limit', 'Plafond invalide.');
    final c = await db.row('SELECT credit_limit, is_default FROM customers WHERE id = ? AND shop_id = ?', [customerId, actor.shopId]);
    if (c == null) throw CustomerError('limit', 'Client introuvable.');
    if (c['is_default'] == 1) throw CustomerError('limit', 'Le client divers n’a pas de crédit.');
    final old = c['credit_limit'] as int;
    if (old == limit) return;
    final now = events.now();
    await events.record(actor, 'customer.credit_limit_set', {'customer_id': customerId, 'limit': limit}, apply: () async {
      await db.exec('UPDATE customers SET credit_limit = ?, updated_at = ? WHERE id = ?', [limit, now, customerId]);
      await db.insertRow('customer_limit_changes', {
        'id': events.newId(), 'shop_id': actor.shopId, 'customer_id': customerId, 'old_limit': old, 'new_limit': limit,
        'user_id': actor.userId, 'occurred_at': now,
      });
    });
  }

  /// Contrôle du crédit (FR-039) : renvoie le message de refus, ou null si la vente à crédit passe.
  static String? creditRefusal(Map<String, Object?>? customer, int amount) {
    if (customer == null || customer['is_default'] == 1) return 'Choisis un client nommé pour une vente à crédit.';
    final available = (customer['credit_limit'] as int) - (customer['balance'] as int);
    if (amount > available) {
      return available <= 0
          ? 'Plafond de crédit atteint : disponible ${Fcfa.format(0)}.'
          : 'Plafond de crédit dépassé : disponible ${Fcfa.format(available)}.';
    }
    return null;
  }

  Future<Map<String, Object?>?> get(String id) => db.row('SELECT * FROM customers WHERE id = ?', [id]);

  /// Clients nommés (le client divers en tête pour la caisse si [withDefault]).
  Future<List<Map<String, Object?>>> list(String shopId, {String? search, bool withDefault = false}) {
    final q = search?.trim() ?? '';
    return db.rows(
      'SELECT * FROM customers WHERE shop_id = ?${withDefault ? '' : ' AND is_default = 0'}'
      '${q.isEmpty ? '' : ' AND (name LIKE ? OR msisdn LIKE ?)'} ORDER BY is_default DESC, name COLLATE NOCASE',
      [shopId, if (q.isNotEmpty) ...['%$q%', '%${q.replaceAll(RegExp(r'\D'), '')}%']],
    );
  }

  /// Clients à relancer (US14) : encours > 0, le plus gros d'abord.
  Future<List<Map<String, Object?>>> debtors(String shopId) =>
      db.rows('SELECT * FROM customers WHERE shop_id = ? AND is_default = 0 AND balance > 0 ORDER BY balance DESC, name COLLATE NOCASE', [shopId]);

  /// Historique d'un client : ventes, remboursements, changements de plafond, le plus récent d'abord.
  Future<List<Map<String, Object?>>> history(String customerId) => db.rows(
        "SELECT 'sale' AS kind, id, ticket_no AS ref, total AS amount, "
        "(SELECT COALESCE(SUM(p.amount), 0) FROM payments p WHERE p.sale_id = s.id AND p.method = 'credit') AS credit, occurred_at "
        'FROM sales s WHERE customer_id = ? '
        "UNION ALL SELECT 'repayment', id, method, amount, 0, occurred_at FROM credit_repayments WHERE customer_id = ? "
        "UNION ALL SELECT 'limit', id, old_limit, new_limit, 0, occurred_at FROM customer_limit_changes WHERE customer_id = ? "
        'ORDER BY occurred_at DESC LIMIT 200',
        [customerId, customerId, customerId],
      );
}
