import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import 'customer_service.dart';

/// Remboursement de crédit (US14, FR-040) : jamais plus que l'encours connu du téléphone ;
/// en espèces, il entre dans la caisse ouverte (« Remboursement crédit »).
class RepaymentService {
  RepaymentService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  static const cashReason = 'remboursement_credit';

  Future<String> repay(Actor actor, String customerId, {required int amount, String method = 'cash'}) async {
    final sessionId = actor.sessionId;
    if (sessionId == null) throw CustomerError('amount', 'Ouvre la caisse pour encaisser un remboursement.');
    final c = await db.row('SELECT name, balance, is_default FROM customers WHERE id = ? AND shop_id = ?', [customerId, actor.shopId]);
    if (c == null || c['is_default'] == 1) throw CustomerError('amount', 'Client introuvable.');
    final balance = c['balance'] as int;
    if (amount <= 0) throw CustomerError('amount', 'Indique le montant remboursé.');
    if (amount > balance) throw CustomerError('amount', 'Le remboursement dépasse l’encours (${Fcfa.format(balance)}).');
    final id = events.newId();
    final now = events.now();
    await events.record(actor, 'credit.repaid',
        {'repayment_id': id, 'customer_id': customerId, 'method': method, 'amount': amount, 'session_id': sessionId}, apply: () async {
      await db.insertRow('credit_repayments', {
        'id': id, 'shop_id': actor.shopId, 'customer_id': customerId, 'session_id': sessionId, 'method': method,
        'amount': amount, 'user_id': actor.userId, 'occurred_at': now,
      });
      if (method == 'cash') {
        await db.insertRow('cash_movements', {
          'id': id, 'shop_id': actor.shopId, 'session_id': sessionId, 'type': 'in', 'reason': cashReason,
          'label': 'Remboursement crédit · ${c['name']}', 'amount': amount, 'user_id': actor.userId, 'occurred_at': now,
        });
      }
      await db.exec('UPDATE customers SET balance = balance - ?, updated_at = ? WHERE id = ?', [amount, now, customerId]);
    });
    return id;
  }

  /// Reçu de remboursement, à envoyer par WhatsApp.
  Future<String> receipt(String repaymentId, {required String shopName}) async {
    final r = await db.row(
        'SELECT r.*, c.name, c.balance FROM credit_repayments r JOIN customers c ON c.id = r.customer_id WHERE r.id = ?', [repaymentId]);
    if (r == null) throw StateError('Remboursement introuvable.');
    final d = DateTime.parse(r['occurred_at'] as String).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      shopName,
      'Reçu de remboursement',
      '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}',
      'Client : ${r['name']}',
      '',
      'Montant reçu : ${Fcfa.format(r['amount'] as int)} (${r['method'] == 'cash' ? 'espèces' : 'TRU GROUP Money'})',
      'Reste à payer : ${Fcfa.format(r['balance'] as int)}',
      '',
      'Merci !',
    ].join('\n');
  }

  /// Message de relance WhatsApp pré-rempli ; l'envoi reste manuel.
  static String reminder(String name, int balance, String shopName) =>
      'Bonjour $name, vous avez un encours de ${Fcfa.format(balance)} chez $shopName. Pouvez-vous passer rembourser ? Merci.';
}
