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
import 'package:kolo/core/notify/local_notifier.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/catalog/expiry_alerts.dart';
import 'package:kolo/features/catalog/expiry_screen.dart';
import 'package:kolo/features/catalog/stock_alerts.dart';

const shopId = 'a0000000-0000-4000-8000-000000000113';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000113', shopId: shopId, userId: 'b0000000-0000-4000-8000-000000000113');

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late KoloDatabase db;
  late CatalogService catalog;

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    catalog = CatalogService(db, EventStore(db));
  });
  tearDown(() => db.close());

  Matcher refused(String message) => throwsA(isA<CatalogError>().having((e) => e.field, 'field', 'expiry_date').having((e) => e.message, 'message', message));

  test('T113 : date de péremption obligatoire dans une catégorie alimentaire, facultative ailleurs', () async {
    final epicerie = await catalog.upsertCategory(actor, name: 'Épicerie', color: '#22AA55', isFood: true);
    final quincaillerie = await catalog.upsertCategory(actor, name: 'Quincaillerie', color: '#888888');

    await expectLater(catalog.createProduct(actor, name: 'Lait', salePrice: 500, categoryId: epicerie),
        refused('Date de péremption obligatoire pour un produit alimentaire.'));
    await expectLater(catalog.createProduct(actor, name: 'Lait', salePrice: 500, categoryId: epicerie, expiryDate: '2027-02-30'),
        refused('Date de péremption invalide.'));
    final lait = await catalog.createProduct(actor, name: 'Lait', salePrice: 500, categoryId: epicerie, expiryDate: '2027-02-28');
    expect(await db.scalar('SELECT expiry_date FROM products WHERE id = ?', [lait]), '2027-02-28');

    final clou = await catalog.createProduct(actor, name: 'Clous', salePrice: 200, categoryId: quincaillerie);
    await catalog.createProduct(actor, name: 'Sans catégorie', salePrice: 200);

    // Modifier le prix d'un produit alimentaire garde sa date ; déplacer un produit sans date vers l'alimentaire est refusé.
    await catalog.updateProduct(actor, lait, name: 'Lait', salePrice: 550, categoryId: epicerie);
    expect(await db.scalar('SELECT sale_price FROM products WHERE id = ?', [lait]), 550);
    await expectLater(catalog.updateProduct(actor, clou, name: 'Clous', salePrice: 200, categoryId: epicerie),
        refused('Date de péremption obligatoire pour un produit alimentaire.'));
    await catalog.updateProduct(actor, clou, name: 'Clous', salePrice: 200, categoryId: epicerie, expiryDate: '2030-01-01');
    expect(await db.scalar('SELECT category_id FROM products WHERE id = ?', [clou]), epicerie);
  });

  test('T114 : une alerte par palier J-30, J-7, J-1, jamais répétée, et de nouveau pour un nouveau lot', () async {
    final notifier = MemoryNotifier();
    final alerts = ExpiryAlerts(db, notifier);
    final day = DateTime(2027, 3, 1);
    String plus(int d) => day.add(Duration(days: d)).toIso8601String().substring(0, 10);
    final lait = await catalog.createProduct(actor, name: 'Lait', salePrice: 500, initialStock: '4', expiryDate: plus(30));
    await catalog.createProduct(actor, name: 'Yaourt', salePrice: 300, initialStock: '6', expiryDate: plus(7));
    await catalog.createProduct(actor, name: 'Pain', salePrice: 150, initialStock: '10', expiryDate: plus(1));
    await catalog.createProduct(actor, name: 'Riz', salePrice: 1200, initialStock: '10', expiryDate: plus(90));
    await catalog.createProduct(actor, name: 'Épuisé', salePrice: 100, expiryDate: plus(1));

    expect(await alerts.check(shopId, day), 3);
    expect(notifier.shown.single, (NoticeIds.expiry, 'Péremption proche : 3 produits',
        'Pain : périme demain ; Yaourt : périme dans 7 jours ; Lait : périme dans 30 jours.'));

    // Rouvrir l'application le même jour, puis le lendemain : rien de nouveau.
    await alerts.check(shopId, day);
    await alerts.check(shopId, day.add(const Duration(days: 1)));
    expect(notifier.shown, hasLength(1));

    // J-1 du yaourt, puis J-7 du lait ; ouverte en retard à J-0, l'alerte J-1 du lait tombe une fois.
    await alerts.check(shopId, day.add(const Duration(days: 6)));
    expect(notifier.shown.last.$3, 'Yaourt : périme demain.');
    await alerts.check(shopId, day.add(const Duration(days: 23)));
    expect(notifier.shown.last.$3, 'Lait : périme dans 7 jours.');
    await alerts.check(shopId, day.add(const Duration(days: 30)));
    expect(notifier.shown.last.$3, 'Lait : périme aujourd’hui.');
    await alerts.check(shopId, day.add(const Duration(days: 31)));
    expect(notifier.shown, hasLength(4));

    // Nouveau lot avec une nouvelle date : les paliers repartent.
    await catalog.updateProduct(actor, lait, name: 'Lait', salePrice: 500, expiryDate: plus(60));
    await alerts.check(shopId, day.add(const Duration(days: 31)));
    expect(notifier.shown.last.$3, 'Lait : périme dans 29 jours.');
  });

  test('T114 : avertissement non bloquant pour un produit périmé au panier', () {
    final today = DateTime(2027, 3, 1);
    expect(ExpiryAlerts.cartWarning({'name': 'Lait', 'expiry_date': '2027-02-28'}, today),
        'Produit périmé : Lait (date 28/02/2027). La vente reste possible.');
    expect(ExpiryAlerts.cartWarning({'name': 'Lait', 'expiry_date': '2027-03-01'}, today), isNull, reason: 'encore vendable le jour même');
    expect(ExpiryAlerts.cartWarning({'name': 'Clous', 'expiry_date': null}, today), isNull);
  });

  Future<void> seedToSell(DateTime day) async {
    String plus(int d) => day.add(Duration(days: d)).toIso8601String().substring(0, 10);
    await catalog.createProduct(actor, name: 'Yaourt', salePrice: 300, initialStock: '6', expiryDate: plus(5));
    await catalog.createProduct(actor, name: 'Lait', salePrice: 500, initialStock: '4', expiryDate: plus(30));
    await catalog.createProduct(actor, name: 'Biscuits', salePrice: 200, initialStock: '3', expiryDate: plus(-2));
    await catalog.createProduct(actor, name: 'Riz', salePrice: 1200, initialStock: '10', expiryDate: plus(31));
    await catalog.createProduct(actor, name: 'Épuisé', salePrice: 100, expiryDate: plus(3));
    await catalog.createProduct(actor, name: 'Clous', salePrice: 50, initialStock: '100');
  }

  test('T115 : produits à écouler sous 30 jours, triés par date, avec stock', () async {
    final day = DateTime(2027, 3, 1);
    await seedToSell(day);
    final list = await productsToSell(db, shopId, day);
    expect([for (final p in list) p['name']], ['Biscuits', 'Yaourt', 'Lait']);
    expect(list.first['stock_milli'], 3000);
  });

  testWidgets('T115 : écran « Produits à écouler »', (tester) async {
    final day = DateTime(2027, 3, 1);
    final vault = MemoryTokenVault()..value = 'jeton';
    await tester.runAsync(() async {
      await seedToSell(day);
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [actor.deviceId]);
      await SessionStore(db, vault, () => 'x').save(const SessionData(
          deviceId: 'd0000000-0000-4000-8000-000000000113', token: 'jeton', userId: 'b0000000-0000-4000-8000-000000000113', userName: 'Awa',
          shopId: shopId, shopName: 'Boutique', role: 'owner', seriesPrefix: 'C01'));
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        tokenVaultProvider.overrideWithValue(vault),
        localNotifierProvider.overrideWithValue(MemoryNotifier()),
        todayProvider.overrideWithValue(() => day),
      ],
      child: MaterialApp(theme: KoloTheme.light(), home: const ExpiryScreen()),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 produits à écouler'), findsOneWidget);
    expect(find.text('27/02/2027 · Périmé'), findsOneWidget);
    expect(find.text('06/03/2027 · Périme dans 5 jours'), findsOneWidget);
    expect(find.text('Riz'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
