import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/money/fcfa.dart';
import '../../dashboard/alert_service.dart';
import '../catalog_service.dart';

final openAlertsProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  if (s.shopId == null) return const [];
  return ref.watch(alertServiceProvider).open(s.shopId!, s.role);
});

/// Carte d'alerte du tableau du jour. Pour une survente : « Régulariser (+N reçus du fournisseur) ».
class AlertCard extends ConsumerStatefulWidget {
  const AlertCard({super.key, required this.alert});
  final Map<String, Object?> alert;
  @override
  ConsumerState<AlertCard> createState() => _AlertCardState();
}

class _AlertCardState extends ConsumerState<AlertCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(AlertService, dynamic) action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(ref.read(alertServiceProvider), actorOf(ref.read(sessionProvider).requireValue)!);
      ref.read(dataVersionProvider.notifier).bump();
    } on CatalogError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alert;
    final oversell = a['type'] == 'oversell';
    final n = AlertService.missing(a);
    return Card(
      color: const Color(0xFFFCEFD9),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A5A12)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(oversell ? 'Survente détectée à la synchronisation' : 'À vérifier',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF8A5A12))),
            ),
          ]),
          const SizedBox(height: 6),
          Text(a['message'] as String),
          Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
            TextButton(onPressed: _busy ? null : () => _run((svc, actor) => svc.close(actor, a['id'] as String)), child: const Text('Vu')),
            if (oversell && n > 0)
              FilledButton(
                onPressed: _busy ? null : () => _run((svc, actor) => svc.regularize(actor, a)),
                style: FilledButton.styleFrom(backgroundColor: KoloColors.forest),
                child: Text('Régulariser (+${Qty.display(n)} reçus du fournisseur)'),
              ),
          ]),
        ]),
      ),
    );
  }
}
