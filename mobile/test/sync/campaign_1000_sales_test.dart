// T098 (US8, SC-007 / SC-009) : 1 000 ventes hors ligne sur 3 téléphones du même commerce, puis synchro.
// Chaque téléphone : caisse ouverte, ses ventes, clôture, le tout sans réseau ; puis envoi par lots.
// Les envois exacts sont gardés (gzip) pour que le serveur les rejoue et lance kolo:verify-chain
// (server/tests/Api/CampaignSyncTest.php).
import 'dart:convert';
import 'dart:io';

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

const shopId = 'a0000000-0000-4000-8000-000000000098';
const userId = 'b0000000-0000-4000-8000-000000000098';
const customer = 'c0000000-0000-4000-8000-000000000098';
const phones = [
  // Trois personnes, chacune à sa caisse : la propriétaire et deux caissiers.
  ('d0000000-0000-4000-8000-00000000098a', 'C01', 334, userId),
  ('d0000000-0000-4000-8000-00000000098b', 'C02', 333, 'b0000000-0000-4000-8000-00000000098b'),
  ('d0000000-0000-4000-8000-00000000098c', 'C03', 333, 'b0000000-0000-4000-8000-00000000098c'),
];

class Recorder implements SyncTransport {
  bool online = false;
  final pushes = <List<Map<String, Object?>>>[];

  @override
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events) async {
    if (!online) throw ApiError(0, 'network', 'Pas de réseau');
    pushes.add(events);
    return {'acks': [for (final e in events) {'event_id': e['event_id'], 'status': 'applied'}]};
  }

  @override
  Future<Map<String, dynamic>> pull(String cursor, int limit) async {
    if (!online) throw ApiError(0, 'network', 'Pas de réseau');
    return {'changes': <Object>[], 'next_cursor': cursor, 'has_more': false};
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('1 000 ventes hors ligne sur 3 téléphones : aucune perte, aucun doublon, aucun trou par série', () async {
    final products = <(String, String, int)>[];
    final export = <Map<String, Object?>>[];
    var totalSales = 0;
    final watch = Stopwatch()..start();

    for (final (i, (deviceId, series, count, person)) in phones.indexed) {
      final db = KoloDatabase(NativeDatabase.memory());
      var n = 0;
      var tick = 0;
      final start = DateTime.utc(2026, 12, 24, 7 + i);
      final events = EventStore(db,
          now: () => start.add(Duration(seconds: tick++)).toIso8601String(),
          newId: () => 'e${i}${(++n).toRadixString(16).padLeft(6, '0')}-0000-4000-8000-${deviceId.substring(24)}');
      final catalog = CatalogService(db, events);
      final cash = CashSessionService(db, events);
      final sales = SaleService(db, events);
      final actor = Actor(deviceId: deviceId, shopId: shopId, userId: person);
      await db.insertRow('customers', {'id': customer, 'shop_id': shopId, 'name': 'Client divers', 'is_default': 1, 'updated_at': 'x'});

      if (i == 0) {
        // Le premier téléphone crée le catalogue ; les deux autres l'ont reçu avant de perdre le réseau.
        for (final (name, price) in [('Riz 1 kg', 2000), ('Sucre 1 kg', 1000), ('Huile 1 L', 1500), ('Savon', 500), ('Eau 1,5 L', 400)]) {
          products.add((await catalog.createProduct(actor, name: name, salePrice: price, initialStock: '5000'), name, price));
        }
      } else {
        for (final (id, name, price) in products) {
          await db.insertRow('products', {'id': id, 'shop_id': shopId, 'name': name, 'sale_price': price, 'stock_milli': 5000000, 'updated_at': 'x'});
        }
      }

      final session = await cash.open(actor, 20000);
      final a = actor.withSession(session);
      var takings = 0;
      for (var k = 0; k < count; k++) {
        final cart = Cart()..customerId = customer;
        for (var q = 0; q <= k % 3; q++) {
          final (id, name, price) = products[(k + q + i) % products.length];
          cart.add(productId: id, name: name, unitPrice: price);
        }
        takings += cart.total;
        await sales.payCash(a, cart, seriesPrefix: series, received: cart.total);
      }
      expect((await cash.close(a, session, counted: 20000 + takings)).gap, 0);
      totalSales += count;

      final local = await db.scalar('SELECT COUNT(*) FROM local_events') as int;
      final tickets = (await db.rows('SELECT ticket_no FROM sales ORDER BY ticket_no')).map((r) => r['ticket_no']).toList();
      expect(tickets, [for (var k = 1; k <= count; k++) '$series-${k.toString().padLeft(6, '0')}'], reason: 'série $series sans trou');

      final transport = Recorder();
      final engine = SyncEngine(db, transport, deviceId: deviceId);
      expect((await engine.run()).error?.isNetwork, isTrue);
      transport.online = true;
      final synced = await engine.run();
      expect(synced.error, isNull);
      expect(synced.pushed, local);
      expect(await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'"), 0);
      final sent = transport.pushes.expand((p) => p).toList();
      expect(sent.map((e) => e['device_seq']), List.generate(local, (k) => k + 1), reason: 'aucun trou, aucun doublon');
      expect(sent.where((e) => e['type'] == 'sale.validated').length, count);
      expect(await events.verifyChain(deviceId), isTrue);
      export.add({'device_id': deviceId, 'user_id': person, 'series_prefix': series, 'events': local, 'sales': count, 'pushes': transport.pushes});
      await db.close();
    }

    expect(totalSales, 1000);
    final json = jsonEncode({'shop_id': shopId, 'user_id': userId, 'customer_id': customer, 'devices': export});
    final out = File('../server/tests/fixtures/mobile_campaign_1000.json.gz');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(GZipCodec(level: 9).encode(utf8.encode(json)));
    // ignore: avoid_print
    print('Campagne : 1 000 ventes sur 3 téléphones en ${watch.elapsedMilliseconds} ms ; fichier ${out.lengthSync() ~/ 1024} Ko.');
  });
}
