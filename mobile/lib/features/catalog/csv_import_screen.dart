import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import 'csv_import_service.dart';

final csvImportServiceProvider =
    Provider((ref) => CsvImportService(ref.watch(databaseProvider), ref.watch(eventStoreProvider), ref.watch(catalogServiceProvider)));

/// Choix du fichier, laissé remplaçable pour les tests.
typedef PickCsv = Future<List<int>?> Function();
final pickCsvProvider = Provider<PickCsv>((ref) => () async {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt'], dialogTitle: 'Fichier CSV des produits');
      return files.isEmpty ? null : files.first.readAsBytes();
    });

/// « Importer des produits » (US10) : modèle, choix du fichier, rapport ligne par ligne.
class CsvImportScreen extends ConsumerStatefulWidget {
  const CsvImportScreen({super.key});
  @override
  ConsumerState<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends ConsumerState<CsvImportScreen> {
  bool _busy = false;
  String? _error;
  ImportReport? _report;

  Future<void> _saveTemplate() async {
    try {
      final uri = await FilePicker.saveFile(
          fileName: 'modele-produits-kolo.csv', bytes: Uint8List.fromList(utf8.encode(CsvImportService.template)), mimeType: 'text/csv');
      if (uri != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Modèle enregistré. Ouvre-le avec Excel ou Google Sheets.')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Le modèle n’a pas pu être enregistré sur ce téléphone.');
    }
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await ref.read(pickCsvProvider)();
      if (bytes == null) return;
      final session = await ref.read(sessionProvider.future);
      final report = await ref.read(csvImportServiceProvider).run(actorOf(session)!, bytes);
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) setState(() => _report = report);
    } catch (e) {
      if (mounted) setState(() => _error = 'Le fichier n’a pas pu être lu.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('Importer des produits')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Prépare ta liste dans Excel ou Google Sheets, enregistre-la en CSV, puis choisis le fichier.',
            style: TextStyle(color: KoloColors.muted)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: KoloColors.mint, borderRadius: BorderRadius.circular(12)),
          child: const Text(
            'Colonnes : nom, prix_vente (obligatoires), prix_achat, categorie, unite (piece, kg, l, pack), stock, '
            'code_barres, date_peremption (JJ/MM/AAAA).\n'
            'Un produit dont le code-barres existe déjà est mis à jour ; son stock prend la valeur du fichier.',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _saveTemplate, icon: const Icon(Icons.download_outlined), label: const Text('Enregistrer le modèle')),
        const SizedBox(height: 8),
        BusyButton(label: 'Choisir le fichier CSV', busy: _busy, onPressed: _import),
        if (_error != null) ErrorNote(_error!),
        if (r != null) ...[
          const SizedBox(height: 24),
          Text('Résultat', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          _line('Produits créés', r.created),
          _line('Produits mis à jour', r.updated),
          if (r.unchanged > 0) _line('Déjà à jour', r.unchanged),
          if (r.categoriesCreated > 0) _line('Catégories créées', r.categoriesCreated),
          if (r.stockAdjusted > 0) _line('Stocks corrigés (« Ajustement import »)', r.stockAdjusted),
          _line('Lignes refusées', r.rejected.length, bad: r.rejected.isNotEmpty),
          if (r.stoppedAtLimit)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('La limite de produits de ton abonnement est atteinte : les lignes suivantes n’ont pas été créées.',
                  style: TextStyle(color: KoloColors.danger)),
            ),
          for (final x in r.rejected)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.error_outline, color: KoloColors.danger),
              title: Text('Ligne ${x.line}'),
              subtitle: Text(x.reason),
            ),
        ],
      ]),
    );
  }

  Widget _line(String label, int n, {bool bad = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text('$n', style: TextStyle(fontWeight: FontWeight.w700, color: bad ? KoloColors.danger : KoloColors.ink)),
        ]),
      );
}
