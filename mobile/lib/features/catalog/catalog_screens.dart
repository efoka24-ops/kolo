import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'catalog_service.dart';

final productsProvider = FutureProvider.family<List<Map<String, Object?>>, (String, bool)>((ref, q) async {
  ref.watch(dataVersionProvider);
  final session = await ref.watch(sessionProvider.future);
  return ref.watch(catalogServiceProvider).products(session.shopId!, search: q.$1, lowOnly: q.$2);
});

final categoriesProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final session = await ref.watch(sessionProvider.future);
  return ref.watch(catalogServiceProvider).categories(session.shopId!);
});

Color colorOf(Object? hex) => Color(int.parse('FF${((hex as String?) ?? '#3FAE7A').substring(1)}', radix: 16));

/// « Produits et stock » (maquette 5).
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});
  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  String _search = '';
  bool _lowOnly = false;

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider((_search, _lowOnly)));
    final canEdit = ref.watch(sessionProvider).value?.isManager ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Produits et stock')),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              backgroundColor: KoloColors.forest,
              foregroundColor: Colors.white,
              onPressed: () => context.push('/stock/nouveau'),
              icon: const Icon(Icons.add),
              label: const Text('Produit'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Rechercher ou code-barres'),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            ChoiceChip(label: const Text('Tous'), selected: !_lowOnly, onSelected: (_) => setState(() => _lowOnly = false)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Stock bas'), selected: _lowOnly, onSelected: (_) => setState(() => _lowOnly = true)),
          ]),
        ),
        Expanded(
          child: products.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (list) => list.isEmpty
                ? const Center(child: Text('Aucun produit.', style: TextStyle(color: KoloColors.muted)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final stock = p['stock_milli'] as int;
                      final low = stock <= (p['alert_threshold'] as int);
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(backgroundColor: colorOf(p['category_color']).withValues(alpha: 0.18),
                              child: Text((p['name'] as String).characters.first.toUpperCase(), style: TextStyle(color: colorOf(p['category_color'])))),
                          title: Text(p['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(p['category_name'] as String? ?? 'Sans catégorie'),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(Fcfa.format(p['sale_price'] as int), style: KoloTheme.amount(15)),
                            Text('Stock ${Qty.display(stock)}',
                                style: TextStyle(color: low ? KoloColors.danger : KoloColors.muted, fontWeight: low ? FontWeight.w700 : FontWeight.w400)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

/// Formulaire produit rapide : nom et prix d'abord, le reste replié.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key});
  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _threshold = TextEditingController(text: '5');
  final _purchase = TextEditingController();
  final _barcode = TextEditingController();
  final _newCategory = TextEditingController();
  String _unit = 'piece';
  String? _categoryId;
  bool _busy = false;
  String? _error;

  static const units = {'piece': 'Pièce', 'kg': 'Kilo', 'l': 'Litre', 'pack': 'Lot'};
  static const palette = ['#0B5D3B', '#14804F', '#3FAE7A', '#E8A33D', '#2F6FA3', '#A3361A'];

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await ref.read(sessionProvider.future);
      final actor = actorOf(session)!;
      final svc = ref.read(catalogServiceProvider);
      var category = _categoryId;
      if (_newCategory.text.trim().isNotEmpty) {
        final count = (await ref.read(categoriesProvider.future)).length;
        category = await svc.upsertCategory(actor, name: _newCategory.text, color: palette[count % palette.length]);
      }
      await svc.createProduct(
        actor,
        name: _name.text,
        salePrice: int.tryParse(_price.text.replaceAll(RegExp(r'\s'), '')) ?? 0,
        categoryId: category,
        purchasePrice: int.tryParse(_purchase.text.replaceAll(RegExp(r'\s'), '')),
        unit: _unit,
        barcode: _barcode.text,
        initialStock: _stock.text,
        alertThreshold: _threshold.text,
      );
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop();
    } on CatalogError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Scaffold(
      appBar: AppBar(title: const Text('Nouveau produit')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nom du produit'), textCapitalization: TextCapitalization.sentences),
        const SizedBox(height: 14),
        TextField(controller: _price, decoration: const InputDecoration(labelText: 'Prix de vente', suffixText: 'F'), keyboardType: TextInputType.number, inputFormatters: digits),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: TextField(controller: _stock, decoration: const InputDecoration(labelText: 'Stock initial'), keyboardType: const TextInputType.numberWithOptions(decimal: true))),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _unit,
              decoration: const InputDecoration(labelText: 'Unité'),
              items: [for (final e in units.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _unit = v ?? 'piece'),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        DropdownButtonFormField<String?>(
          initialValue: _categoryId,
          decoration: const InputDecoration(labelText: 'Catégorie'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Aucune / nouvelle')),
            for (final c in categories) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String)),
          ],
          onChanged: (v) => setState(() => _categoryId = v),
        ),
        if (_categoryId == null) ...[
          const SizedBox(height: 14),
          TextField(controller: _newCategory, decoration: const InputDecoration(labelText: 'Nouvelle catégorie (facultatif)')),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Plus de détails'),
          children: [
            TextField(controller: _purchase, decoration: const InputDecoration(labelText: "Prix d'achat", suffixText: 'F'), keyboardType: TextInputType.number, inputFormatters: digits),
            const SizedBox(height: 12),
            TextField(controller: _barcode, decoration: InputDecoration(
              labelText: 'Code-barres',
              suffixIcon: IconButton(icon: const Icon(Icons.qr_code_scanner), tooltip: 'Scanner', onPressed: () async {
                final code = await context.push<String>('/scanner');
                if (code != null && mounted) setState(() => _barcode.text = code);
              }),
            )),
            const SizedBox(height: 12),
            TextField(controller: _threshold, decoration: const InputDecoration(labelText: "Seuil d'alerte"), keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            const SizedBox(height: 12),
          ],
        ),
        ErrorNote(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Enregistrer', busy: _busy, onPressed: _save),
      ]),
    );
  }
}
