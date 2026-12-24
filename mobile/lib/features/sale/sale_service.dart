import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import '../customers/customer_service.dart';
import '../customers/loyalty_service.dart';
import 'cart.dart';

class SaleError implements Exception {
  SaleError(this.message);
  final String message;
  @override
  String toString() => message;
}

class PaymentInput {
  const PaymentInput(this.method, this.amount, {this.id, this.operatorRef, this.status});
  final String method; // cash | mobile_money | credit
  /// Identifiant déjà utilisé auprès du serveur (demande mobile money) ; sinon un nouveau.
  final String? id;
  final int amount;
  final String? operatorRef;
  final String? status;
}

class SaleReceipt {
  const SaleReceipt({required this.saleId, required this.ticketNo, required this.total, required this.received, required this.change, this.credit = 0});
  final String saleId;
  final String ticketNo;
  final int total;
  final int received;
  final int change;

  /// Part à crédit, à régler plus tard.
  final int credit;
}

/// Validation d'une vente (US3) : une transaction locale, un événement sale.validated.
class SaleService {
  SaleService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;
  late final loyalty = LoyaltyService(db, events);

  /// Ticket suivant de la série du téléphone, sans trou : C01-000001, C01-000002…
  Future<String> nextTicket(String seriesPrefix) async {
    final last = await db.scalar('SELECT MAX(ticket_no) FROM sales WHERE ticket_no LIKE ?', ['$seriesPrefix-%']) as String?;
    final n = last == null ? 1 : int.parse(last.substring(last.length - 6)) + 1;
    return '$seriesPrefix-${n.toString().padLeft(6, '0')}';
  }

  /// Encaissement espèces seul : [received] est ce que le client donne, le rendu est calculé.
  Future<SaleReceipt> payCash(Actor actor, Cart cart, {required String seriesPrefix, required int received}) async {
    if (received < cart.total) {
      throw SaleError('Il manque ${Fcfa.format(cart.total - received)}.');
    }
    return validate(actor, cart, seriesPrefix: seriesPrefix, payments: [PaymentInput('cash', cart.total)], received: received);
  }

  Future<SaleReceipt> validate(
    Actor actor,
    Cart cart, {
    required String seriesPrefix,
    required List<PaymentInput> payments,
    int? received,
    String? saleId,
  }) =>
      _validate(actor, cart, seriesPrefix: seriesPrefix, payments: payments, received: received, saleId: saleId ?? events.newId());

  Future<SaleReceipt> _validate(
    Actor actor,
    Cart cart, {
    required String seriesPrefix,
    required List<PaymentInput> payments,
    int? received,
    required String saleId,
  }) async {
    final sessionId = actor.sessionId;
    if (sessionId == null) throw SaleError('Ouvre la caisse avant de vendre.');
    if (cart.isEmpty) throw SaleError('Le panier est vide.');
    final paid = payments.fold<int>(0, (s, p) => s + p.amount);
    if (paid != cart.total) throw SaleError('Les paiements ne couvrent pas le total.');
    final credit = payments.where((p) => p.method == 'credit').fold<int>(0, (s, p) => s + p.amount);
    if (credit > 0) {
      final c = cart.customerId == null ? null : await db.row('SELECT * FROM customers WHERE id = ?', [cart.customerId]);
      final refusal = CustomerService.creditRefusal(c, credit);
      if (refusal != null) throw SaleError(refusal);
    }
    final cashPaid = payments.where((p) => p.method == 'cash').fold<int>(0, (s, p) => s + p.amount);
    final change = received == null ? 0 : received - cashPaid;
    if (change < 0) throw SaleError('Le montant reçu est insuffisant.');

    // Une vente payée en mobile money garde l'identifiant donné à la demande USSD.
    if (payments.any((p) => p.method == 'mobile_money' && p.status != 'confirmed')) {
      throw SaleError('La part TRU GROUP Money n’est pas encore confirmée.');
    }
    if (cart.redeemTimes > 0) {
      // Points convertis juste avant la vente qui porte la remise (événement loyalty.redeemed).
      try {
        final value = await loyalty.redeem(actor, cart.customerId ?? '', saleId, times: cart.redeemTimes);
        if (value != cart.loyaltyDiscount) throw LoyaltyError('Le barème des points a changé : refais la conversion.');
      } on LoyaltyError catch (e) {
        throw SaleError(e.message);
      }
    }
    final now = events.now();
    final ticket = await nextTicket(seriesPrefix);
    final lines = [
      for (final l in cart.lines)
        {'line_id': events.newId(), 'product_id': l.productId, 'name': l.name, 'unit_price': l.unitPrice, 'qty': Qty.fromMilli(l.qtyMilli), 'line_total': l.total}
    ];
    final pays = [
      for (final p in payments)
        {'payment_id': p.id ?? events.newId(), 'method': p.method, 'amount': p.amount, if (p.operatorRef != null) 'operator_ref': p.operatorRef, if (p.status != null) 'status': p.status}
    ];
    final payload = <String, Object?>{
      'sale_id': saleId,
      'session_id': sessionId,
      'ticket_no': ticket,
      'customer_id': cart.customerId,
      'subtotal': cart.subtotal,
      'discount_total': cart.discountTotal,
      'total': cart.total,
      'change_given': change,
      'lines': lines,
      'payments': pays,
    };

    await events.record(actor, 'sale.validated', payload, apply: () async {
      await db.insertRow('sales', {
        'id': saleId, 'shop_id': actor.shopId, 'session_id': sessionId, 'user_id': actor.userId, 'customer_id': cart.customerId,
        'ticket_no': ticket, 'subtotal': cart.subtotal, 'discount_total': cart.discountTotal, 'total': cart.total,
        'received': received, 'change_given': change, 'status': 'validated', 'occurred_at': now,
      });
      for (final l in cart.lines) {
        final product = await db.row('SELECT stock_milli, last_purchase_price FROM products WHERE id = ?', [l.productId]);
        await db.insertRow('sale_lines', {
          'id': events.newId(), 'sale_id': saleId, 'product_id': l.productId, 'name_snapshot': l.name,
          'unit_price': l.unitPrice, 'qty_milli': l.qtyMilli, 'line_total': l.total, 'purchase_price': product?['last_purchase_price'],
        });
        // La vente n'est jamais bloquée par le stock : il peut devenir négatif (le serveur lèvera une alerte).
        final left = ((product?['stock_milli'] as int?) ?? 0) - l.qtyMilli;
        await db.exec('UPDATE products SET stock_milli = ?, updated_at = ? WHERE id = ?', [left, now, l.productId]);
        await db.insertRow('stock_movements', {
          'id': events.newId(), 'shop_id': actor.shopId, 'product_id': l.productId, 'type': 'sale', 'qty_milli': -l.qtyMilli,
          'resulting_milli': left, 'user_id': actor.userId, 'ref_type': 'sale', 'ref_id': saleId, 'occurred_at': now,
        });
      }
      for (final p in pays) {
        await db.insertRow('payments', {
          'id': p['payment_id'], 'sale_id': saleId, 'method': p['method'], 'amount': p['amount'], 'operator_ref': p['operator_ref'],
          'status': p['method'] == 'mobile_money' ? (p['status'] ?? 'pending') : 'confirmed',
        });
      }
      if (credit > 0) {
        await db.exec('UPDATE customers SET balance = balance + ?, updated_at = ? WHERE id = ?', [credit, now, cart.customerId]);
      }
      await loyalty.earnInTransaction(actor, cart.customerId, saleId, cart.total, now);
    });
    return SaleReceipt(saleId: saleId, ticketNo: ticket, total: cart.total, received: received ?? paid, change: change, credit: credit);
  }
}
