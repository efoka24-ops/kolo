import 'dart:convert';

/// JSON canonique, identique à celui du serveur (server/src/Sync/CanonicalJson.php) :
/// clés triées à tous les niveaux, aucun espace, Unicode et « / » non échappés.
/// Les nombres décimaux sont interdits : les quantités voyagent en texte (« 1.500 »).
class CanonicalJson {
  static String encode(Object? value) => jsonEncode(_normalize(value));

  static Object? _normalize(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _normalize(v[k])};
    }
    if (v is List) return v.map(_normalize).toList();
    if (v is double) {
      throw ArgumentError('Nombre décimal interdit dans un événement : utiliser du texte.');
    }
    return v;
  }
}
