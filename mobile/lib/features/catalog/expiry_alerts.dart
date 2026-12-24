import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/db/database.dart';
import '../../core/notify/local_notifier.dart';
import 'stock_alerts.dart';

/// Jour local courant : remplaçable en test.
final todayProvider = Provider<DateTime Function()>((ref) => DateTime.now);
final expiryAlertsProvider = Provider((ref) => ExpiryAlerts(ref.watch(databaseProvider), ref.watch(localNotifierProvider)));

/// Contrôle des péremptions à l'ouverture de l'application et après chaque écriture ou synchro :
/// un commerce ouvre sa caisse chaque jour, l'alerte tombe donc le jour même, sans connexion.
/// Renvoie le nombre de produits en stock qui expirent sous 30 jours (ou déjà périmés).
final expiryCheckProvider = FutureProvider<int>((ref) async {
  ref.watch(dataVersionProvider);
  final shopId = ref.watch(sessionProvider.select((s) => s.value?.shopId));
  if (shopId == null) return 0;
  return ref.read(expiryAlertsProvider).check(shopId, ref.read(todayProvider)());
});

/// Alertes de péremption (FR-017) : une alerte unique par palier J-30, J-7 et J-1.
/// Le palier est marqué avec la date du produit : une nouvelle date (nouveau lot) repart de zéro.
class ExpiryAlerts {
  ExpiryAlerts(this.db, this.notifier);
  final KoloDatabase db;
  final LocalNotifier notifier;

  static const milestones = [30, 7, 1];
  static const _mark = 'expiry.';

  /// Jours restants avant la date (0 : aujourd'hui, négatif : périmé) ; null sans date.
  static int? daysLeft(String? expiryDate, DateTime today) {
    final d = expiryDate == null ? null : DateTime.tryParse(expiryDate);
    if (d == null) return null;
    return DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  }

  static bool isExpired(String? expiryDate, DateTime today) => (daysLeft(expiryDate, today) ?? 0) < 0;

  /// Palier atteint : 1, 7 ou 30 ; null au-delà de 30 jours.
  static int? milestone(int days) => days <= 1 ? 1 : days <= 7 ? 7 : days <= 30 ? 30 : null;

  static String when(int days) => switch (days) {
        < 0 => 'périmé',
        0 => 'périme aujourd’hui',
        1 => 'périme demain',
        _ => 'périme dans $days jours',
      };

  static String display(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

  Future<int> check(String shopId, DateTime today) async {
    final products = await db.rows(
      'SELECT id, name, expiry_date FROM products WHERE shop_id = ? AND active = 1 AND stock_milli > 0 AND expiry_date IS NOT NULL ORDER BY expiry_date, name',
      [shopId],
    );
    final marked = {for (final r in await db.rows('SELECT key FROM sync_state WHERE key LIKE ?', ['$_mark%'])) r['key'] as String};
    final due = <(String, int)>[];
    var soon = 0;
    for (final p in products) {
      final days = daysLeft(p['expiry_date'] as String?, today);
      final step = days == null ? null : milestone(days);
      if (step == null) continue;
      soon++;
      final key = '$_mark${p['id']}.${p['expiry_date']}.';
      // Un palier plus proche déjà signalé couvre les plus lointains (application rouverte en retard).
      if (milestones.where((m) => m <= step).any((m) => marked.contains('$key$m'))) continue;
      await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', ['$key$step', today.toIso8601String().substring(0, 10)]);
      due.add((p['name'] as String, days!));
    }
    if (due.isNotEmpty) {
      final title = due.length == 1 ? 'Péremption proche' : 'Péremption proche : ${due.length} produits';
      final shown = due.take(3).map((d) => '${d.$1} : ${when(d.$2)}').join(' ; ');
      await notifier.show(NoticeIds.expiry, title, due.length > 3 ? '$shown ; et ${due.length - 3} autre(s).' : '$shown.');
    }
    return soon;
  }

  /// Avertissement non bloquant à l'ajout au panier : la vente reste possible.
  static String? cartWarning(Map<String, Object?> product, DateTime today) {
    final date = product['expiry_date'] as String?;
    if (!isExpired(date, today)) return null;
    return 'Produit périmé : ${product['name']} (date ${display(date!)}). La vente reste possible.';
  }
}
