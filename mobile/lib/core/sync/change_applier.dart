import '../db/database.dart';
import '../money/fcfa.dart';

/// Applique aux tables locales un changement reçu par sync/pull (état serveur d'une ligne).
/// Les entités pas encore gérées par le téléphone sont ignorées sans erreur.
class ChangeApplier {
  ChangeApplier(this.db);
  final KoloDatabase db;

  Future<void> call(Map<String, dynamic> change) async {
    final d = (change['data'] as Map? ?? const {}).cast<String, dynamic>();
    switch (change['entity']) {
      case 'shop':
        await db.upsertRow('shops', {
          'id': d['id'], 'name': d['name'], 'address': d['address'], 'rccm': d['rccm'], 'niu': d['niu'], 'sector': d['sector'],
          'tax_regime': d['tax_regime'], 'locale': d['locale'] ?? 'fr', 'status': d['status'] ?? 'incomplete',
          'plan_code': d['plan_code'] ?? 'petite', 'updated_at': d['updated_at'] ?? d['created_at'],
          'access_until': d['access_until'], 'blocked_after': d['blocked_after'], 'monthly_fee_fcfa': d['monthly_fee_fcfa'] == null ? null : _int(d['monthly_fee_fcfa']),
        });
      case 'category':
        await db.upsertRow('categories', {
          'id': d['id'], 'shop_id': d['shop_id'], 'name': d['name'], 'color': d['color'], 'is_food': _bool(d['is_food']), 'updated_at': d['updated_at'],
        });
      case 'product':
        // La photo n'existe que sur ce téléphone : la synchro ne doit pas l'effacer.
        final photo = await db.scalar('SELECT photo_path FROM products WHERE id = ?', [d['id']]);
        await db.upsertRow('products', {
          'id': d['id'], 'shop_id': d['shop_id'], 'category_id': d['category_id'], 'name': d['name'], 'sale_price': _int(d['sale_price']),
          'last_purchase_price': d['last_purchase_price'] == null ? null : _int(d['last_purchase_price']), 'unit': d['unit'] ?? 'piece',
          'pack_size': d['pack_size'] == null ? null : _int(d['pack_size']), 'barcode': d['barcode'],
          'alert_threshold': Qty.toMilli('${d['alert_threshold'] ?? '5.000'}'), 'expiry_date': d['expiry_date'], 'photo_path': photo,
          'stock_milli': Qty.toMilli('${d['stock_qty'] ?? '0.000'}'), 'active': _bool(d['active'] ?? true), 'updated_at': d['updated_at'],
        });
      case 'customer':
        await db.upsertRow('customers', {
          'id': d['id'], 'shop_id': d['shop_id'], 'name': d['name'], 'msisdn': d['msisdn'], 'credit_limit': _int(d['credit_limit'] ?? 0),
          'balance': _int(d['balance'] ?? 0), 'points': _int(d['points'] ?? 0), 'is_default': _bool(d['is_default']), 'updated_at': d['updated_at'],
        });
      case 'payment':
        // Réponse de l'opérateur (payment.*) : met à jour la ligne de paiement de la vente, si elle existe ici.
        // Un remboursement pas encore fait (refund_due, refund_pending…) laisse le paiement tel quel.
        const states = {'confirmed': 'confirmed', 'refunded': 'refunded', 'failed': 'failed', 'expired': 'failed'};
        final status = states[d['status']];
        if (status != null) {
          await db.exec('UPDATE payments SET status = ?, operator_ref = COALESCE(?, operator_ref) WHERE id = ? AND method = ?',
              [status, d['operator_ref'], d['payment_id'] ?? change['id'], 'mobile_money']);
        }
      case 'loyalty_settings':
        await db.upsertRow('loyalty_settings', {
          'id': d['id'], 'fcfa_per_point': _int(d['fcfa_per_point'] ?? 100), 'redeem_points': _int(d['redeem_points'] ?? 100),
          'redeem_value': _int(d['redeem_value'] ?? 500), 'updated_at': d['updated_at'],
        });
      case 'membership':
        await db.upsertRow('members', {
          'user_id': d['user_id'], 'shop_id': d['shop_id'], 'membership_id': d['id'], 'name': d['name'], 'role': d['role'],
          'can_cancel_sales': _bool(d['can_cancel_sales']), 'status': d['status'] ?? 'active',
        });
      case 'discount':
        await db.upsertRow('discounts', {
          'id': d['id'], 'shop_id': d['shop_id'], 'label': d['label'], 'amount': _int(d['amount']), 'active': _bool(d['active'] ?? true), 'updated_at': d['updated_at'],
        });
      case 'alert':
        await db.upsertRow('alerts', {
          'id': d['id'], 'shop_id': d['shop_id'], 'type': d['type'], 'message': d['message'], 'status': d['status'] ?? 'open', 'raised_at': d['raised_at'],
          'subject_ref': d['subject_ref'], 'recipient_role': d['recipient_role'],
        });
      default:
        // cash_session, sale, plan… : gérés dans les phases suivantes.
        break;
    }
  }

  static int _int(Object? v) => v is int ? v : int.parse('$v');
  static int _bool(Object? v) => (v == true || v == 1 || v == '1') ? 1 : 0;
}
