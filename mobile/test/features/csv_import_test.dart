import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/app/theme.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/catalog/csv_import_screen.dart';
import 'package:kolo/features/catalog/csv_import_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000105';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000105', shopId: shopId, userId: 'b0000000-0000-4000-8000-000000000105');

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late KoloDatabase db;
  late EventStore events;
  late CatalogService catalog;
  late CsvImportService importer;

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    catalog = CatalogService(db, events);
    importer = CsvImportService(db, events, catalog);
  });
  tearDown(() => db.close());

  Future<int> count(String sql, [List<Object?> args = const []]) async => (await db.scalar(sql, args)) as int;

  test('50 lignes dont 10 codes-barres existants : 40 créations, 10 mises à jour, écarts de stock tracés', () async {
    for (var k = 0; k < 10; k++) {
      await catalog.createProduct(actor, name: 'Ancien $k', salePrice: 100, initialStock: '5', barcode: '600000000${k.toString().padLeft(4, '0')}');
    }
    final lines = ['nom;prix_vente;prix_achat;categorie;unite;stock;code_barres;date_peremption'];
    for (var k = 0; k < 50; k++) {
      final code = k < 10 ? '600000000${k.toString().padLeft(4, '0')}' : '700000000${k.toString().padLeft(4, '0')}';
      lines.add('Produit $k;${1000 + k};800;${k.isEven ? 'Épicerie' : 'Boissons'};piece;${k < 10 ? 8 : 20};$code;');
    }
    final report = await importer.run(actor, utf8.encode(lines.join('\n')));
    expect(report.created, 40);
    expect(report.updated, 10);
    expect(report.rejected, isEmpty);
    expect(report.categoriesCreated, 2);
    expect(report.stockAdjusted, 10);
    expect(await count('SELECT COUNT(*) FROM products WHERE active = 1'), 50);
    final p0 = await db.row("SELECT * FROM products WHERE barcode = '6000000000000'");
    expect([p0!['name'], p0['sale_price'], p0['last_purchase_price'], p0['stock_milli']], ['Produit 0', 1000, 800, 8000]);
    final move = await db.row("SELECT * FROM stock_movements WHERE type = 'import' AND product_id = ?", [p0['id']]);
    expect([move!['qty_milli'], move['resulting_milli'], move['reason']], [3000, 8000, 'Ajustement import']);
    final event = await db.row("SELECT payload FROM local_events WHERE type = 'stock.adjusted' LIMIT 1");
    expect(jsonDecode(event!['payload'] as String), containsPair('type', 'import'));

    // Le même fichier une seconde fois : rien ne change, rien ne part.
    final pending = await events.pendingCount();
    final again = await importer.run(actor, utf8.encode(lines.join('\n')));
    expect([again.created, again.updated, again.unchanged], [0, 0, 50]);
    expect(await events.pendingCount(), pending);
  });

  test('fichier Excel : virgules, Windows-1252, guillemets, BOM, dates et quantités à la française', () async {
    final text = 'Nom,Prix_vente,Categorie,Unite,Stock,Date_peremption\r\n'
        '"Huile ""Mayor"", 1 L",1 500,Épicerie,litre,"2,5",31/12/2027\r\n'
        'Crème,900,Épicerie,pièce,3,2027-01-15\r\n';
    // Excel enregistre en Windows-1252 : É = 0xC9, è = 0xE8 (un octet, invalide en UTF-8).
    final report = await importer.run(actor, latin1.encode(text));
    expect(report.rejected.map((r) => r.reason), isEmpty);
    expect(report.created, 2);
    final huile = await db.row("SELECT * FROM products WHERE name LIKE 'Huile%'");
    expect([huile!['name'], huile['sale_price'], huile['unit'], huile['stock_milli'], huile['expiry_date']],
        ['Huile "Mayor", 1 L', 1500, 'l', 2500, '2027-12-31']);
    expect(await db.scalar('SELECT name FROM categories'), 'Épicerie');
    expect(await db.scalar("SELECT name FROM products WHERE unit = 'piece'"), 'Crème');

    final bom = [0xEF, 0xBB, 0xBF, ...utf8.encode('nom;prix_vente\nThé vert;700\n')];
    expect((await importer.run(actor, bom)).created, 1);
    expect(await db.scalar("SELECT COUNT(*) FROM products WHERE name = 'Thé vert'"), 1);
  });

  test('lignes invalides refusées avec leur motif, les autres passent', () async {
    final report = await importer.run(actor, utf8.encode([
      'nom;prix_vente;unite;stock;date_peremption;code_barres',
      'Bon produit;500;piece;10;;',
      ';500;piece;1;;',
      'Sans prix;;piece;1;;',
      'Prix texte;abc;piece;1;;',
      'Unité bizarre;500;sac;1;;',
      'Stock négatif;500;piece;-2;;',
      'Date fausse;500;piece;1;31/02/2027;',
      'Code court;500;piece;1;;12',
      'Premier;500;piece;1;;5550001',
      'Second même code;600;piece;1;;5550001',
      '',
    ].join('\n')));
    expect(report.created, 2);
    expect(report.rejected.map((r) => r.line), [3, 4, 5, 6, 7, 8, 9, 11]);
    expect(report.rejected.map((r) => r.reason), [
      'Nom manquant.', 'Prix de vente manquant ou nul.', 'Prix de vente invalide « abc ».',
      'Unité inconnue « sac » (piece, kg, l ou pack).', 'Stock négatif.', 'Date de péremption invalide « 31/02/2027 ».',
      'Ce code-barres n’est pas valide.', 'Code-barres déjà présent à la ligne 10 du fichier.',
    ]);
    expect(await db.scalar("SELECT name FROM products WHERE barcode = '5550001'"), 'Premier');
  });

  test('en-tête manquant, fichier vide, limite de la taille d’abonnement', () async {
    expect((await importer.run(actor, utf8.encode('produit;prix\nRiz;100'))).rejected.single.reason, contains('En-tête attendu'));
    expect((await importer.run(actor, <int>[])).rejected.single.reason, 'Fichier vide.');
    await catalog.createProduct(actor, name: 'Déjà là', salePrice: 100);
    final report = await importer.run(actor, utf8.encode('nom;prix_vente\nA;1\nB;2\nC;3\nD;4\n'), maxProducts: 3);
    expect(report.created, 2);
    expect(report.stoppedAtLimit, isTrue);
    expect(report.rejected.map((r) => r.line), [4, 5]);
    expect(report.rejected.first.reason, 'Limite de 3 produits de ton abonnement atteinte.');
  });

  test('le modèle fourni s’importe tel quel', () async {
    final report = await importer.run(actor, utf8.encode(CsvImportService.template));
    expect([report.created, report.rejected.length], [3, 0]);
    expect(await db.scalar("SELECT stock_milli FROM products WHERE name = 'Sucre en poudre'"), 12500);
  });

  testWidgets('écran : choisir le fichier, voir créations et lignes refusées', (tester) async {
    final vault = MemoryTokenVault()..value = 'jeton';
    await tester.runAsync(() async {
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [actor.deviceId]);
      await SessionStore(db, vault, () => 'x').save(const SessionData(
          deviceId: 'd0000000-0000-4000-8000-000000000105', token: 'jeton', userId: 'b0000000-0000-4000-8000-000000000105', userName: 'Awa',
          shopId: shopId, shopName: 'Boutique', role: 'owner', seriesPrefix: 'C01'));
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        tokenVaultProvider.overrideWithValue(vault),
        pickCsvProvider.overrideWithValue(() async => utf8.encode('nom;prix_vente\nRiz;1200\nSans prix;\n')),
      ],
      child: MaterialApp(theme: KoloTheme.light(), home: const CsvImportScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choisir le fichier CSV'));
    await tester.pumpAndSettle();
    expect(find.text('Résultat'), findsOneWidget);
    expect(find.text('Ligne 3'), findsOneWidget);
    expect(find.text('Prix de vente manquant ou nul.'), findsOneWidget);
    expect(await tester.runAsync(() => db.scalar("SELECT COUNT(*) FROM products WHERE name = 'Riz'")), 1);
    await tester.pumpWidget(const SizedBox());
  });
}
