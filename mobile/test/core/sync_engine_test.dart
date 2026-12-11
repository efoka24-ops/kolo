import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/events/hash_chain.dart';
import 'package:kolo/core/sync/sync_engine.dart';

/// Serveur simulé : mêmes règles que EventIngestor (doublon, séquence, empreinte).
class FakeServer implements SyncTransport {
  final received = <String, Map<String, Object?>>{};
  int lastSeq = 0;
  String lastHash = HashChain.genesis;
  bool offline = false;
  int? cutAfter; // n'accuse qu'une partie du lot (coupure réseau simulée)
  final changes = <Map<String, Object?>>[];

  @override
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events) async {
    if (offline) throw ApiError(0, 'network', 'hors ligne');
    final acks = <Map<String, Object?>>[];
    for (final e in events) {
      if (cutAfter != null && acks.length >= cutAfter!) break;
      final id = e['event_id'] as String;
      if (received.containsKey(id)) {
        acks.add({'event_id': id, 'status': 'duplicate'});
        continue;
      }
      final seq = e['device_seq'] as int;
      if (seq != lastSeq + 1) throw ApiError(409, 'sequence_gap', 'trou');
      final h = HashChain.compute(
          prevHash: lastHash, eventId: id, deviceId: deviceId, deviceSeq: seq, type: e['type'] as String,
          payload: (e['payload'] as Map).cast<String, Object?>());
      if (h != e['hash'] || e['prev_hash'] != lastHash) throw ApiError(409, 'hash_mismatch', 'chaîne');
      received[id] = e;
      lastSeq = seq;
      lastHash = h;
      acks.add({'event_id': id, 'status': 'applied'});
    }
    return {'acks': acks};
  }

  @override
  Future<Map<String, dynamic>> pull(String cursor, int limit) async {
    if (offline) throw ApiError(0, 'network', 'hors ligne');
    final start = int.parse(cursor);
    final page = changes.skip(start).take(limit).toList();
    return {'changes': page, 'next_cursor': '${start + page.length}', 'has_more': start + page.length < changes.length};
  }
}

void main() {
  late KoloDatabase db;
  late EventStore store;
  const actor = Actor(deviceId: 'dev-1', shopId: 'shop-1', userId: 'user-1');

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    store = EventStore(db);
  });
  tearDown(() => db.close());

  Future<void> record(int n) async {
    for (var i = 0; i < n; i++) {
      await store.record(actor, 'customer.upserted', {'customer_id': 'c$i', 'name': 'Client $i'});
    }
  }

  test("l'écriture est atomique : projection en échec, rien au journal", () async {
    await expectLater(
      store.record(actor, 'product.created', {'product_id': 'p1'}, apply: () async {
        await db.insertRow('categories', {'id': 'x', 'shop_id': 'shop-1', 'name': 'A', 'color': '#000000', 'updated_at': 'now'});
        throw StateError('échec de projection');
      }),
      throwsStateError,
    );
    expect(await db.scalar('SELECT COUNT(*) FROM local_events'), 0);
    expect(await db.scalar('SELECT COUNT(*) FROM categories'), 0);
    expect(await store.pendingCount(), 0);
  });

  test('chaîne locale continue et vérifiable', () async {
    await record(5);
    expect(await store.verifyChain('dev-1'), isTrue);
    await db.exec("UPDATE local_events SET payload = '{\"name\":\"modifié\"}' WHERE device_seq = 3");
    expect(await store.verifyChain('dev-1'), isFalse);
  });

  test('450 événements partent en 3 lots, outbox vidée seulement après accusé', () async {
    await record(450);
    final server = FakeServer();
    final engine = SyncEngine(db, server, deviceId: 'dev-1');
    final r = await engine.run();
    expect(r.ok, isTrue);
    expect(r.pushed, 450);
    expect(server.received.length, 450);
    expect(await store.pendingCount(), 0);
    expect(await engine.lastSuccess(), isNotNull);
  });

  test('coupure en plein lot puis reprise : aucune perte, aucun doublon', () async {
    await record(30);
    final server = FakeServer()..cutAfter = 12;
    final engine = SyncEngine(db, server, deviceId: 'dev-1');
    await engine.run();
    expect(await store.pendingCount(), 18);
    server.cutAfter = null;
    // Le téléphone renvoie aussi un lot déjà reçu (accusé perdu) : le serveur répond « duplicate ».
    await db.exec("UPDATE outbox SET status = 'pending' WHERE event_id IN (SELECT event_id FROM local_events WHERE device_seq <= 5)");
    final r = await engine.run();
    expect(r.ok, isTrue);
    expect(server.received.length, 30);
    expect(await store.pendingCount(), 0);
  });

  test('hors ligne : rien ne se perd, tout part au retour du réseau', () async {
    await record(10);
    final server = FakeServer()..offline = true;
    final engine = SyncEngine(db, server, deviceId: 'dev-1');
    final r1 = await engine.run();
    expect(r1.ok, isFalse);
    expect(r1.error!.isNetwork, isTrue);
    expect(await store.pendingCount(), 10);
    server.offline = false;
    expect((await engine.run()).pushed, 10);
  });

  test('pull : tous les changements appliqués, curseur conservé', () async {
    final server = FakeServer();
    for (var i = 0; i < 1200; i++) {
      server.changes.add({'entity': 'customer', 'id': 'c$i', 'op': 'upsert', 'data': {'name': 'C$i'}});
    }
    var applied = 0;
    final engine = SyncEngine(db, server, deviceId: 'dev-1', applyChange: (_) async => applied++);
    await engine.run();
    expect(applied, 1200);
    server.changes.add({'entity': 'customer', 'id': 'new', 'op': 'upsert', 'data': {}});
    await engine.run();
    expect(applied, 1201);
  });
}
