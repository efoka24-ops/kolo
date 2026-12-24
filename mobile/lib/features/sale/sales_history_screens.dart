import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/auth/permissions.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import '../cash_session/cash_session_screens.dart';
import '../dashboard/dashboard_queries.dart';
import 'cancel_sale_service.dart';
import 'escpos_printer.dart';
import 'receipt.dart';
import 'sale_service.dart';

/// Ventes de ce téléphone. Le caissier ne voit que les siennes, du jour (annexe A).
final recentSalesProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  final all = Permissions(s.role).seeAllSales;
  return ref.watch(cancelSaleServiceProvider).recent(s.shopId!,
      userId: all ? null : s.userId, since: all ? null : DashboardQueries.range(Period.today, DateTime.now()).$1);
});

String _when(Object? iso) {
  final d = DateTime.parse(iso as String).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} à ${two(d.hour)}:${two(d.minute)}';
}

class SalesHistoryScreen extends ConsumerWidget {
  const SalesHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Ventes')),
        body: ref.watch(recentSalesProvider).when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (sales) => sales.isEmpty
                  ? const Center(child: Text('Aucune vente pour le moment.', style: TextStyle(color: KoloColors.muted)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: sales.length,
                      itemBuilder: (_, i) {
                        final v = sales[i];
                        final cancelled = v['status'] == 'cancelled';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text('Ticket ${v['ticket_no']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text([_when(v['occurred_at']), ?v['cashier'] as String?, if (cancelled) 'annulée'].join(' · ')),
                            trailing: Text(Fcfa.format(v['total'] as int),
                                style: KoloTheme.amount(16, color: cancelled ? KoloColors.muted : KoloColors.ink)
                                    .copyWith(decoration: cancelled ? TextDecoration.lineThrough : null)),
                            onTap: () => context.push('/ventes/${v['id']}'),
                          ),
                        );
                      },
                    ),
            ),
      );
}

final _saleProvider = FutureProvider.family<(Map<String, Object?>, String)?, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  final db = ref.watch(databaseProvider);
  final sale = await db.row(
      'SELECT v.*, m.name AS cashier FROM sales v LEFT JOIN members m ON m.user_id = v.user_id AND m.shop_id = v.shop_id WHERE v.id = ? AND v.shop_id = ?',
      [id, s.shopId]);
  if (sale == null) return null;
  final cashier = sale['cashier'] as String? ?? (sale['user_id'] == s.userId ? s.userName : null) ?? '';
  return (sale, await receiptText(db, id, shopName: s.shopName ?? 'Ma boutique', cashier: cashier));
});

class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final String saleId;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
    final s = await ref.read(sessionProvider.future);
    final open = await ref.read(openSessionProvider.future);
    if (open == null) return say('Ouvre la caisse avant d’annuler une vente.');
    final actor = actorOf(s, sessionId: open['id'] as String)!;
    final me = Authorizer(s.userId!, s.userName ?? '', s.role);
    final alone = await ref.read(cancelSaleServiceProvider).canAuthorize(actor, me);
    if (alone && !s.hasPin) {
      say('Choisis d’abord un PIN : il est demandé pour annuler une vente.');
      if (context.mounted) await context.push('/pin');
      return;
    }
    final by = alone
        ? [me]
        : [
            for (final p in await ref.read(sessionStoreProvider).persons(s.deviceId))
              if (p.shopId == s.shopId && p.hasPin && Permissions(p.role).isManager) Authorizer(p.userId!, p.userName ?? 'Gérant', p.role),
          ];
    if (by.isEmpty) return say('Aucun gérant n’a de PIN sur ce téléphone. Demande-lui de s’y connecter une première fois.');
    if (!context.mounted) return;
    final done = await showModalBottomSheet<bool>(
        context: context, isScrollControlled: true, builder: (_) => _CancelSheet(saleId: saleId, actor: actor, authorizers: by));
    if (done ?? false) say('Vente annulée. Le stock est remis.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Vente')),
        body: ref.watch(_saleProvider(saleId)).when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (d) {
                if (d == null) return const Center(child: Text('Vente introuvable sur ce téléphone.'));
                final (sale, text) = d;
                final cancelled = sale['status'] == 'cancelled';
                return ListView(padding: const EdgeInsets.all(16), children: [
                  if (cancelled)
                    Container(
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(color: KoloColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                      child: Text('Vente annulée · ${sale['cancel_reason']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(text))),
                  const SizedBox(height: 16),
                  PrintReceiptButton(saleId: saleId, text: () async => text),
                  const SizedBox(height: 8),
                  if (!cancelled)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: KoloColors.danger),
                      onPressed: () => _cancel(context, ref),
                      icon: const Icon(Icons.undo),
                      label: const Text('Annuler cette vente'),
                    ),
                ]);
              },
            ),
      );
}

class _CancelSheet extends ConsumerStatefulWidget {
  const _CancelSheet({required this.saleId, required this.actor, required this.authorizers});
  final String saleId;
  final Actor actor;
  final List<Authorizer> authorizers;
  @override
  ConsumerState<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends ConsumerState<_CancelSheet> {
  static const _reasons = ['Erreur de saisie', 'Le client a changé d’avis', 'Article défectueux', 'Autre'];
  final _other = TextEditingController();
  final _pin = TextEditingController();
  String _reason = _reasons.first;
  late Authorizer _by = widget.authorizers.first;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _other.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason == 'Autre' ? _other.text.trim() : _reason;
    if (reason.isEmpty) return setState(() => _error = 'Précise le motif.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = widget.actor;
      final r = await ref.read(pinServiceProvider).verify(Actor(deviceId: a.deviceId, shopId: a.shopId, userId: _by.userId), _pin.text);
      if (!r.ok) {
        throw SaleError(r.lockedUntil != null ? 'Trop d’essais. Réessaie dans 15 minutes.' : 'PIN incorrect. Encore ${r.remaining} essai${r.remaining > 1 ? 's' : ''}.');
      }
      await ref.read(cancelSaleServiceProvider).cancel(a, widget.saleId, reason: reason, by: _by);
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) Navigator.pop(context, true);
    } on SaleError catch (e) {
      if (mounted) {
        _pin.clear();
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Annuler la vente', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Le ticket reste dans l’historique, le stock est remis. Rends l’argent au client.', style: TextStyle(color: KoloColors.muted)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, children: [
              for (final r in _reasons) ChoiceChip(label: Text(r), selected: _reason == r, onSelected: (_) => setState(() => _reason = r)),
            ]),
            if (_reason == 'Autre') ...[
              const SizedBox(height: 12),
              TextField(controller: _other, maxLength: 120, decoration: const InputDecoration(labelText: 'Motif')),
            ],
            const SizedBox(height: 12),
            if (widget.authorizers.length > 1) ...[
              Wrap(spacing: 8, children: [
                for (final a in widget.authorizers) ChoiceChip(label: Text(a.name), selected: _by.userId == a.userId, onSelected: (_) => setState(() => _by = a)),
              ]),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _pin,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: _by.userId == widget.actor.userId ? 'Ton PIN' : 'PIN de ${_by.name}', counterText: ''),
              onChanged: (_) => setState(() {}),
            ),
            ErrorNote(_error),
            const SizedBox(height: 16),
            BusyButton(label: 'Confirmer l’annulation', busy: _busy, onPressed: _pin.text.length < 4 ? null : _submit),
          ]),
        ),
      );
}
