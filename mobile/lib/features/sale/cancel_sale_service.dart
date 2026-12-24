import '../../core/auth/permissions.dart';
import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import '../customers/loyalty_service.dart';
import 'sale_service.dart';

/// Personne qui autorise une annulation ; son PIN a déjà été vérifié.
class Authorizer {
  const Authorizer(this.userId, this.name, this.role);
  final String userId;
  final String name;
  final String? role;
}

/// Annulation d'une vente (FR-027) par écriture inverse : le ticket d'origine garde son numéro et ses montants,
/// une vente inverse aux montants négatifs est portée par la caisse ouverte de celui qui annule.
/// Une caisse déjà clôturée ne change donc jamais.
class CancelSaleService {
  CancelSaleService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  /// Gérant et propriétaire, ou caissier à qui le droit a été donné (pour lui-même).
  Future<bool> canAuthorize(Actor actor, Authorizer by) async {
    if (Permissions(by.role).isManager) return true;
    if (by.userId != actor.userId) return false;
    final right = await db.scalar(
        "SELECT can_cancel_sales FROM members WHERE user_id = ? AND shop_id = ? AND status = 'active'", [by.userId, actor.shopId]);
    return right == 1;
  }

  Future<void> cancel(Actor actor, String saleId, {required String reason, required Authorizer by}) async {
    final sessionId = actor.sessionId;
    if (sessionId == null) throw SaleError('Ouvre la caisse avant d’annuler une vente.');
    final why = reason.trim();
    if (why.isEmpty) throw SaleError('Indique le motif.');
    if (!await canAuthorize(actor, by)) throw SaleError('Il faut le PIN d’un gérant pour annuler.');

    final reverseId = events.newId();
    final now = events.now();
    final payload = {'sale_id': saleId, 'reverse_sale_id': reverseId, 'reason': why, 'authorized_by': by.userId, 'session_id': sessionId};
    await events.record(actor, 'sale.cancelled', payload, apply: () async {
      // Relu dans la transaction : deux appuis rapprochés n'annulent pas deux fois.
      final sale = await db.row('SELECT * FROM sales WHERE id = ? AND shop_id = ?', [saleId, actor.shopId]);
      if (sale == null) throw SaleError('Vente introuvable sur ce téléphone.');
      if (sale['status'] != 'validated') throw SaleError('Cette vente est déjà annulée.');
      await db.insertRow('sales', {
        'id': reverseId, 'shop_id': actor.shopId, 'session_id': sessionId, 'user_id': actor.userId, 'customer_id': sale['customer_id'],
        'ticket_no': 'A-${sale['ticket_no']}', 'subtotal': -(sale['subtotal'] as int), 'discount_total': -(sale['discount_total'] as int),
        'total': -(sale['total'] as int), 'change_given': 0, 'status': 'reversal', 'cancels_sale_id': saleId,
        'cancel_reason': why, 'cancelled_by': by.userId, 'occurred_at': now,
      });
      await db.exec("UPDATE sales SET status = 'cancelled', cancel_reason = ?, cancelled_by = ? WHERE id = ?", [why, by.userId, saleId]);

      for (final l in await db.rows('SELECT * FROM sale_lines WHERE sale_id = ? ORDER BY rowid', [saleId])) {
        final qty = l['qty_milli'] as int;
        await db.insertRow('sale_lines', {
          'id': events.newId(), 'sale_id': reverseId, 'product_id': l['product_id'], 'name_snapshot': l['name_snapshot'],
          'unit_price': l['unit_price'], 'qty_milli': -qty, 'line_total': -(l['line_total'] as int), 'purchase_price': l['purchase_price'],
        });
        final stock = ((await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [l['product_id']])) as int? ?? 0) + qty;
        await db.exec('UPDATE products SET stock_milli = ?, updated_at = ? WHERE id = ?', [stock, now, l['product_id']]);
        await db.insertRow('stock_movements', {
          'id': events.newId(), 'shop_id': actor.shopId, 'product_id': l['product_id'], 'type': 'sale_cancel', 'qty_milli': qty,
          'resulting_milli': stock, 'reason': why, 'user_id': actor.userId, 'ref_type': 'sale', 'ref_id': reverseId, 'occurred_at': now,
        });
      }
      for (final p in await db.rows('SELECT * FROM payments WHERE sale_id = ? ORDER BY rowid', [saleId])) {
        final amount = p['amount'] as int;
        await db.insertRow('payments', {
          'id': events.newId(), 'sale_id': reverseId, 'method': p['method'], 'amount': -amount, 'operator_ref': p['operator_ref'],
          'status': p['method'] == 'mobile_money' ? 'pending' : 'confirmed',
        });
        if (p['method'] == 'credit') {
          await db.exec('UPDATE customers SET balance = balance - ?, updated_at = ? WHERE id = ?', [amount, now, sale['customer_id']]);
        }
      }
      await LoyaltyService(db, events).reverseInTransaction(actor, sale['customer_id'] as String?, saleId, now);
    });
  }

  /// Ventes faites sur ce téléphone, les plus récentes d'abord. [userId] limite à une personne, [since] à partir d'une date UTC.
  Future<List<Map<String, Object?>>> recent(String shopId, {String? userId, String? since, int limit = 200}) => db.rows(
        'SELECT v.*, m.name AS cashier FROM sales v LEFT JOIN members m ON m.user_id = v.user_id AND m.shop_id = v.shop_id '
        'WHERE v.shop_id = ? AND v.cancels_sale_id IS NULL${userId == null ? '' : ' AND v.user_id = ?'}${since == null ? '' : ' AND v.occurred_at >= ?'} '
        'ORDER BY v.occurred_at DESC LIMIT $limit',
        [shopId, ?userId, ?since],
      );
}

/// Liste de remises en montant (FR-026), tenue par le gérant et appliquée librement par le caissier.
class DiscountService {
  DiscountService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  Future<List<Map<String, Object?>>> active(String shopId) =>
      db.rows('SELECT * FROM discounts WHERE shop_id = ? AND active = 1 ORDER BY amount', [shopId]);

  Future<void> add(Actor actor, {required String label, required int amount}) async {
    if (amount <= 0) throw SaleError('Indique le montant de la remise.');
    final name = label.trim().isEmpty ? 'Remise ${Fcfa.format(amount)}' : label.trim();
    await _save(actor, events.newId(), name, amount, true);
  }

  Future<void> remove(Actor actor, Map<String, Object?> d) => _save(actor, d['id'] as String, d['label'] as String, d['amount'] as int, false);

  Future<void> _save(Actor actor, String id, String label, int amount, bool active) {
    final now = events.now();
    return events.record(actor, 'discount.upserted', {'discount_id': id, 'label': label, 'amount': amount, 'active': active},
        apply: () => db.upsertRow('discounts', {
              'id': id, 'shop_id': actor.shopId, 'label': label, 'amount': amount, 'active': active ? 1 : 0, 'updated_at': now,
            }));
  }
}
