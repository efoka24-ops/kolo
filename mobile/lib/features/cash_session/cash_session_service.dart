import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import 'closing_calculator.dart';

class CashSessionError implements Exception {
  CashSessionError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Sessions de caisse (US4). Une seule session ouverte par personne (FR-032).
class CashSessionService {
  CashSessionService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  // Motifs de FR-033 ; « remboursement_credit » arrive avec le crédit client (phase 4).
  static const expenseReasons = ['achat_fournisseur', 'depense_courante', 'autre'];
  static const depositReasons = ['apport', 'autre'];

  Future<Map<String, Object?>?> openSession(String shopId, String userId) =>
      db.row("SELECT * FROM cash_sessions WHERE shop_id = ? AND user_id = ? AND status = 'open'", [shopId, userId]);

  Future<String> open(Actor actor, int openingFloat) async {
    if (openingFloat < 0) throw CashSessionError('Le fond de caisse ne peut pas être négatif.');
    if (await openSession(actor.shopId, actor.userId) != null) {
      throw CashSessionError('Ta caisse est déjà ouverte.');
    }
    final id = events.newId();
    final now = events.now();
    await events.record(actor.withSession(id), 'cash_session.opened', {'session_id': id, 'opening_float': openingFloat},
        apply: () => db.insertRow('cash_sessions', {
              'id': id, 'shop_id': actor.shopId, 'user_id': actor.userId, 'opening_float': openingFloat, 'opened_at': now, 'status': 'open',
            }));
    return id;
  }

  /// Dépense (out) ou apport (in) : motif obligatoire, libellé obligatoire pour « autre ».
  Future<void> movement(Actor actor, String sessionId, {required String type, required String reason, String? label, required int amount}) async {
    if (type != 'in' && type != 'out') throw CashSessionError('Type de mouvement inconnu.');
    final allowed = type == 'out' ? expenseReasons : depositReasons;
    if (!allowed.contains(reason)) throw CashSessionError('Choisis un motif.');
    if (reason == 'autre' && (label == null || label.trim().isEmpty)) throw CashSessionError('Précise le motif.');
    if (amount <= 0) throw CashSessionError('Le montant doit être supérieur à 0.');
    final status = await db.scalar('SELECT status FROM cash_sessions WHERE id = ?', [sessionId]);
    if (status != 'open') throw CashSessionError('Cette caisse est clôturée : elle ne peut plus changer.');
    final id = events.newId();
    final now = events.now();
    await events.record(actor.withSession(sessionId), 'cash_movement.recorded',
        {'movement_id': id, 'session_id': sessionId, 'type': type, 'reason': reason, 'label': label?.trim(), 'amount': amount},
        apply: () => db.insertRow('cash_movements', {
              'id': id, 'shop_id': actor.shopId, 'session_id': sessionId, 'type': type, 'reason': reason,
              'label': label?.trim(), 'amount': amount, 'user_id': actor.userId, 'occurred_at': now,
            }));
  }

  Future<ClosingFigures> figures(String sessionId) async {
    final s = await db.row('SELECT opening_float FROM cash_sessions WHERE id = ?', [sessionId]);
    if (s == null) throw CashSessionError('Session inconnue.');
    Future<int> sum(String sql) async => ((await db.scalar(sql, [sessionId])) as int?) ?? 0;
    // Une vente annulée est compensée par sa vente inverse, aux montants négatifs.
    const sales = 'FROM payments p JOIN sales v ON v.id = p.sale_id WHERE v.session_id = ?';
    return ClosingFigures(
      openingFloat: s['opening_float'] as int,
      cashSales: await sum("SELECT COALESCE(SUM(p.amount), 0) $sales AND p.method = 'cash'"),
      mobileMoneySales: await sum("SELECT COALESCE(SUM(p.amount), 0) $sales AND p.method = 'mobile_money'"),
      creditSales: await sum("SELECT COALESCE(SUM(p.amount), 0) $sales AND p.method = 'credit'"),
      deposits: await sum("SELECT COALESCE(SUM(amount), 0) FROM cash_movements WHERE session_id = ? AND type = 'in' AND reason <> 'remboursement_credit'"),
      expenses: await sum("SELECT COALESCE(SUM(amount), 0) FROM cash_movements WHERE session_id = ? AND type = 'out'"),
      creditRepaidCash: await sum("SELECT COALESCE(SUM(amount), 0) FROM cash_movements WHERE session_id = ? AND type = 'in' AND reason = 'remboursement_credit'"),
    );
  }

  Future<ClosingResult> close(Actor actor, String sessionId, {required int counted, bool confirmedGap = false}) async {
    if (counted < 0) throw CashSessionError('Le montant compté ne peut pas être négatif.');
    final status = await db.scalar('SELECT status FROM cash_sessions WHERE id = ?', [sessionId]);
    if (status != 'open') throw CashSessionError('Cette caisse est déjà clôturée.');
    final f = await figures(sessionId);
    final result = ClosingResult(f.theoretical, counted);
    if (result.needsConfirmation && !confirmedGap) {
      throw CashSessionError('Écart important : recompte puis confirme.');
    }
    final now = events.now();
    await events.record(actor.withSession(sessionId), 'cash_session.closed', {
      'session_id': sessionId, 'counted': counted, 'theoretical': result.theoretical, 'gap': result.gap, 'gap_confirmed': confirmedGap,
    }, apply: () => db.exec(
          "UPDATE cash_sessions SET closed_at = ?, counted = ?, theoretical = ?, gap = ?, gap_confirmed = ?, status = 'closed' WHERE id = ?",
          [now, counted, result.theoretical, result.gap, confirmedGap ? 1 : 0, sessionId],
        ));
    return result;
  }
}
