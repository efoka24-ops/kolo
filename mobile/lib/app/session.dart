import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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

  bool get signedIn => token != null && userId != null;
  bool get ready => signedIn && shopId != null && seriesPrefix != null;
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
}

class SecureTokenVault implements TokenVault {
  static const _key = 'kolo_device_token';
  final _storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String? token) => token == null ? _storage.delete(key: _key) : _storage.write(key: _key, value: token);
}

class MemoryTokenVault implements TokenVault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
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
    );
  }

  Future<void> save(SessionData s) async {
    await vault.write(s.token);
    for (final e in s.toMap().entries) {
      await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['session.${e.key}', e.value]);
    }
  }
}
