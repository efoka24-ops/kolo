import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../app/widgets/sync_widgets.dart';
import '../../core/api/api_client.dart';

/// « Il y a 5 min », « le 17/12 à 08:05 » : depuis quand un téléphone n'a pas synchronisé.
String describeSync(DateTime? at, DateTime now) {
  if (at == null) return 'Jamais synchronisé';
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'Synchronisé à l’instant';
  if (d.inMinutes < 60) return 'Synchronisé il y a ${d.inMinutes} min';
  if (d.inHours < 24) return 'Synchronisé il y a ${d.inHours} h';
  final l = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Dernière synchro le ${two(l.day)}/${two(l.month)} à ${two(l.hour)}:${two(l.minute)}';
}

/// Un téléphone qui n'a pas synchronisé depuis plus d'un jour mérite un coup d'œil (FR-049).
bool isLate(DateTime? at, DateTime now) => at == null || now.difference(at) > const Duration(hours: 24);

/// Pas de nouvel essai automatique : hors ligne, on affiche tout de suite le message et le bouton « Réessayer ».
final devicesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(retry: (_, _) => null, (ref) async {
  ref.watch(dataVersionProvider);
  final r = await ref.watch(apiClientProvider).get('/devices');
  return (r['devices'] as List).cast<Map<String, dynamic>>();
});

/// Onglet « Appareils » des réglages (T097) : téléphones, séries de tickets, dernière synchro.
class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(devicesProvider);
    final pending = ref.watch(syncStateProvider).value?.pending ?? 0;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Appareils')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(devicesProvider.future),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Chaque téléphone a sa propre série de tickets : deux téléphones ne donnent jamais le même numéro, même hors ligne.',
              style: TextStyle(color: KoloColors.muted)),
          const SizedBox(height: 12),
          ...devices.when(
            loading: () => [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))],
            error: (e, _) => [
              ErrorNote(e is ApiError ? '${e.message} La liste des téléphones demande du réseau.' : 'Liste indisponible pour le moment.'),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => ref.invalidate(devicesProvider), child: const Text('Réessayer')),
            ],
            data: (list) => [for (final d in list) _DeviceCard(d, now: now, pending: d['this_phone'] == true ? pending : null)],
          ),
        ]),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard(this.d, {required this.now, this.pending});
  final Map<String, dynamic> d;
  final DateTime now;

  /// Données de ce téléphone pas encore envoyées (seulement pour ce téléphone).
  final int? pending;

  @override
  Widget build(BuildContext context) {
    final at = DateTime.tryParse(d['last_sync_at'] as String? ?? '');
    final disabled = d['status'] != 'active';
    final late = !disabled && isLate(at, now);
    final lastTicket = d['last_ticket_no'] as String?;
    final tickets = d['tickets'] as int? ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.smartphone, color: disabled ? KoloColors.muted : KoloColors.forest),
            const SizedBox(width: 10),
            Expanded(child: Text((d['label'] as String?) ?? 'Téléphone', style: Theme.of(context).textTheme.titleMedium)),
            if (d['this_phone'] == true) const Chip(label: Text('Ce téléphone'), visualDensity: VisualDensity.compact),
          ]),
          const SizedBox(height: 6),
          Text('Série ${d['series_prefix'] ?? '—'}${d['series_status'] == 'open' ? '' : ' (fermée)'} · '
              '${tickets == 0 ? 'aucun ticket' : '$tickets ticket${tickets > 1 ? 's' : ''}, dernier $lastTicket'}'),
          if (d['series_status'] == 'closed')
            Text('Série fermée (réinstallation ou nouveau téléphone)${d['series_last_ticket'] != null ? ' au ticket ${d['series_last_ticket']}' : ''}',
                style: const TextStyle(color: KoloColors.muted)),
          if (d['user_name'] != null) Text('Inscrit par ${d['user_name']}', style: const TextStyle(color: KoloColors.muted)),
          Text(describeSync(at, now), style: TextStyle(color: late ? KoloColors.gold : KoloColors.muted, fontWeight: late ? FontWeight.w600 : null)),
          if (pending != null && pending! > 0) Text('$pending donnée${pending! > 1 ? 's' : ''} en attente d’envoi', style: const TextStyle(color: KoloColors.gold)),
          if (disabled) const Text('Désactivé', style: TextStyle(color: KoloColors.danger)),
          Text('Kolo ${d['app_version'] ?? '?'} · ${d['platform']}', style: const TextStyle(color: KoloColors.muted, fontSize: 12)),
        ]),
      ),
    );
  }
}
