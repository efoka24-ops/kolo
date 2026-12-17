import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../theme.dart';

/// État de la synchro affiché en haut des écrans (FR-048).
class SyncState {
  const SyncState(this.pending, this.lastSuccess, this.oldestPending);
  final int pending;
  final DateTime? lastSuccess;
  final DateTime? oldestPending;

  /// Bannière rouge (FR-049) : une donnée attend depuis plus de 24 h sans synchro réussie depuis.
  bool isStale(DateTime now) {
    if (pending == 0 || oldestPending == null) return false;
    final since = lastSuccess != null && lastSuccess!.isAfter(oldestPending!) ? lastSuccess! : oldestPending!;
    return now.difference(since) > const Duration(hours: 24);
  }
}

final syncStateProvider = FutureProvider<SyncState>((ref) async {
  ref.watch(dataVersionProvider);
  final store = ref.watch(eventStoreProvider);
  final engine = ref.watch(syncEngineProvider);
  final oldest = await ref.watch(databaseProvider).scalar(
      "SELECT MIN(e.occurred_at) FROM local_events e JOIN outbox o ON o.event_id = e.event_id WHERE o.status = 'pending'") as String?;
  return SyncState(await store.pendingCount(), await engine?.lastSuccess(), oldest == null ? null : DateTime.tryParse(oldest));
});

/// Lance une synchro puis rafraîchit les écrans.
Future<String?> runSync(WidgetRef ref) async {
  final engine = ref.read(syncEngineProvider);
  final version = ref.read(dataVersionProvider.notifier);
  if (engine == null) return null;
  final r = await engine.run();
  if (!ref.context.mounted) return null;
  // Accès retiré par le propriétaire (US7, scénario 8).
  if (r.error != null && (r.error!.status == 401 || r.error!.code == 'user_disabled')) {
    await ref.read(sessionProvider.notifier).forgetCurrent();
  }
  version.bump();
  return r.ok ? null : r.error!.message;
}

class SyncBadge extends ConsumerWidget {
  const SyncBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncStateProvider).value;
    final pending = state?.pending ?? 0;
    final ok = pending == 0;
    return ActionChip(
      avatar: Icon(ok ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined, size: 18, color: ok ? KoloColors.green : KoloColors.gold),
      label: Text(ok ? 'À jour' : '$pending en attente'),
      backgroundColor: ok ? KoloColors.mint : const Color(0xFFFCEFD9),
      side: BorderSide.none,
      onPressed: () async {
        final error = await runSync(ref);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? 'Synchronisation terminée.')));
        }
      },
    );
  }
}

class StaleSyncBanner extends ConsumerWidget {
  const StaleSyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncStateProvider).value;
    if (state == null || !state.isStale(DateTime.now())) return const SizedBox.shrink();
    final days = DateTime.now().difference(state.lastSuccess ?? state.oldestPending!).inDays;
    return Container(
      width: double.infinity,
      color: KoloColors.danger,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        days < 1
            ? 'Pas de sauvegarde depuis plus de 24 h. Connecte-toi à Internet.'
            : 'Tes données n’ont pas été sauvegardées depuis $days jour${days > 1 ? 's' : ''}. Connecte-toi à Internet.',
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Synchro automatique : au démarrage puis toutes les minutes tant que l'application est ouverte.
/// Hors ligne, l'échec est silencieux : les données restent sur le téléphone.
class AutoSync extends ConsumerStatefulWidget {
  const AutoSync({super.key, required this.child, this.every = const Duration(minutes: 1)});
  final Widget child;
  final Duration every;
  @override
  ConsumerState<AutoSync> createState() => _AutoSyncState();
}

class _AutoSyncState extends ConsumerState<AutoSync> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.every, (_) => runSync(ref));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) runSync(ref);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
