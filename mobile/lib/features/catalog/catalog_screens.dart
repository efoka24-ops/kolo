import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'catalog_service.dart';
import 'expiry_alerts.dart';
import 'expiry_screen.dart';
import 'product_photos.dart';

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

/// Couleurs proposées pour les catégories.
const categoryPalette = ['#0B5D3B', '#14804F', '#3FAE7A', '#E8A33D', '#2F6FA3', '#A3361A'];

/// « Produits et stock » (maquette 5).
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});
  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  String _search = '';
  bool _lowOnly = false;
  bool _expiry = false; // onglet « Péremptions »

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider((_search, _lowOnly)));
    final canEdit = ref.watch(sessionProvider).value?.isManager ?? false;
    final soon = ref.watch(expiryCheckProvider).value ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Produits et stock'), actions: [
        if (canEdit)
          IconButton(tooltip: 'Importer un fichier CSV', icon: const Icon(Icons.upload_file_outlined), onPressed: () => context.push('/stock/import')),
      ]),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'ajout-produit',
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
          child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            ChoiceChip(label: const Text('Tous'), selected: !_lowOnly && !_expiry, onSelected: (_) => setState(() => _lowOnly = _expiry = false)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Stock bas'), selected: _lowOnly, onSelected: (_) => setState(() {
                  _lowOnly = true;
                  _expiry = false;
                })),
            const SizedBox(width: 8),
            ChoiceChip(label: Text(soon > 0 ? 'Péremptions ($soon)' : 'Péremptions'), selected: _expiry, onSelected: (_) => setState(() {
                  _expiry = true;
                  _lowOnly = false;
                })),
          ])),
        ),
        Expanded(
          child: _expiry ? const ExpiryList() : products.when(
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
                          onTap: () => context.push('/produit/${p['id']}'),
                          leading: CircleAvatar(backgroundColor: colorOf(p['category_color']).withValues(alpha: 0.18),
                              foregroundImage: switch (photoFile(p['photo_path'])) { final File f => FileImage(f), _ => null },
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

/// Formulaire produit rapide : nom et prix d'abord, le reste replié. Avec [productId], modifie ce produit.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.productId});
  final String? productId;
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
  String? _expiry; // AAAA-MM-JJ
  String? _photo; // photo enregistrée
  String? _taken; // photo prise, pas encore enregistrée
  bool _dropPhoto = false;
  bool _busy = false;
  String? _error;
  late bool _loading = widget.productId != null;

  @override
  void initState() {
    super.initState();
    if (_loading) _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _price, _stock, _threshold, _purchase, _barcode, _newCategory]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final p = await ref.read(databaseProvider).row('SELECT * FROM products WHERE id = ?', [widget.productId]);
    if (!mounted) return;
    if (p == null) return context.pop();
    setState(() {
      _name.text = p['name'] as String;
      _price.text = '${p['sale_price']}';
      _threshold.text = Qty.display(p['alert_threshold'] as int);
      _purchase.text = '${p['last_purchase_price'] ?? ''}';
      _barcode.text = p['barcode'] as String? ?? '';
      _unit = p['unit'] as String;
      _categoryId = p['category_id'] as String?;
      _expiry = p['expiry_date'] as String?;
      _photo = p['photo_path'] as String?;
      _loading = false;
    });
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retirer ce produit ?'),
        content: const Text('Il ne sera plus proposé en caisse. Les ventes déjà faites restent.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Garder')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Retirer')),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    await ref.read(catalogServiceProvider).deactivate(actorOf(await ref.read(sessionProvider.future))!, widget.productId!);
    ref.read(dataVersionProvider.notifier).bump();
    if (mounted) context.pop();
  }

  static const units = {'piece': 'Pièce', 'kg': 'Kilo', 'l': 'Litre', 'pack': 'Lot'};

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
        category = await svc.upsertCategory(actor, name: _newCategory.text, color: categoryPalette[count % categoryPalette.length]);
      }
      final price = int.tryParse(_price.text.replaceAll(RegExp(r'\s'), '')) ?? 0;
      final purchase = int.tryParse(_purchase.text.replaceAll(RegExp(r'\s'), ''));
      String productId;
      if (widget.productId != null) {
        productId = widget.productId!;
        await svc.updateProduct(actor, widget.productId!,
            name: _name.text, salePrice: price, categoryId: category, purchasePrice: purchase, unit: _unit, barcode: _barcode.text, alertThreshold: _threshold.text, expiryDate: _expiry);
      } else {
        productId = await svc.createProduct(actor,
            name: _name.text, salePrice: price, categoryId: category, purchasePrice: purchase, unit: _unit, barcode: _barcode.text,
            initialStock: _stock.text, alertThreshold: _threshold.text, expiryDate: _expiry);
      }
      final photos = ref.read(productPhotosProvider);
      if (_taken != null) {
        await photos.attach(productId, _taken!);
      } else if (_dropPhoto) {
        await photos.remove(productId);
      }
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
    final editing = widget.productId != null;
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final food = categories.any((c) => c['id'] == _categoryId && c['is_food'] == 1);
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Modifier le produit' : 'Nouveau produit')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        _PhotoField(
          file: _taken != null ? File(_taken!) : (_dropPhoto ? null : photoFile(_photo)),
          onTake: () async {
            final path = await ref.read(productPhotosProvider).take();
            if (path != null && mounted) setState(() => _taken = path);
          },
          onRemove: () => setState(() {
            _taken = null;
            _dropPhoto = true;
          }),
        ),
        const SizedBox(height: 14),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nom du produit'), textCapitalization: TextCapitalization.sentences),
        const SizedBox(height: 14),
        TextField(controller: _price, decoration: const InputDecoration(labelText: 'Prix de vente', suffixText: 'F'), keyboardType: TextInputType.number, inputFormatters: digits),
        const SizedBox(height: 14),
        Row(children: [
          if (!editing) Expanded(child: TextField(controller: _stock, decoration: const InputDecoration(labelText: 'Stock initial'), keyboardType: const TextInputType.numberWithOptions(decimal: true))),
          if (!editing) const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _unit,
              decoration: const InputDecoration(labelText: 'Unité'),
              items: [for (final e in units.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _unit = v ?? 'piece'),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        DropdownButtonFormField<String?>(
          isExpanded: true,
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
        const SizedBox(height: 14),
        _ExpiryField(value: _expiry, required: food, onChanged: (v) => setState(() => _expiry = v)),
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
        if (editing)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: KoloColors.danger),
            onPressed: _busy ? null : _remove,
            child: const Text('Retirer du catalogue'),
          ),
      ]),
    );
  }
}

/// Date de péremption : obligatoire pour une catégorie alimentaire (FR-017).
class _ExpiryField extends StatelessWidget {
  const _ExpiryField({required this.value, required this.required, required this.onChanged});
  final String? value;
  final bool required;
  final ValueChanged<String> onChanged;

  static String display(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            initialDate: value == null ? now.add(const Duration(days: 180)) : DateTime.parse(value!),
            firstDate: DateTime(now.year - 2),
            lastDate: DateTime(now.year + 10),
            helpText: 'Date de péremption',
          );
          if (picked != null) onChanged(picked.toIso8601String().substring(0, 10));
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: required ? 'Date de péremption (obligatoire)' : 'Date de péremption (facultatif)',
            suffixIcon: const Icon(Icons.event_outlined),
          ),
          child: Text(value == null ? 'Choisir' : display(value!)),
        ),
      );
}

/// Photo du produit : facultative, prise avec l'appareil photo, gardée sur ce téléphone.
class _PhotoField extends StatelessWidget {
  const _PhotoField({required this.file, required this.onTake, required this.onRemove});
  final File? file;
  final VoidCallback onTake;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: 72,
            height: 72,
            color: KoloColors.mint,
            child: file == null ? const Icon(Icons.photo_camera_outlined, color: KoloColors.muted) : Image.file(file!, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              key: const Key('take-photo'),
              onPressed: onTake,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(file == null ? 'Prendre une photo' : 'Changer la photo'),
            ),
            if (file != null) TextButton(onPressed: onRemove, child: const Text('Retirer')),
          ]),
        ),
      ]);
}
