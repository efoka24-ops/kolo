import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../app/session.dart';
import '../db/database.dart';
import '../events/event_store.dart';
import 'biometrics.dart';

class PinError implements Exception {
  PinError(this.message);
  final String message;
  @override
  String toString() => message;
}

class PinResult {
  const PinResult({required this.ok, this.remaining = 0, this.lockedUntil});
  final bool ok;
  final int remaining;
  final DateTime? lockedUntil;
}

/// Paramètres d'un calcul d'empreinte, transmissibles à un isolate.
typedef PinInput = ({String pin, String salt, int iterations});

/// PBKDF2-HMAC-SHA256, un seul bloc de 32 octets (RFC 8018).
String pbkdf2(PinInput i) {
  final mac = Hmac(sha256, utf8.encode(i.pin));
  var u = mac.convert([...base64.decode(i.salt), 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var n = 1; n < i.iterations; n++) {
    u = mac.convert(u).bytes;
    for (var k = 0; k < out.length; k++) {
      out[k] ^= u[k];
    }
  }
  return base64.encode(out);
}

/// PIN lié à ce téléphone (FR-006 à FR-008) : jamais transmis, seule son empreinte salée est gardée,
/// dans le stockage sécurisé. Cinq erreurs bloquent la personne 15 minutes.
class PinService {
  PinService(this.db, this.vault, this.events, {Future<String> Function(PinInput)? derive, DateTime Function()? clock, this.iterations = 100000, this.biometrics})
      : _derive = derive ?? ((i) => compute(pbkdf2, i)),
        _clock = clock ?? DateTime.now;

  static const maxTries = 5;
  static const lockDuration = Duration(minutes: 15);

  final KoloDatabase db;
  final TokenVault vault;
  final EventStore events;
  final int iterations;
  final Biometrics? biometrics;
  final Future<String> Function(PinInput) _derive;
  final DateTime Function() _clock;

  static String keyOf(String userId) => 'kolo_pin_$userId';
  static String bioKeyOf(String userId) => 'kolo_bio_$userId';

  /// Le téléphone a un lecteur d'empreinte avec au moins une empreinte enregistrée.
  Future<bool> biometricsAvailable() async => await biometrics?.available() ?? false;

  /// La personne a choisi d'ouvrir sa session avec l'empreinte sur ce téléphone (et a un PIN).
  Future<bool> biometricsEnabled(String userId) async =>
      await vault.readKey(bioKeyOf(userId)) == '1' && await hasPin(userId) && await biometricsAvailable();

  Future<void> setBiometrics(String userId, bool on) => vault.writeKey(bioKeyOf(userId), on ? '1' : null);

  /// Ouvre la session par l'empreinte. Ne contourne pas le blocage : une personne bloquée attend
  /// les 15 minutes, empreinte ou non. Un échec d'empreinte ne compte pas comme un PIN faux
  /// (le téléphone a son propre blocage du capteur) : on retombe simplement sur le PIN.
  Future<PinResult> verifyBiometrics(Actor actor) async {
    final id = actor.userId;
    final locked = await lockedUntil(id);
    if (locked != null) return PinResult(ok: false, lockedUntil: locked);
    if (!await biometricsEnabled(id)) return const PinResult(ok: false);
    if (!await biometrics!.authenticate('Ouvre ta session Kolo')) return const PinResult(ok: false);
    await _reset(id);
    return const PinResult(ok: true);
  }

  Future<bool> hasPin(String userId) async => await vault.readKey(keyOf(userId)) != null;

  Future<int?> length(String userId) async {
    final raw = await vault.readKey(keyOf(userId));
    return raw == null ? null : (jsonDecode(raw) as Map)['length'] as int;
  }

  Future<void> setPin(String userId, String pin) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) throw PinError('Choisis un code de 4 à 6 chiffres.');
    if (RegExp(r'^(\d)\1+$').hasMatch(pin) || '0123456789'.contains(pin)) throw PinError('Ce code est trop facile à deviner.');
    final rnd = Random.secure();
    final salt = base64.encode(List.generate(16, (_) => rnd.nextInt(256)));
    final hash = await _derive((pin: pin, salt: salt, iterations: iterations));
    await vault.writeKey(keyOf(userId), jsonEncode({'salt': salt, 'hash': hash, 'iterations': iterations, 'length': pin.length}));
    await _reset(userId);
  }

  Future<void> clear(String userId) async {
    await vault.writeKey(keyOf(userId), null);
    await vault.writeKey(bioKeyOf(userId), null);
    await _reset(userId);
  }

  Future<DateTime?> lockedUntil(String userId) async {
    final until = DateTime.tryParse(await _get('until.$userId') ?? '');
    return until != null && until.isAfter(_clock()) ? until : null;
  }

  Future<PinResult> verify(Actor actor, String pin) async {
    final id = actor.userId;
    final locked = await lockedUntil(id);
    if (locked != null) return PinResult(ok: false, lockedUntil: locked);
    final raw = await vault.readKey(keyOf(id));
    if (raw == null) return const PinResult(ok: false);
    final saved = jsonDecode(raw) as Map;
    final hash = await _derive((pin: pin, salt: saved['salt'] as String, iterations: saved['iterations'] as int));
    if (hash == saved['hash']) {
      await _reset(id);
      return const PinResult(ok: true);
    }
    final total = int.parse(await _get('total.$id') ?? '0') + 1;
    await _set('total.$id', '$total');
    await events.record(actor, 'pin.failed', {'user_id': id, 'count': total});
    if (total % maxTries == 0) {
      final until = _clock().add(lockDuration);
      await _set('until.$id', until.toIso8601String());
      return PinResult(ok: false, lockedUntil: until);
    }
    return PinResult(ok: false, remaining: maxTries - total % maxTries);
  }

  Future<void> _reset(String id) => db.exec('DELETE FROM sync_state WHERE key IN (?, ?)', ['pin.total.$id', 'pin.until.$id']);
  Future<String?> _get(String k) async => await db.scalar('SELECT value FROM sync_state WHERE key = ?', ['pin.$k']) as String?;
  Future<void> _set(String k, String v) => db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['pin.$k', v]);
}
