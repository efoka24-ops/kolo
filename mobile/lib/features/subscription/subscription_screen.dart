import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/api/api_client.dart';
import '../../core/money/fcfa.dart';
import '../../core/subscription/subscription_status.dart';

String frDate(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

/// Détails renvoyés par le serveur (montant, taille, historique) ; null hors ligne.
final subscriptionDetailsProvider = FutureProvider.autoDispose<Map<String, dynamic>?>(retry: (_, _) => null, (ref) async {
  final session = ref.watch(sessionProvider).value;
  if (session == null || !session.ready) return null;
  try {
    final sub = await ref.watch(apiClientProvider).get('/subscription');
    await ref.read(subscriptionClockProvider).applyServer(session.shopId!, sub);
    return sub;
  } on ApiError catch (e) {
    if (e.isNetwork) return null;
    rethrow;
  }
});

/// « Mon abonnement » et, quand l'échéance est passée, « Abonnement à renouveler » (spec 002).
class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  bool _checking = false;
  String? _message;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _message = null;
    });
    try {
      ref.invalidate(subscriptionDetailsProvider);
      final sub = await ref.read(subscriptionDetailsProvider.future);
      if (!mounted) return;
      if (sub == null) {
        setState(() => _message = 'Pas de réseau : la vérification demande Internet.');
      } else {
        ref.read(dataVersionProvider.notifier).bump();
        final status = await ref.read(subscriptionStatusProvider.future);
        if (!mounted) return;
        if (status?.locked == false) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paiement reçu : la caisse est ouverte.')));
          if (GoRouter.maybeOf(context) != null) context.go('/jour');
          return;
        }
        setState(() => _message = 'Aucun paiement enregistré pour le moment. S’il vient d’être fait, réessaie dans quelques minutes.');
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final status = ref.watch(subscriptionStatusProvider).value;
    final details = ref.watch(subscriptionDetailsProvider).value;
    final owner = session?.role == 'owner';
    final locked = status?.locked ?? false;
    final fee = details?['monthly_fee_fcfa'] as int?;
    final payments = (details?['payments'] as List? ?? const []).cast<Map<String, dynamic>>();
    final state = details?['state'] as String?;
    return PopScope(
      canPop: !locked,
      child: Scaffold(
        appBar: AppBar(
          title: Text(locked ? 'Abonnement à renouveler' : 'Mon abonnement'),
          automaticallyImplyLeading: !locked,
          actions: [if (locked) IconButton(tooltip: 'Réglages', icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/reglages'))],
        ),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          if (locked) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: KoloColors.dangerSoft, borderRadius: BorderRadius.circular(14)),
              child: Text(
                'L’abonnement de ${session?.shopName ?? 'ce commerce'} n’est plus payé depuis le ${frDate(status?.accessUntil)}. '
                'Les nouvelles ventes sont en pause jusqu’au paiement. Rien n’est perdu : tes ventes, ton stock et tes clients sont gardés.',
                style: const TextStyle(color: KoloColors.danger, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 16),
          ] else if (status?.late == true) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFFFFF3DC), borderRadius: BorderRadius.circular(14)),
              child: Text(
                'Paiement en retard depuis le ${frDate(status!.accessUntil)}. La caisse fonctionne encore, mais elle sera bloquée après le ${frDate(status.cutoff)}.',
                style: const TextStyle(color: Color(0xFF8A5A12), fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 16),
          ] else
            _Line(state == 'trial' ? 'Essai gratuit jusqu’au' : 'Payé jusqu’au', '${frDate(status?.accessUntil)}${status?.daysLeft != null ? ' (plus que ${status!.daysLeft} jour${status.daysLeft! > 1 ? 's' : ''})' : ''}'),
          if (state != null) _Line('État', {'trial': 'Essai gratuit', 'paid': 'En règle', 'late': 'En retard', 'unpaid': 'Impayé'}[state] ?? state),
          if (owner) ...[
            if (details?['size_name'] != null) _Line('Taille de la boutique', details!['size_name'] as String),
            if (fee != null) _Line('Montant', '${Fcfa.format(fee)} par mois'),
            const SizedBox(height: 12),
            const Text('Comment payer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              'Paie par TRU GROUP Money${fee != null ? ' ${Fcfa.format(fee)} par mois (1, 3, 6 ou 12 mois)' : ''}, puis envoie la référence de la transaction à '
              '${details?['support_email'] ?? 'tru.partners@trugroup.cm'}. Dès que TRU GROUP l’enregistre, la caisse se rouvre.',
              style: const TextStyle(color: KoloColors.muted),
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Contacte le propriétaire du commerce : lui seul peut renouveler l’abonnement.', style: TextStyle(color: KoloColors.muted)),
            ),
          const SizedBox(height: 20),
          BusyButton(label: 'J’ai payé, vérifier', busy: _checking, onPressed: _check),
          ErrorNote(_message),
          if (locked) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => context.push('/caisse/cloturer'), child: const Text('Clôturer ma caisse')),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => context.push('/ventes'), child: const Text('Voir les ventes')),
          ],
          if (owner && payments.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Paiements', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            for (final p in payments)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${Fcfa.format(p['amount_fcfa'] as int)} · ${p['months']} mois'),
                subtitle: Text('Du ${frDate(p['period_start'] as String?)} au ${frDate(p['period_end'] as String?)}'),
              ),
          ],
        ]),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label, style: const TextStyle(color: KoloColors.muted))),
          const SizedBox(width: 12),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Bandeau discret sur « Jour » à partir de J-7 (ne gêne jamais l'encaissement).
class SubscriptionBanner extends ConsumerWidget {
  const SubscriptionBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(subscriptionStatusProvider).value;
    if (status == null || !status.warn) return const SizedBox.shrink();
    final n = status.daysLeft!;
    final text = status.late
        ? 'Paiement en retard : la caisse sera bloquée après le ${frDate(status.cutoff)}'
        : n == 0
            ? 'Dernier jour payé aujourd’hui'
            : 'Plus que $n jour${n > 1 ? 's' : ''} avant l’échéance (${frDate(status.accessUntil)})';
    return Material(
      color: const Color(0xFFFFF3DC),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/abonnement'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            const Icon(Icons.schedule, color: Color(0xFF8A5A12), size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: Color(0xFF8A5A12), fontWeight: FontWeight.w600))),
            const Icon(Icons.chevron_right, color: Color(0xFF8A5A12)),
          ]),
        ),
      ),
    );
  }
}
