import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/sync_engine.dart';
import 'package:kolo/features/catalog/catalog_service.dart';

// Sortie de phase 0 (T035) : deux téléphones hors ligne créent chacun 50 événements, puis synchronisent.
// Les envois exacts sont enregistrés pour que le serveur les rejoue (server/tests/Api/TwoDevicesSyncTest.php).
const shopId = 'a0000000-0000-4000-8000-000000000002';
const userId = 'b0000000-0000-4000-8000-000000000002';
const devices = ['d0000000-0000-4000-8000-00000000000a', 'd0000000-0000-4000-8000-00000000000b'];

/// Réseau simulé : coupé, puis rétabli ; chaque envoi est gardé tel quel.
class RecordingTransport implements SyncTransport {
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

  test('deux téléphones hors ligne : 2 × 50 événements, aucun perdu, aucun en double, séquence continue', () async {
    final export = <Map<String, Object?>>[];
    for (final (i, deviceId) in devices.indexed) {
      final db = KoloDatabase(NativeDatabase.memory());
      var n = 0;
      final events = EventStore(db,
          now: () => '2026-12-24T08:${(n % 60).toString().padLeft(2, '0')}:00.000Z',
          newId: () => 'e${i}0${(++n).toRadixString(16).padLeft(5, '0')}-0000-4000-8000-${deviceId.substring(24)}');
      final catalog = CatalogService(db, events);
      final actor = Actor(deviceId: deviceId, shopId: shopId, userId: userId);
      for (var k = 1; k <= 50; k++) {
        await catalog.upsertCategory(actor, name: 'Rayon ${String.fromCharCode(65 + i)}${k.toString().padLeft(2, '0')}', color: '#14804F');
      }

      final transport = RecordingTransport();
      final engine = SyncEngine(db, transport, deviceId: deviceId);
      final offline = await engine.run();
      expect(offline.error?.isNetwork, isTrue, reason: 'hors ligne : rien ne part, rien ne se perd');
      expect(await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'"), 50);

      transport.online = true;
      final synced = await engine.run();
      expect(synced.error, isNull);
      expect(synced.pushed, 50);
      expect(await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'"), 0, reason: 'compteur à 0');
      final sent = transport.pushes.expand((p) => p).toList();
      expect(sent.map((e) => e['device_seq']), List.generate(50, (k) => k + 1), reason: 'séquence continue, sans doublon');
      expect(sent.map((e) => e['event_id']).toSet().length, 50);

      // Une seconde synchro n'envoie plus rien.
      expect((await engine.run()).pushed, 0);
      export.add({'device_id': deviceId, 'pushes': transport.pushes});
      await db.close();
    }

    final out = File('../server/tests/fixtures/mobile_two_devices.json');
    out.parent.createSync(recursive: true);
    out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'shop_id': shopId, 'user_id': userId, 'devices': export}));
  });
}
