import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/cash_session/closing_calculator.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/dashboard/dashboard_queries.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/sale_service.dart';

// Identifiants fixes : le serveur rejoue ces événements (server/tests/Api/MobileContractTest.php).
const deviceId = 'd0000000-0000-4000-8000-000000000001';
const shopId = 'a0000000-0000-4000-8000-000000000001';
const userId = 'b0000000-0000-4000-8000-000000000001';
const defaultCustomer = 'c0000000-0000-4000-8000-000000000001';

void main() {
  late KoloDatabase db;
  late EventStore events;
  late CatalogService catalog;
  late CashSessionService cash;
  late SaleService sales;
  const actor = Actor(deviceId: deviceId, shopId: shopId, userId: userId);

  setUp(() async {
    db = KoloDatabase(NativeDatabase.memory());
    var n = 0;
    events = EventStore(db, newId: () {
      n++;
      return 'e${n.toRadixString(16).padLeft(7, '0')}-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}';
    });
    catalog = CatalogService(db, events);
    cash = CashSessionService(db, events);
    sales = SaleService(db, events);
    await db.insertRow('customers', {'id': defaultCustomer, 'shop_id': shopId, 'name': 'Client divers', 'is_default': 1, 'updated_at': 'x'});
  });
  tearDown(() => db.close());

  group('calcul de clôture', () {
    test('écart nul', () {
      const f = ClosingFigures(openingFloat: 50000, cashSales: 12000, deposits: 0, expenses: 3000, creditRepaidCash: 0, mobileMoneySales: 0, creditSales: 0);
      expect(f.theoretical, 59000);
      expect(ClosingResult(59000, 59000).gap, 0);
      expect(ClosingResult(59000, 59000).needsConfirmation, isFalse);
    });
    test('55 000 comptés pour 59 000 : −4 000, 6,8 %, confirmation exigée', () {
      final r = ClosingResult(59000, 55000);
      expect(r.gap, -4000);
      expect(r.gapPercent.toStringAsFixed(1), '-6.8');
      expect(r.needsConfirmation, isTrue);
    });
    test('mobile money et crédit ne sont pas dans le tiroir', () {
      const f = ClosingFigures(openingFloat: 10000, cashSales: 5000, deposits: 0, expenses: 0, creditRepaidCash: 0, mobileMoneySales: 20000, creditSales: 8000);
      expect(f.theoretical, 15000);
    });
    test('petit écart sans confirmation', () => expect(ClosingResult(59000, 58900).needsConfirmation, isFalse));
  });

  group('catalogue', () {
    test('nom et prix obligatoires, code-barres unique', () async {
      await expectLater(catalog.createProduct(actor, name: ' ', salePrice: 100), throwsA(isA<CatalogError>()));
      await expectLater(catalog.createProduct(actor, name: 'Pain', salePrice: 0), throwsA(isA<CatalogError>()));
      await catalog.createProduct(actor, name: 'Coca', salePrice: 400, barcode: '5449000000996');
      await expectLater(catalog.createProduct(actor, name: 'Fanta', salePrice: 400, barcode: '5449000000996'), throwsA(isA<CatalogError>()));
    });
    test('stock initial : mouvement « initial » et recherche', () async {
      final id = await catalog.createProduct(actor, name: 'Riz parfumé 1 kg', salePrice: 1200, initialStock: '20');
      expect((await db.row('SELECT stock_milli FROM products WHERE id = ?', [id]))!['stock_milli'], 20000);
      expect(await db.scalar("SELECT COUNT(*) FROM stock_movements WHERE type = 'initial'"), 1);
      expect((await catalog.products(shopId, search: 'riz')).length, 1);
    });
  });

  group('caisse et vente', () {
    test('une seule caisse ouverte par personne', () async {
      await cash.open(actor, 50000);
      await expectLater(cash.open(actor, 1000), throwsA(isA<CashSessionError>()));
    });

    test('dépense : motif obligatoire, précision pour « autre »', () async {
      final s = await cash.open(actor, 50000);
      await expectLater(cash.movement(actor, s, type: 'out', reason: 'autre', amount: 500), throwsA(isA<CashSessionError>()));
      await cash.movement(actor, s, type: 'out', reason: 'transport', amount: 1500);
      expect((await cash.figures(s)).theoretical, 48500);
    });

    test('panier : appui répété = quantité +1, prix figé', () {
      final cart = Cart()
        ..add(productId: 'p', name: 'Riz', unitPrice: 1200)
        ..add(productId: 'p', name: 'Riz', unitPrice: 9999);
      expect(cart.lines.single.qtyMilli, 2000);
      expect(cart.total, 2400);
      cart.setQty('p', 0);
      expect(cart.isEmpty, isTrue);
    });

    test('vente espèces : rendu calculé, tickets sans trou, stock peut passer négatif', () async {
      final p = await catalog.createProduct(actor, name: 'Huile 1 L', salePrice: 1500, initialStock: '1');
      final s = await cash.open(actor, 10000);
      final a = actor.withSession(s);
      final cart = Cart()..add(productId: p, name: 'Huile 1 L', unitPrice: 1500)..add(productId: p, name: 'Huile 1 L', unitPrice: 1500);
      await expectLater(sales.payCash(a, cart, seriesPrefix: 'C01', received: 2000), throwsA(isA<SaleError>()));
      final r1 = await sales.payCash(a, cart, seriesPrefix: 'C01', received: 5000);
      expect(r1.ticketNo, 'C01-000001');
      expect(r1.change, 2000);
      final r2 = await sales.payCash(a, Cart()..add(productId: p, name: 'Huile 1 L', unitPrice: 1500), seriesPrefix: 'C01', received: 1500);
      expect(r2.ticketNo, 'C01-000002');
      expect((await db.row('SELECT stock_milli FROM products WHERE id = ?', [p]))!['stock_milli'], -2000);
      expect((await cash.figures(s)).theoretical, 14500);
    });

    test('vente à crédit : client nommé obligatoire, encours augmenté', () async {
      final p = await catalog.createProduct(actor, name: 'Sucre', salePrice: 900, initialStock: '10');
      final s = await cash.open(actor, 0);
      final a = actor.withSession(s);
      final cart = Cart()..add(productId: p, name: 'Sucre', unitPrice: 900)..customerId = defaultCustomer;
      await expectLater(sales.validate(a, cart, seriesPrefix: 'C01', payments: [const PaymentInput('credit', 900)]), throwsA(isA<SaleError>()));
      await db.insertRow('customers', {'id': 'mama', 'shop_id': shopId, 'name': 'Mama Ngono', 'credit_limit': 20000, 'updated_at': 'x'});
      cart.customerId = 'mama';
      await sales.validate(a, cart, seriesPrefix: 'C01', payments: [const PaymentInput('credit', 900)]);
      expect((await db.row("SELECT balance FROM customers WHERE id = 'mama'"))!['balance'], 900);
    });
  });

  test('parcours « jour 1 » : produits, caisse, vente, clôture juste, tableau du jour', () async {
    final cat = await catalog.upsertCategory(actor, name: 'Épicerie', color: '#3FAE7A', isFood: true);
    final riz = await catalog.createProduct(actor, name: 'Riz parfumé 1 kg', salePrice: 1200, categoryId: cat, initialStock: '20', barcode: '6001234567890');
    await catalog.createProduct(actor, name: 'Huile 1 L', salePrice: 1500, categoryId: cat, initialStock: '15');
    await catalog.createProduct(actor, name: 'Sucre 1 kg', salePrice: 900, categoryId: cat, initialStock: '18');
    await catalog.createProduct(actor, name: 'Lait en poudre', salePrice: 2500, categoryId: cat, initialStock: '6');
    await catalog.createProduct(actor, name: 'Savon', salePrice: 350, categoryId: cat, initialStock: '40');
    final session = await cash.open(actor, 50000);
    final a = actor.withSession(session);
    final cart = Cart()..add(productId: riz, name: 'Riz parfumé 1 kg', unitPrice: 1200)..add(productId: riz, name: 'Riz parfumé 1 kg', unitPrice: 1200);
    cart.customerId = defaultCustomer;
    final receipt = await sales.payCash(a, cart, seriesPrefix: 'C01', received: 5000);
    expect(receipt.change, 2600);
    final closing = await cash.close(a, session, counted: 52400);
    expect(closing.gap, 0);

    final stats = await DashboardQueries(db).stats(shopId, Period.today);
    expect(stats.revenue, 2400);
    expect(stats.salesCount, 1);
    expect(stats.top.first['name'], 'Riz parfumé 1 kg');
    expect(await events.verifyChain(deviceId), isTrue);
    expect(await events.pendingCount(), 9);

    // Export pour le test de contrat côté serveur.
    final rows = await db.rows('SELECT * FROM local_events ORDER BY device_seq');
    final exported = rows
        .map((e) => {
              'event_id': e['event_id'], 'shop_id': e['shop_id'], 'device_seq': e['device_seq'], 'type': e['type'],
              'occurred_at': e['occurred_at'], 'user_id': e['user_id'],
              if (e['session_id'] != null) 'session_id': e['session_id'],
              'payload': jsonDecode(e['payload'] as String), 'prev_hash': e['prev_hash'], 'hash': e['hash'],
            })
        .toList();
    final out = File('../server/tests/fixtures/mobile_day_one.json');
    out.parent.createSync(recursive: true);
    out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'device_id': deviceId, 'shop_id': shopId, 'user_id': userId, 'default_customer_id': defaultCustomer, 'events': exported,
    }));
  });
}
