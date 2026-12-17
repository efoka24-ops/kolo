import '../../core/api/api_client.dart';
import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/sync/sync_engine.dart';

class TeamError implements Exception {
  TeamError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Équipe (US7). Le code d'activation vient du serveur : ces actions demandent du réseau.
class TeamService {
  TeamService(this.db, this.events, this.engine, this.api);
  final KoloDatabase db;
  final EventStore events;
  final SyncEngine engine;
  final ApiClient api;

  Future<List<Map<String, Object?>>> members(String shopId) => db.rows(
      "SELECT * FROM members WHERE shop_id = ? AND role <> 'owner' AND membership_id IS NOT NULL ORDER BY status, name COLLATE NOCASE", [shopId]);

  /// Ajoute un membre et renvoie son identifiant d'équipe.
  Future<String> add(Actor actor, {required String name, required String msisdn, required String role, String? email, bool canCancel = false}) async {
    if (name.trim().isEmpty) throw TeamError('Indique son nom.');
    final id = events.newId();
    final userId = events.newId();
    await _online();
    await _send(actor, 'membership.created', {
      'membership_id': id, 'user_id': userId, 'user_name': name.trim(), 'user_msisdn': msisdn,
      'user_email': email, 'role': role, 'can_cancel_sales': canCancel,
    }, apply: () => db.insertRow('members', {
          'user_id': userId, 'shop_id': actor.shopId, 'membership_id': id, 'name': name.trim(), 'role': role,
          'can_cancel_sales': canCancel ? 1 : 0, 'status': 'active',
        }), undo: () => db.exec('DELETE FROM members WHERE membership_id = ?', [id]));
    return id;
  }

  Future<void> setActive(Actor actor, String membershipId, bool active) async {
    Future<void> set(String s) => db.exec('UPDATE members SET status = ? WHERE membership_id = ?', [s, membershipId]);
    await _online();
    await _send(actor, active ? 'membership.enabled' : 'membership.disabled', {'membership_id': membershipId},
        apply: () => set(active ? 'active' : 'disabled'), undo: () => set(active ? 'disabled' : 'active'));
  }

  Future<String> activationCode(String membershipId) async =>
      (await api.post('/memberships/$membershipId/activation-code', const {}))['code'] as String;

  Future<void> _online() async {
    final r = await engine.run(wait: true);
    if (!r.ok) throw TeamError(r.error!.isNetwork ? 'Connecte-toi à Internet pour gérer ton équipe.' : r.error!.message);
  }

  Future<void> _send(Actor actor, String type, Map<String, Object?> payload, {required Future<void> Function() apply, required Future<void> Function() undo}) async {
    final e = await events.record(actor, type, payload, apply: apply);
    final r = await engine.run(wait: true);
    final sent = await db.row('SELECT status, last_error FROM outbox WHERE event_id = ?', [e.eventId]);
    if (sent!['status'] != 'acked') throw TeamError('${r.error?.message ?? 'Envoi interrompu.'} Ce changement partira au retour du réseau.');
    if (sent['last_error'] != null) {
      await undo();
      throw TeamError(sent['last_error'] as String);
    }
  }
}
