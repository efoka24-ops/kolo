import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/auth/pin_service.dart';
import '../core/db/database.dart';

/// Ce que le téléphone sait de la personne connectée et de son commerce.
class SessionData {
  const SessionData({
    required this.deviceId,
    this.token,
    this.userId,
    this.userName,
    this.shopId,
    this.shopName,
    this.role,
    this.seriesPrefix,
    this.defaultCustomerId,
    this.hasPin = false,
  });

  final String deviceId;
  final String? token;
  final String? userId;
  final String? userName;
  final String? shopId;
  final String? shopName;
  final String? role;
  final String? seriesPrefix;
  final String? defaultCustomerId;

  /// La personne a défini un PIN sur ce téléphone.
  final bool hasPin;

  bool get signedIn => token != null && userId != null;
  bool get ready => signedIn && shopId != null && seriesPrefix != null;
  /// Gérants et caissiers doivent avoir un PIN ; le propriétaire seul peut s'en passer.
  bool get mustSetPin => ready && !hasPin && role != 'owner';
  bool get isManager => role == 'owner' || role == 'manager';

  SessionData copyWith({
    String? token,
    String? userId,
    String? userName,
    String? shopId,
    String? shopName,
    String? role,
    String? seriesPrefix,
    String? defaultCustomerId,
    bool? hasPin,
  }) =>
      SessionData(
        deviceId: deviceId,
        token: token ?? this.token,
        userId: userId ?? this.userId,
        userName: userName ?? this.userName,
        shopId: shopId ?? this.shopId,
        shopName: shopName ?? this.shopName,
        role: role ?? this.role,
        seriesPrefix: seriesPrefix ?? this.seriesPrefix,
        defaultCustomerId: defaultCustomerId ?? this.defaultCustomerId,
        hasPin: hasPin ?? this.hasPin,
      );

  Map<String, String?> toMap() => {
        'user_id': userId,
        'user_name': userName,
        'shop_id': shopId,
        'shop_name': shopName,
        'role': role,
        'series_prefix': seriesPrefix,
        'default_customer_id': defaultCustomerId,
      };
}

/// Le jeton reste dans le stockage sécurisé du téléphone ; le reste dans la base locale.
abstract class TokenVault {
  Future<String?> read();
  Future<void> write(String? token);
  Future<String?> readKey(String key);
  Future<void> writeKey(String key, String? value);
}

class SecureTokenVault implements TokenVault {
  static const _key = 'kolo_device_token';
  final _storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => readKey(_key);
  @override
  Future<void> write(String? token) => writeKey(_key, token);
  @override
  Future<String?> readKey(String key) => _storage.read(key: key);
  @override
  Future<void> writeKey(String key, String? value) => value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value);
}

class MemoryTokenVault implements TokenVault {
  String? value;
  final keys = <String, String>{};
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
  @override
  Future<String?> readKey(String key) async => keys[key];
  @override
  Future<void> writeKey(String key, String? v) async => v == null ? keys.remove(key) : keys[key] = v;
}

class SessionStore {
  SessionStore(this.db, this.vault, this.newId);
  final KoloDatabase db;
  final TokenVault vault;
  final String Function() newId;

  Future<SessionData> load() async {
    final rows = await db.rows("SELECT key, value FROM sync_state WHERE key LIKE 'session.%' OR key = 'device_id'");
    final m = {for (final r in rows) r['key'] as String: r['value'] as String?};
    var deviceId = m['device_id'];
    if (deviceId == null) {
      deviceId = newId();
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [deviceId]);
    }
    return SessionData(
      deviceId: deviceId,
      token: await vault.read(),
      userId: m['session.user_id'],
      userName: m['session.user_name'],
      shopId: m['session.shop_id'],
      shopName: m['session.shop_name'],
      role: m['session.role'],
      seriesPrefix: m['session.series_prefix'],
      defaultCustomerId: m['session.default_customer_id'],
      hasPin: m['session.user_id'] != null && await vault.readKey(PinService.keyOf(m['session.user_id']!)) != null,
    );
  }

  Future<void> save(SessionData s) async {
    await vault.write(s.token);
    for (final e in s.toMap().entries) {
      await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['session.${e.key}', e.value]);
    }
    if (s.ready) {
      await vault.writeKey(_tokenKey(s.userId!), s.token);
      await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['person.${s.userId}', jsonEncode(s.toMap())]);
    }
  }

  static String _tokenKey(String userId) => 'kolo_token_$userId';

  /// Personnes activées sur ce téléphone, avec leur propre jeton.
  Future<List<SessionData>> persons(String deviceId) async {
    final out = <SessionData>[];
    for (final r in await db.rows("SELECT value FROM sync_state WHERE key LIKE 'person.%' ORDER BY key")) {
      final m = (jsonDecode(r['value'] as String) as Map).cast<String, dynamic>();
      final id = m['user_id'] as String;
      final token = await vault.readKey(_tokenKey(id));
      if (token == null) continue;
      out.add(SessionData(
        deviceId: deviceId, token: token, userId: id, userName: m['user_name'] as String?, shopId: m['shop_id'] as String?,
        shopName: m['shop_name'] as String?, role: m['role'] as String?, seriesPrefix: m['series_prefix'] as String?,
        defaultCustomerId: m['default_customer_id'] as String?, hasPin: await vault.readKey(PinService.keyOf(id)) != null,
      ));
    }
    return out;
  }

  /// Retire une personne de ce téléphone. Ses ventes pas encore envoyées restent et partiront.
  Future<void> forget(String userId) async {
    await vault.writeKey(_tokenKey(userId), null);
    await vault.writeKey(PinService.keyOf(userId), null);
    await db.exec('DELETE FROM sync_state WHERE key = ?', ['person.$userId']);
  }
}
