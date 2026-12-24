import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../db/database.dart';

/// Date du Cameroun (UTC+1, sans heure d'été) au format « AAAA-MM-JJ ».
String cameroonDate(DateTime t) {
  final c = t.toUtc().add(const Duration(hours: 1));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${c.year}-${two(c.month)}-${two(c.day)}';
}

String _maxDate(String a, String b) => a.compareTo(b) >= 0 ? a : b;

/// État de l'abonnement tel que le téléphone peut le calculer, même sans réseau (spec 002).
class SubscriptionStatus {
  const SubscriptionStatus({required this.accessUntil, required this.today, this.blockedAfter});

  /// Échéance : dernier jour (inclus) payé ou d'essai ; null = inconnue (accès laissé ouvert).
  final String? accessUntil;

  /// Dernier jour (inclus) où la caisse vend encore, délai de grâce compris ; null = l'échéance.
  final String? blockedAfter;

  /// « Aujourd'hui » protégé : jamais avant le jour le plus récent déjà vu par ce téléphone.
  final String today;

  String? get cutoff => blockedAfter ?? accessUntil;

  bool get locked => cutoff != null && today.compareTo(cutoff!) > 0;

  /// Échéance dépassée, mais la caisse vend encore pendant le délai de grâce.
  bool get late => !locked && accessUntil != null && today.compareTo(accessUntil!) > 0;

  int? _until(String? d) {
    final a = d == null ? null : DateTime.tryParse(d);
    final t = DateTime.tryParse(today);
    if (a == null || t == null) return null;
    return a.difference(t).inDays;
  }

  /// Jours restants avant l'échéance (0 le dernier jour, négatif en retard), ou null si inconnue.
  int? get daysLeft => _until(accessUntil);

  /// Jours restants avant le blocage de la caisse.
  int? get daysBeforeBlock => _until(cutoff);

  /// Bandeau à partir de J-7 avant l'échéance, et pendant tout le retard.
  bool get warn => !locked && (late || (daysLeft != null && daysLeft! <= 7));
}

/// Lit l'échéance du commerce et calcule « aujourd'hui » sans se laisser tromper par une horloge reculée :
/// le téléphone retient le jour le plus récent vu (horloge locale, heure du serveur à la dernière synchro).
class SubscriptionClock {
  SubscriptionClock(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final KoloDatabase db;
  final DateTime Function() _now;

  Future<String> today() async {
    var best = cameroonDate(_now());
    final seen = await db.scalar("SELECT value FROM sync_state WHERE key = 'max_seen_date'") as String?;
    if (seen != null) best = _maxDate(best, seen);
    final server = DateTime.tryParse(await db.scalar("SELECT value FROM sync_state WHERE key = 'server_time_seen'") as String? ?? '');
    if (server != null) best = _maxDate(best, cameroonDate(server));
    if (best != seen) await remember(best);
    return best;
  }

  /// Retient un jour vu (par exemple la date renvoyée par le serveur).
  Future<void> remember(String date) async {
    final seen = await db.scalar("SELECT value FROM sync_state WHERE key = 'max_seen_date'") as String?;
    final next = seen == null ? date : _maxDate(seen, date);
    await db.exec("INSERT OR REPLACE INTO sync_state (key, value) VALUES ('max_seen_date', ?)", [next]);
  }

  Future<SubscriptionStatus> status(String shopId) async {
    final row = await db.row('SELECT access_until, blocked_after FROM shops WHERE id = ?', [shopId]);
    return SubscriptionStatus(accessUntil: row?['access_until'] as String?, blockedAfter: row?['blocked_after'] as String?, today: await today());
  }

  /// Enregistre ce que le serveur vient de dire (« J'ai payé, vérifier »).
  Future<void> applyServer(String shopId, Map<String, dynamic> sub) async {
    if (sub['server_date'] is String) await remember(sub['server_date'] as String);
    await db.exec('UPDATE shops SET access_until = ?, blocked_after = ?, monthly_fee_fcfa = ? WHERE id = ?',
        [sub['access_until'], sub['blocked_after'], sub['monthly_fee_fcfa'], shopId]);
  }
}

final subscriptionClockProvider = Provider((ref) => SubscriptionClock(ref.watch(databaseProvider)));

/// État courant ; recalculé après chaque écriture locale ou synchro.
final subscriptionStatusProvider = FutureProvider<SubscriptionStatus?>((ref) async {
  ref.watch(dataVersionProvider);
  final session = ref.watch(sessionProvider).value;
  if (session == null || !session.ready) return null;
  return ref.watch(subscriptionClockProvider).status(session.shopId!);
});
