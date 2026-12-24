// T071 (US5) : une journée entière sans réseau, puis la synchro.
// Ouverture, 12 ventes, clôture hors ligne ; au retour du réseau, la réponse du premier envoi se perd
// (le serveur a pourtant tout reçu) ; le renvoi ne crée aucun doublon et le compteur revient à 0.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/sync_engine.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/sale_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000071';
const userId = 'b0000000-0000-4000-8000-000000000071';
const deviceId = 'd0000000-0000-4000-8000-000000000071';
const customer = 'c0000000-0000-4000-8000-000000000071';

/// Serveur simulé : garde chaque événement une seule fois (clé event_id), comme le vrai.
class FlakyServer implements SyncTransport {
  bool online = false;
  bool loseNextResponse = false;
  final stored = <String, Map<String, Object?>>{};
  var calls = 0;

  @override
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events) async {
    if (!online) throw ApiError(0, 'network', 'Pas de réseau');
    calls++;
    final acks = <Map<String, Object?>>[];
    for (final e in events) {
      final id = e['event_id']! as String;
      acks.add({'event_id': id, 'status': stored.containsKey(id) ? 'duplicate' : 'applied'});
      stored.putIfAbsent(id, () => e);
    }
    if (loseNextResponse) {
      loseNextResponse = false;
      throw ApiError(0, 'network', 'Réseau coupé pendant la réponse');
    }
    return {'acks': acks};
  }

  @override
  Future<Map<String, dynamic>> pull(String cursor, int limit) async {
    if (!online) throw ApiError(0, 'network', 'Pas de réseau');
    return {'changes': <Object>[], 'next_cursor': cursor, 'has_more': false};
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('journée hors ligne : 12 ventes et clôture, puis synchro sans perte ni doublon malgré une coupure', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var n = 0;
    final events = EventStore(db, newId: () {
      n++;
      return 'e${n.toRadixString(16).padLeft(7, '0')}-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}';
    });
    final catalog = CatalogService(db, events);
    final cash = CashSessionService(db, events);
    final sales = SaleService(db, events);
    const actor = Actor(deviceId: deviceId, shopId: shopId, userId: userId);
    await db.insertRow('customers', {'id': customer, 'shop_id': shopId, 'name': 'Client divers', 'is_default': 1, 'updated_at': 'x'});
    final server = FlakyServer();
    final engine = SyncEngine(db, server, deviceId: deviceId);

    // Toute la journée en mode avion.
    final riz = await catalog.createProduct(actor, name: 'Riz 1 kg', salePrice: 2000, initialStock: '50');
    final session = await cash.open(actor, 50000);
    final a = actor.withSession(session);
    var total = 0;
    for (var k = 1; k <= 12; k++) {
      final cart = Cart()..customerId = customer;
      for (var q = 0; q < (k % 3) + 1; q++) {
        cart.add(productId: riz, name: 'Riz 1 kg', unitPrice: 2000);
      }
      total += cart.total;
      await sales.payCash(a, cart, seriesPrefix: 'C01', received: cart.total);
      final attempt = await engine.run();
      expect(attempt.error?.isNetwork, isTrue, reason: 'pas de réseau : la vente se fait quand même');
    }
    final closing = await cash.close(a, session, counted: 50000 + total);
    expect(closing.gap, 0);

    final pending = await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'") as int;
    final local = await db.scalar('SELECT COUNT(*) FROM local_events') as int;
    expect(pending, local, reason: 'tout attend, rien n’est parti');
    expect(await db.scalar("SELECT COUNT(*) FROM local_events WHERE type = 'sale.validated'"), 12);
    final tickets = (await db.rows('SELECT ticket_no FROM sales ORDER BY ticket_no')).map((r) => r['ticket_no']).toList();
    expect(tickets, [for (var k = 1; k <= 12; k++) 'C01-${k.toString().padLeft(6, '0')}'], reason: 'tickets sans trou');

    // Retour du réseau, mais la réponse du premier envoi se perd.
    server
      ..online = true
      ..loseNextResponse = true;
    final cut = await engine.run();
    expect(cut.error?.isNetwork, isTrue);
    expect(server.stored.length, local, reason: 'le serveur a tout reçu');
    expect(await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'"), local, reason: 'le téléphone ne le sait pas encore');

    // Synchro suivante : renvoi, reconnu comme déjà reçu.
    final retry = await engine.run();
    expect(retry.error, isNull);
    expect(retry.pushed, local);
    expect(await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'"), 0, reason: 'compteur à 0');
    expect(server.stored.length, local, reason: 'aucun doublon côté serveur');
    expect(server.stored.values.where((e) => e['type'] == 'sale.validated').length, 12, reason: 'aucune vente perdue');
    final seqs = server.stored.values.map((e) => e['device_seq']! as int).toList()..sort();
    expect(seqs, List.generate(local, (k) => k + 1), reason: 'séquence continue');
    expect(await events.verifyChain(deviceId), isTrue);
    expect((await engine.run()).pushed, 0, reason: 'plus rien à envoyer');
  });
}
