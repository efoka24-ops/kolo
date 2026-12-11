import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../db/database.dart';
import 'hash_chain.dart';

/// Contexte de l'appareil et de la personne qui agit.
class Actor {
  const Actor({required this.deviceId, required this.shopId, required this.userId, this.sessionId});
  final String deviceId;
  final String shopId;
  final String userId;
  final String? sessionId;

  Actor withSession(String? id) => Actor(deviceId: deviceId, shopId: shopId, userId: userId, sessionId: id);
}

class RecordedEvent {
  const RecordedEvent(this.eventId, this.deviceSeq, this.hash);
  final String eventId;
  final int deviceSeq;
  final String hash;
}

/// Écriture locale d'abord (constitution I) : dans UNE transaction SQLite, on applique la
/// projection aux tables de lecture, on ajoute l'événement chaîné au journal et à l'outbox.
/// Si l'une des trois écritures échoue, rien n'est écrit.
class EventStore {
  EventStore(this.db, {String Function()? now, String Function()? newId})
      : _now = now ?? (() => DateTime.now().toUtc().toIso8601String()),
        _newId = newId ?? (() => const Uuid().v4());

  final KoloDatabase db;
  final String Function() _now;
  final String Function() _newId;

  String newId() => _newId();
  String now() => _now();

  Future<RecordedEvent> record(
    Actor actor,
    String type,
    Map<String, Object?> payload, {
    Future<void> Function()? apply,
  }) {
    return db.transaction(() async {
      if (apply != null) await apply();
      final last = await db.row('SELECT device_seq, hash FROM local_events ORDER BY device_seq DESC LIMIT 1');
      final seq = ((last?['device_seq'] as int?) ?? 0) + 1;
      final prev = (last?['hash'] as String?) ?? HashChain.genesis;
      final eventId = _newId();
      final hash = HashChain.compute(
        prevHash: prev, eventId: eventId, deviceId: actor.deviceId, deviceSeq: seq, type: type, payload: payload);
      await db.insertRow('local_events', {
        'event_id': eventId,
        'shop_id': actor.shopId,
        'device_seq': seq,
        'type': type,
        'payload': jsonEncode(payload),
        'user_id': actor.userId,
        'session_id': actor.sessionId,
        'occurred_at': _now(),
        'prev_hash': prev,
        'hash': hash,
      });
      await db.insertRow('outbox', {'event_id': eventId});
      return RecordedEvent(eventId, seq, hash);
    });
  }

  Future<int> pendingCount() async =>
      (await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'")) as int;

  /// Vérifie la chaîne locale de bout en bout (utile avant un envoi et en test).
  Future<bool> verifyChain(String deviceId) async {
    var prev = HashChain.genesis;
    var expectedSeq = 1;
    for (final e in await db.rows('SELECT * FROM local_events ORDER BY device_seq')) {
      if (e['device_seq'] != expectedSeq || e['prev_hash'] != prev) return false;
      final h = HashChain.compute(
        prevHash: prev,
        eventId: e['event_id'] as String,
        deviceId: deviceId,
        deviceSeq: e['device_seq'] as int,
        type: e['type'] as String,
        payload: (jsonDecode(e['payload'] as String) as Map).cast<String, Object?>(),
      );
      if (h != e['hash']) return false;
      prev = h;
      expectedSeq++;
    }
    return true;
  }
}
