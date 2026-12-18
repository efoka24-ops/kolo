import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../catalog/catalog_screens.dart';
import '../catalog/catalog_service.dart';

/// Catégories et leur couleur en caisse (FR-012). Réservé au gérant.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  void _edit(BuildContext context, Map<String, Object?>? category) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _CategoryForm(category: category));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(categoriesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Catégories')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: KoloColors.forest,
        foregroundColor: Colors.white,
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Catégorie'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (list.isEmpty) const Text('Range tes produits par catégorie : la couleur aide à les retrouver en caisse.', style: TextStyle(color: KoloColors.muted)),
        for (final c in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(backgroundColor: colorOf(c['color'])),
              title: Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: c['is_food'] == 1 ? const Text('Produits alimentaires') : null,
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(context, c),
            ),
          ),
      ]),
    );
  }
}

class _CategoryForm extends ConsumerStatefulWidget {
  const _CategoryForm({this.category});
  final Map<String, Object?>? category;
  @override
  ConsumerState<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<_CategoryForm> {
  late final _name = TextEditingController(text: widget.category?['name'] as String?);
  late String _color = widget.category?['color'] as String? ?? categoryPalette.first;
  late bool _food = widget.category?['is_food'] == 1;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await ref.read(catalogServiceProvider).upsertCategory(actorOf(ref.read(sessionProvider).requireValue)!,
          id: widget.category?['id'] as String?, name: _name.text, color: _color, isFood: _food);
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) Navigator.pop(context);
    } on CatalogError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.category == null ? 'Nouvelle catégorie' : 'Modifier la catégorie', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            TextField(
                controller: _name, maxLength: 64, decoration: const InputDecoration(labelText: 'Nom', counterText: ''), textCapitalization: TextCapitalization.sentences),
            const SizedBox(height: 14),
            Wrap(spacing: 10, children: [
              for (final c in {...categoryPalette, _color})
                Semantics(
                  button: true,
                  selected: c == _color,
                  label: 'Couleur $c',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = c),
                    child: CircleAvatar(radius: 22, backgroundColor: colorOf(c), child: c == _color ? const Icon(Icons.check, color: Colors.white) : null),
                  ),
                ),
            ]),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: _food, onChanged: (v) => setState(() => _food = v), title: const Text('Produits alimentaires')),
            ErrorNote(_error),
            const SizedBox(height: 12),
            FilledButton(onPressed: _save, child: const Text('Enregistrer')),
          ]),
        ),
      );
}
