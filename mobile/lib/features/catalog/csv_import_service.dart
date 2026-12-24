import 'dart:convert';

import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';
import 'catalog_service.dart';
import 'stock_service.dart';

/// Une ligne refusée, avec son numéro dans le fichier (en-tête = ligne 1) et le motif.
class ImportRejection {
  const ImportRejection(this.line, this.reason);
  final int line;
  final String reason;
}

/// Résultat ligne par ligne d'un import.
class ImportReport {
  int created = 0;
  int updated = 0;
  int unchanged = 0;
  int categoriesCreated = 0;
  int stockAdjusted = 0;
  bool stoppedAtLimit = false;
  final rejected = <ImportRejection>[];
  int get total => created + updated + unchanged + rejected.length;
}

/// Import du catalogue depuis un fichier CSV (US10, FR-013).
/// Séparateur « , » ou « ; », fichier UTF-8 ou Windows-1252 (Excel), mise à jour par code-barres,
/// catégories créées au besoin, écart de stock enregistré comme « Ajustement import ».
class CsvImportService {
  CsvImportService(this.db, this.events, this.catalog);
  final KoloDatabase db;
  final EventStore events;
  final CatalogService catalog;

  static const columns = ['nom', 'prix_vente', 'prix_achat', 'categorie', 'unite', 'stock', 'code_barres', 'date_peremption'];
  static const template = 'nom;prix_vente;prix_achat;categorie;unite;stock;code_barres;date_peremption\r\n'
      'Riz parfumé 1 kg;1200;950;Épicerie;piece;24;6001234567890;\r\n'
      'Sucre en poudre;800;;Épicerie;kg;12,5;;\r\n'
      'Lait concentré;650;500;Épicerie;piece;30;;31/12/2027\r\n';
  static const _colors = ['#14804F', '#2F6FD0', '#E8A33D', '#C2410C', '#7C3AED', '#0E7490'];
  static const _units = {
    'piece': 'piece', 'pièce': 'piece', 'pieces': 'piece', 'pièces': 'piece', 'pc': 'piece', 'unite': 'piece', 'unité': 'piece', '': 'piece',
    'kg': 'kg', 'kilo': 'kg', 'kilogramme': 'kg',
    'l': 'l', 'litre': 'l', 'litres': 'l',
    'pack': 'pack', 'paquet': 'pack', 'carton': 'pack',
  };

  /// Texte du fichier : UTF-8 s'il est valide (avec ou sans BOM), sinon Windows-1252.
  static String decode(List<int> bytes) {
    var b = bytes;
    if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
    try {
      return utf8.decode(b);
    } on FormatException {
      return String.fromCharCodes(b.map((c) => c >= 0x80 && c <= 0x9F ? _cp1252[c - 0x80] : c));
    }
  }

  static const _cp1252 = [
    0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
    0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
  ];

  /// Découpe le texte en lignes de champs ; le séparateur est celui qui domine dans l'en-tête.
  static List<List<String>> parse(String text) {
    final firstLine = text.split(RegExp(r'\r?\n')).first;
    final sep = ';'.allMatches(firstLine).length >= ','.allMatches(firstLine).length ? ';' : ',';
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == sep) {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }

  /// Importe le fichier. [maxProducts] : limite de la taille d'abonnement (null = aucune).
  Future<ImportReport> run(Actor actor, List<int> bytes, {int? maxProducts}) async {
    final report = ImportReport();
    final rows = parse(decode(bytes));
    if (rows.isEmpty) {
      report.rejected.add(const ImportRejection(1, 'Fichier vide.'));
      return report;
    }
    final header = rows.first.map(_key).toList();
    final idx = {for (final c in columns) c: header.indexOf(c)};
    if (idx['nom']! < 0 || idx['prix_vente']! < 0) {
      report.rejected.add(const ImportRejection(1, 'En-tête attendu : nom;prix_vente;… (télécharge le modèle).'));
      return report;
    }
    final categories = {
      for (final c in await catalog.categories(actor.shopId)) (c['name'] as String).trim().toLowerCase(): c['id'] as String,
    };
    final seen = <String, int>{};
    var active = (await db.scalar('SELECT COUNT(*) FROM products WHERE shop_id = ? AND active = 1', [actor.shopId])) as int;

    for (var r = 1; r < rows.length; r++) {
      final line = r + 1;
      final cells = rows[r];
      if (cells.every((c) => c.trim().isEmpty)) continue;
      String cell(String col) {
        final i = idx[col]!;
        return i >= 0 && i < cells.length ? cells[i].trim() : '';
      }

      try {
        final name = cell('nom');
        if (name.isEmpty) throw const FormatException('Nom manquant.');
        final price = _amount(cell('prix_vente'), 'Prix de vente');
        if (price == null || price <= 0) throw const FormatException('Prix de vente manquant ou nul.');
        final cost = _amount(cell('prix_achat'), 'Prix d’achat');
        final unit = _units[_key(cell('unite'))];
        if (unit == null) throw FormatException('Unité inconnue « ${cell('unite')} » (piece, kg, l ou pack).');
        final stockText = cell('stock').replaceAll(' ', '').replaceAll(',', '.');
        int? stock;
        if (stockText.isNotEmpty) {
          try {
            stock = Qty.toMilli(stockText);
          } on FormatException {
            throw FormatException('Stock invalide « ${cell('stock')} ».');
          }
          if (stock < 0) throw const FormatException('Stock négatif.');
        }
        final expiry = _date(cell('date_peremption'));
        final barcode = cell('code_barres').replaceAll(' ', '');
        if (barcode.isNotEmpty && seen.containsKey(barcode)) {
          throw FormatException('Code-barres déjà présent à la ligne ${seen[barcode]} du fichier.');
        }
        if (barcode.isNotEmpty) seen[barcode] = line;
        String? categoryId;
        final catName = cell('categorie');
        if (catName.isNotEmpty) {
          categoryId = categories[catName.toLowerCase()];
          if (categoryId == null) {
            categoryId = await catalog.upsertCategory(actor, name: catName, color: _colors[categories.length % _colors.length]);
            categories[catName.toLowerCase()] = categoryId;
            report.categoriesCreated++;
          }
        }

        final existing = barcode.isEmpty ? null : await catalog.byBarcode(actor.shopId, barcode);
        if (existing == null) {
          if (maxProducts != null && active >= maxProducts) {
            report.stoppedAtLimit = true;
            report.rejected.add(ImportRejection(line, 'Limite de $maxProducts produits de ton abonnement atteinte.'));
            continue;
          }
          await catalog.createProduct(actor,
              name: name, salePrice: price, purchasePrice: cost, categoryId: categoryId, unit: unit,
              barcode: barcode.isEmpty ? null : barcode, initialStock: Qty.fromMilli(stock ?? 0), expiryDate: expiry);
          active++;
          report.created++;
        } else {
          final id = existing['id'] as String;
          final before = await events.pendingCount();
          await catalog.updateProduct(actor, id,
              name: name, salePrice: price, purchasePrice: cost ?? existing['last_purchase_price'] as int?,
              categoryId: categoryId ?? existing['category_id'] as String?, unit: unit, barcode: barcode,
              alertThreshold: Qty.fromMilli(existing['alert_threshold'] as int), expiryDate: expiry);
          var changed = await events.pendingCount() != before;
          if (stock != null && stock != existing['stock_milli']) {
            await StockService(db, events).importGap(actor, id, stock);
            report.stockAdjusted++;
            changed = true;
          }
          changed ? report.updated++ : report.unchanged++;
        }
      } on FormatException catch (e) {
        report.rejected.add(ImportRejection(line, e.message));
      } on CatalogError catch (e) {
        report.rejected.add(ImportRejection(line, e.message));
      }
    }
    return report;
  }

  static String _key(String v) => v.trim().toLowerCase().replaceAll('é', 'e').replaceAll('è', 'e').replaceAll(' ', '_');

  static int? _amount(String v, String label) {
    final clean = v.replaceAll(RegExp(r'[\s\u00a0\u202fF]'), '').replaceAll('FCFA', '');
    if (clean.isEmpty) return null;
    final n = int.tryParse(clean);
    if (n == null || n < 0) throw FormatException('$label invalide « $v ».');
    return n;
  }

  /// « 2027-12-31 » ou « 31/12/2027 » → « 2027-12-31 ».
  static String? _date(String v) {
    if (v.isEmpty) return null;
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(v);
    final fr = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$').firstMatch(v);
    final (y, m, d) = iso != null
        ? (int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!))
        : fr != null
            ? (int.parse(fr[3]!), int.parse(fr[2]!), int.parse(fr[1]!))
            : throw FormatException('Date de péremption invalide « $v » (JJ/MM/AAAA).');
    final date = DateTime.utc(y, m, d);
    if (date.month != m || date.day != d) throw FormatException('Date de péremption invalide « $v ».');
    return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
  }
}
