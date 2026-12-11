import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'canonical_json.dart';

/// Empreinte chaînée d'un événement (constitution II), identique au serveur :
/// sha256(prev_hash|event_id|device_id|device_seq|type|json_canonique(payload)).
class HashChain {
  static const genesis = '0000000000000000000000000000000000000000000000000000000000000000';

  static String compute({
    required String prevHash,
    required String eventId,
    required String deviceId,
    required int deviceSeq,
    required String type,
    required Map<String, Object?> payload,
  }) {
    final input = [prevHash, eventId, deviceId, '$deviceSeq', type, CanonicalJson.encode(payload)].join('|');
    return sha256.convert(utf8.encode(input)).toString();
  }
}
