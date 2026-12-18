import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/auth/permissions.dart';
import '../../core/money/fcfa.dart';
import '../cash_session/cash_session_screens.dart';
import 'catalog_service.dart';
import 'stock_service.dart';

final _productProvider = FutureProvider.family<(Map<String, Object?>?, List<Map<String, Object?>>), String>((ref, id) async {
  ref.watch(dataVersionProvider);
  final db = ref.watch(databaseProvider);
  final p = await db.row(
      'SELECT p.*, c.name AS category_name FROM products p LEFT JOIN categories c ON c.id = p.category_id WHERE p.id = ?', [id]);
  return (p, await ref.watch(stockServiceProvider).history(id));
});

String _date(Object? iso) {
  final d = DateTime.parse(iso as String).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Fiche produit : stock, actions du gérant et historique des mouvements (FR-014).
class ProductStockScreen extends ConsumerWidget {
  const ProductStockScreen({super.key, required this.productId});
  final String productId;

  void _move(BuildContext context, Map<String, Object?> p, StockMove move) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _AdjustSheet(product: p, move: move));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final can = Permissions(ref.watch(sessionProvider).value?.role).editCatalog;
    return Scaffold(
      appBar: AppBar(title: const Text('Produit'), actions: [
        if (can)
          IconButton(tooltip: 'Modifier', icon: const Icon(Icons.edit_outlined), onPressed: () => context.push('/stock/nouveau?id=$productId')),
      ]),
      body: ref.watch(_productProvider(productId)).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (d) {
              final (p, moves) = d;
              if (p == null) return const Center(child: Text('Produit introuvable.'));
              final stock = p['stock_milli'] as int;
              final low = stock <= (p['alert_threshold'] as int);
              return ListView(padding: const EdgeInsets.all(16), children: [
                Text(p['name'] as String, style: Theme.of(context).textTheme.headlineSmall),
                Text('${Fcfa.format(p['sale_price'] as int)} · ${p['category_name'] ?? 'Sans catégorie'}', style: const TextStyle(color: KoloColors.muted)),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: low ? KoloColors.dangerSoft : KoloColors.mint, borderRadius: BorderRadius.circular(16)),
                  child: Row(children: [
                    Expanded(child: Text(low ? 'Stock bas' : 'En stock', style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text(Qty.display(stock), style: KoloTheme.amount(30, color: low ? KoloColors.danger : KoloColors.forest)),
                  ]),
                ),
                if (can) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: FilledButton.icon(onPressed: () => _move(context, p, StockMove.reception), icon: const Icon(Icons.add), label: const Text('Réception'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(onPressed: () => _move(context, p, StockMove.exit), icon: const Icon(Icons.remove), label: const Text('Sortie'))),
                  ]),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: () => _move(context, p, StockMove.inventory), icon: const Icon(Icons.fact_check_outlined), label: const Text('Inventaire : j’ai compté')),
                ],
                const SizedBox(height: 20),
                Text('Historique', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (moves.isEmpty) const Text('Aucun mouvement.', style: TextStyle(color: KoloColors.muted)),
                for (final m in moves)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text([StockService.typeLabels[m['type']] ?? m['type'], if (m['reason'] != null && m['reason'] != StockService.typeLabels[m['type']]) m['reason']].join(' · ')),
                      subtitle: Text([_date(m['occurred_at']), ?m['operator'] as String?].join(' · ')),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${(m['qty_milli'] as int) > 0 ? '+' : ''}${Qty.display(m['qty_milli'] as int)}',
                            style: TextStyle(fontWeight: FontWeight.w700, color: (m['qty_milli'] as int) < 0 ? KoloColors.danger : KoloColors.forest)),
                        Text('→ ${Qty.display(m['resulting_milli'] as int)}', style: const TextStyle(color: KoloColors.muted, fontSize: 12)),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
    );
  }
}

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({required this.product, required this.move});
  final Map<String, Object?> product;
  final StockMove move;
  @override
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
  final _qty = TextEditingController();
  final _cost = TextEditingController();
  final _other = TextEditingController();
  late String _reason = switch (widget.move) {
    StockMove.reception => StockService.receptionReasons.first,
    StockMove.exit => StockService.exitReasons.first,
    StockMove.inventory => StockService.inventoryReason,
  };
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    _other.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final reason = _reason == 'Autre' ? _other.text : _reason;
      await ref.read(stockServiceProvider).adjust(actorOf(ref.read(sessionProvider).requireValue)!, widget.product['id'] as String, widget.move,
          quantity: _qty.text.replaceAll(',', '.'), reason: reason, unitCost: _cost.text.isEmpty ? null : parseAmount(_cost.text));
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) Navigator.pop(context);
    } on CatalogError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, label) = switch (widget.move) {
      StockMove.reception => ('Réception', 'Quantité reçue'),
      StockMove.exit => ('Sortie de stock', 'Quantité sortie'),
      StockMove.inventory => ('Inventaire', 'Quantité comptée en rayon'),
    };
    final reasons = switch (widget.move) {
      StockMove.reception => StockService.receptionReasons,
      StockMove.exit => StockService.exitReasons,
      StockMove.inventory => const <String>[],
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$title · ${widget.product['name']}', style: Theme.of(context).textTheme.titleLarge),
          if (widget.move == StockMove.inventory)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('L’application compte ${Qty.display(widget.product['stock_milli'] as int)}. L’écart sera enregistré.',
                  style: const TextStyle(color: KoloColors.muted)),
            ),
          const SizedBox(height: 14),
          TextField(
            controller: _qty,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(labelText: label),
          ),
          if (widget.move == StockMove.reception) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _cost,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Prix d’achat unitaire (facultatif)', suffixText: 'F'),
            ),
          ],
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, children: [
              for (final r in reasons) ChoiceChip(label: Text(r), selected: _reason == r, onSelected: (_) => setState(() => _reason = r)),
            ]),
            if (_reason == 'Autre') ...[
              const SizedBox(height: 12),
              TextField(controller: _other, maxLength: 120, decoration: const InputDecoration(labelText: 'Motif')),
            ],
          ],
          ErrorNote(_error),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Enregistrer')),
        ]),
      ),
    );
  }
}
