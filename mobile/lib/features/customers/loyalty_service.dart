import '../../core/db/database.dart';
import '../../core/events/event_store.dart';

class LoyaltySettings {
  const LoyaltySettings({this.fcfaPerPoint = 100, this.redeemPoints = 100, this.redeemValue = 500});
  final int fcfaPerPoint;
  final int redeemPoints;
  final int redeemValue;

  /// 1 point par tranche de [fcfaPerPoint] FCFA payés, arrondi à l'inférieur (FR-042).
  int pointsFor(int total) => total <= 0 || fcfaPerPoint <= 0 ? 0 : total ~/ fcfaPerPoint;
}

class LoyaltyError implements Exception {
  LoyaltyError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Points de fidélité (US15, FR-042, FR-043). Le serveur refait le même calcul.
class LoyaltyService {
  LoyaltyService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  Future<LoyaltySettings> settings(String shopId) async {
    final r = await db.row('SELECT * FROM loyalty_settings WHERE id = ?', [shopId]);
    return r == null
        ? const LoyaltySettings()
        : LoyaltySettings(fcfaPerPoint: r['fcfa_per_point'] as int, redeemPoints: r['redeem_points'] as int, redeemValue: r['redeem_value'] as int);
  }

  Future<void> saveSettings(Actor actor, LoyaltySettings s) async {
    for (final v in [s.fcfaPerPoint, s.redeemPoints, s.redeemValue]) {
      if (v <= 0 || v > 1000000) throw LoyaltyError('Chaque valeur doit être un nombre positif.');
    }
    final now = events.now();
    await events.record(actor, 'loyalty_settings.updated',
        {'fcfa_per_point': s.fcfaPerPoint, 'redeem_points': s.redeemPoints, 'redeem_value': s.redeemValue},
        apply: () => db.upsertRow('loyalty_settings', {
              'id': actor.shopId, 'fcfa_per_point': s.fcfaPerPoint, 'redeem_points': s.redeemPoints, 'redeem_value': s.redeemValue, 'updated_at': now,
            }));
  }

  /// Appelé dans la transaction de la vente : points gagnés (rien pour le client divers).
  Future<int> earnInTransaction(Actor actor, String? customerId, String saleId, int total, String now) async {
    if (customerId == null) return 0;
    final c = await db.row('SELECT is_default FROM customers WHERE id = ?', [customerId]);
    if (c == null || c['is_default'] == 1) return 0;
    final points = (await settings(actor.shopId)).pointsFor(total);
    if (points > 0) await _move(actor.shopId, customerId, saleId, 'earn', points, now);
    return points;
  }

  /// Appelé dans la transaction d'une annulation : points gagnés repris, points convertis rendus.
  Future<void> reverseInTransaction(Actor actor, String? customerId, String saleId, String now) async {
    if (customerId == null) return;
    final net = (await db.scalar("SELECT COALESCE(SUM(points), 0) FROM loyalty_movements WHERE sale_id = ? AND type IN ('earn', 'redeem')", [saleId])) as int;
    if (net != 0) await _move(actor.shopId, customerId, saleId, 'reverse', -net, now);
  }

  /// Nombre de conversions possibles avec le solde du client.
  static int redeemable(int points, LoyaltySettings s) => points <= 0 ? 0 : points ~/ s.redeemPoints;

  /// Convertit [times] paquets de points en remise pour la vente [saleId] (à valider juste après).
  /// Renvoie la remise en FCFA.
  Future<int> redeem(Actor actor, String customerId, String saleId, {int times = 1}) async {
    final c = await db.row('SELECT points, is_default FROM customers WHERE id = ? AND shop_id = ?', [customerId, actor.shopId]);
    if (c == null || c['is_default'] == 1) throw LoyaltyError('Choisis un client nommé pour utiliser des points.');
    final s = await settings(actor.shopId);
    final points = s.redeemPoints * times;
    if (times <= 0 || points > (c['points'] as int)) throw LoyaltyError('Pas assez de points (il en faut ${s.redeemPoints}).');
    final now = events.now();
    await events.record(actor, 'loyalty.redeemed', {'redemption_id': events.newId(), 'customer_id': customerId, 'points': points, 'sale_id': saleId},
        apply: () => _move(actor.shopId, customerId, saleId, 'redeem', -points, now));
    return s.redeemValue * times;
  }

  Future<void> _move(String shopId, String customerId, String? saleId, String type, int points, String now) async {
    await db.insertRow('loyalty_movements', {
      'id': events.newId(), 'shop_id': shopId, 'customer_id': customerId, 'sale_id': saleId, 'type': type, 'points': points, 'occurred_at': now,
    });
    await db.exec('UPDATE customers SET points = points + ?, updated_at = ? WHERE id = ?', [points, now, customerId]);
  }
}
