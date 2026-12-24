import 'dart:convert';

import '../api/api_client.dart';
import '../db/database.dart';

/// Ce dont le moteur a besoin du serveur (permet de le tester sans réseau).
abstract class SyncTransport {
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events);
  Future<Map<String, dynamic>> pull(String cursor, int limit);
}

class ApiSyncTransport implements SyncTransport {
  ApiSyncTransport(this.api);
  final ApiClient api;

  @override
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events) =>
      api.post('/sync/push', {'device_id': deviceId, 'events': events});

  @override
  Future<Map<String, dynamic>> pull(String cursor, int limit) =>
      api.get('/sync/pull', query: {'cursor': cursor, 'limit': limit});
}

class SyncResult {
  SyncResult({this.pushed = 0, this.flagged = 0, this.rejected = 0, this.pulled = 0, this.error});
  int pushed;
  int flagged;
  int rejected;
  int pulled;
  ApiError? error;
  bool get ok => error == null;
}

/// Synchro (FR-045 à FR-049) : envoi par lots de 200 dans l'ordre, retrait de l'outbox
/// seulement après accusé, puis réception des changements jusqu'à has_more = false.
class SyncEngine {
  SyncEngine(this.db, this.transport, {required this.deviceId, this.applyChange, String Function()? now})
      : _now = now ?? (() => DateTime.now().toUtc().toIso8601String());

  static const batchSize = 200;
  static const pullLimit = 500;

  final KoloDatabase db;
  final SyncTransport transport;
  final String deviceId;

  /// Applique un changement reçu aux tables locales (fourni par les fonctionnalités).
  final Future<void> Function(Map<String, dynamic> change)? applyChange;
  final String Function() _now;
  Future<SyncResult>? _current;

  /// Une seule synchro à la fois. Avec [wait], attend celle en cours puis en lance une complète
  /// (sinon un événement écrit entre-temps pourrait ne pas être parti).
  Future<SyncResult> run({bool wait = false}) async {
    if (_current != null) {
      if (!wait) return SyncResult();
      while (_current != null) {
        await _current;
      }
    }
    final job = _run();
    _current = job;
    try {
      return await job;
    } finally {
      _current = null;
    }
  }

  Future<SyncResult> _run() async {
    final result = SyncResult();
    try {
      await _push(result);
      await _pull(result);
      await _setState('last_success_at', _now());
    } on ApiError catch (e) {
      result.error = e;
      await _setState('last_error', '${e.status} ${e.code}');
    }
    return result;
  }

  Future<void> _push(SyncResult result) async {
    while (true) {
      final batch = await db.rows(
        'SELECT e.* FROM local_events e JOIN outbox o ON o.event_id = e.event_id '
        "WHERE o.status = 'pending' ORDER BY e.device_seq LIMIT $batchSize",
      );
      if (batch.isEmpty) return;
      final events = batch.map((e) => <String, Object?>{
            'event_id': e['event_id'],
            'shop_id': e['shop_id'],
            'device_seq': e['device_seq'],
            'type': e['type'],
            'occurred_at': e['occurred_at'],
            'user_id': e['user_id'],
            if (e['session_id'] != null) 'session_id': e['session_id'],
            'payload': jsonDecode(e['payload'] as String),
            'prev_hash': e['prev_hash'],
            'hash': e['hash'],
          }).toList();
      final Map<String, dynamic> response;
      try {
        response = await transport.push(deviceId, events);
      } on ApiError catch (e) {
        if (!e.isNetwork) {
          await db.exec("UPDATE outbox SET attempts = attempts + 1, last_error = ? WHERE status = 'pending'", [e.code]);
        }
        rethrow;
      }
      final acks = (response['acks'] as List? ?? const []).cast<Map<String, dynamic>>();
      await db.transaction(() async {
        for (final ack in acks) {
          final status = ack['status'] as String?;
          // Un événement refusé reste au journal local mais quitte l'outbox : le serveur l'a conservé.
          await db.exec("UPDATE outbox SET status = 'acked', last_error = ? WHERE event_id = ?",
              [status == 'rejected' ? (ack['reason'] ?? 'rejected') : null, ack['event_id']]);
          switch (status) {
            case 'applied' || 'duplicate':
              result.pushed++;
            case 'flagged':
              result.pushed++;
              result.flagged++;
            case 'rejected':
              result.rejected++;
          }
        }
      });
      if (acks.length < batch.length) return; // accusés partiels : on reprendra plus tard
    }
  }

  Future<void> _pull(SyncResult result) async {
    var cursor = await _state('pull_cursor') ?? '0';
    while (true) {
      final page = await transport.pull(cursor, pullLimit);
      final changes = (page['changes'] as List? ?? const []).cast<Map<String, dynamic>>();
      await db.transaction(() async {
        for (final c in changes) {
          if (applyChange != null) await applyChange!(c.cast<String, dynamic>());
          result.pulled++;
        }
        cursor = page['next_cursor']?.toString() ?? cursor;
        await _setState('pull_cursor', cursor);
        // Heure du serveur : protège l'échéance de l'abonnement contre une horloge reculée.
        if (page['server_time'] is String) await _setState('server_time_seen', page['server_time'] as String);
        // Fonctions ouvertes par le serveur (TRU GROUP Money…).
        if (page['features'] is Map) {
          for (final f in (page['features'] as Map).entries) {
            await _setState('feature.${f.key}', f.value == true ? '1' : '0');
          }
        }
      });
      if (page['has_more'] != true) return;
    }
  }

  Future<String?> _state(String key) async => (await db.scalar('SELECT value FROM sync_state WHERE key = ?', [key])) as String?;

  Future<void> _setState(String key, String value) =>
      db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', [key, value]);

  /// Date de la dernière synchro réussie (bannière « pas de sauvegarde depuis 24 h »).
  Future<DateTime?> lastSuccess() async {
    final v = await _state('last_success_at');
    return v == null ? null : DateTime.tryParse(v);
  }
}
