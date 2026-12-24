import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/money/fcfa.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/cash_session/closing_calculator.dart';
import 'package:kolo/features/cash_session/closing_report_pdf.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/catalog/stock_service.dart';
import 'package:kolo/features/dashboard/dashboard_queries.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/receipt.dart';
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
    test('confirmation seulement au-delà de 5 %', () {
      expect(const ClosingResult(100000, 95000).needsConfirmation, isFalse);
      expect(const ClosingResult(100000, 94999).needsConfirmation, isTrue);
      expect(const ClosingResult(0, 500).needsConfirmation, isTrue);
    });
  });

  group('catalogue', () {
    test('nom et prix obligatoires, code-barres unique', () async {
      await expectLater(catalog.createProduct(actor, name: ' ', salePrice: 100), throwsA(isA<CatalogError>()));
      await expectLater(catalog.createProduct(actor, name: 'Pain', salePrice: 0), throwsA(isA<CatalogError>()));
      await catalog.createProduct(actor, name: 'Coca', salePrice: 400, barcode: '5449000000996');
      await expectLater(catalog.createProduct(actor, name: 'Fanta', salePrice: 400, barcode: '5449000000996'), throwsA(isA<CatalogError>()));
    });
    test('modification : seuls les champs changés partent, son propre code-barres est accepté', () async {
      final id = await catalog.createProduct(actor, name: 'Coca', salePrice: 400, barcode: '5449000000996');
      await catalog.createProduct(actor, name: 'Fanta', salePrice: 400, barcode: '5449000000997');
      await catalog.updateProduct(actor, id, name: 'Coca', salePrice: 450, barcode: '5449000000996');
      expect((await db.row('SELECT sale_price FROM products WHERE id = ?', [id]))!['sale_price'], 450);
      final e = (await db.row("SELECT payload FROM local_events WHERE type = 'product.updated'"))!;
      expect(jsonDecode(e['payload'] as String), {'product_id': id, 'sale_price': 450});
      await catalog.updateProduct(actor, id, name: 'Coca', salePrice: 450, barcode: '5449000000996');
      expect(await db.scalar("SELECT COUNT(*) FROM local_events WHERE type = 'product.updated'"), 1, reason: 'rien de changé, rien d’envoyé');
      for (final bad in ['5449000000997', 'a b']) {
        await expectLater(catalog.updateProduct(actor, id, name: 'Coca', salePrice: 450, barcode: bad), throwsA(isA<CatalogError>()));
      }
      await catalog.deactivate(actor, id);
      expect((await catalog.products(shopId)).map((p) => p['name']), ['Fanta']);
    });
    test('stock : réception, sortie, inventaire, motif obligatoire, historique', () async {
      final stock = StockService(db, events);
      final id = await catalog.createProduct(actor, name: 'Riz', salePrice: 1000, unit: 'kg', initialStock: '2');
      Future<int> left() async => (await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [id])) as int;
      await expectLater(stock.adjust(actor, id, StockMove.reception, quantity: '5', reason: ' '), throwsA(isA<CatalogError>()));
      await expectLater(stock.adjust(actor, id, StockMove.exit, quantity: '0', reason: 'Casse'), throwsA(isA<CatalogError>()));
      await expectLater(stock.adjust(actor, id, StockMove.reception, quantity: 'abc', reason: 'x'), throwsA(isA<CatalogError>()));
      expect(await stock.adjust(actor, id, StockMove.reception, quantity: '24.5', reason: 'Réception fournisseur', unitCost: 700), 24500);
      expect(await stock.adjust(actor, id, StockMove.exit, quantity: '1.5', reason: 'Casse'), -1500);
      expect(await stock.adjust(actor, id, StockMove.inventory, quantity: '20', reason: StockService.inventoryReason), -5000);
      await expectLater(stock.adjust(actor, id, StockMove.inventory, quantity: '20', reason: 'Inventaire'), throwsA(isA<CatalogError>()));
      expect(await left(), 20000);
      expect((await db.row('SELECT last_purchase_price FROM products WHERE id = ?', [id]))!['last_purchase_price'], 700);
      final h = await stock.history(id);
      expect(h.map((m) => [m['type'], m['qty_milli'], m['resulting_milli']]).toList(), [
        ['adjust', -5000, 20000], ['out', -1500, 25000], ['in', 24500, 26500], ['initial', 2000, 2000],
      ]);
      final e = jsonDecode((await db.row("SELECT payload FROM local_events WHERE type = 'stock.adjusted' ORDER BY device_seq LIMIT 1"))!['payload'] as String);
      expect(e, containsPair('qty', '24.500'));
      expect(e, containsPair('unit_cost', 700));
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
      await cash.movement(actor, s, type: 'out', reason: 'depense_courante', amount: 1500);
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

    test('caisse clôturée : plus de mouvement ni de seconde clôture, rapport PDF produit', () async {
      final s = await cash.open(actor, 10000);
      await expectLater(closingReportPdf(db, cash, s, shopName: 'Test', cashier: 'Awa'), throwsA(isA<CashSessionError>()));
      await cash.close(actor, s, counted: 10000);
      await expectLater(cash.movement(actor, s, type: 'in', reason: 'apport', amount: 500), throwsA(isA<CashSessionError>()));
      await expectLater(cash.close(actor, s, counted: 10000), throwsA(isA<CashSessionError>()));
      final pdf = await closingReportPdf(db, cash, s, shopName: 'Épicerie Bello', cashier: 'Awa');
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });

    test('ticket : commerce, NIU, articles, rendu ; crédit à régler', () async {
      await db.insertRow('shops', {'id': shopId, 'name': 'Épicerie Bello', 'niu': 'M0123'});
      final p = await catalog.createProduct(actor, name: 'Huile', salePrice: 1500);
      final s = await cash.open(actor, 0);
      final a = actor.withSession(s);
      Cart one() => Cart()..add(productId: p, name: 'Huile', unitPrice: 1500);
      final r = await sales.payCash(a, one(), seriesPrefix: 'C01', received: 2000);
      final text = await receiptText(db, r.saleId, shopName: 'x', cashier: 'Awa');
      for (final part in ['Épicerie Bello', 'NIU : M0123', 'C01-000001', 'Huile · 1 ×', 'TOTAL : ${Fcfa.format(1500)}', 'Rendu : 500 F', 'Caisse : Awa']) {
        expect(text, contains(part));
      }
      expect(text, isNot(contains('à régler')));
      await db.insertRow('customers', {'id': 'cli', 'shop_id': shopId, 'name': 'Mama', 'credit_limit': 5000, 'updated_at': 'x'});
      final c = await sales.validate(a, one()..customerId = 'cli', seriesPrefix: 'C01', payments: [const PaymentInput('credit', 1500)]);
      expect(await receiptText(db, c.saleId, shopName: 'x', cashier: 'Awa'), contains('Vente à crédit, à régler'));
    });

    test('numéro WhatsApp', () {
      expect(whatsappNumber('6 99 11 22 33'), '237699112233');
      expect(whatsappNumber('+237 699112233'), '237699112233');
      expect(whatsappNumber('123'), isNull);
      expect(whatsappUri('237699112233', 'a & b').queryParameters['text'], 'a & b');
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
    final riz = await catalog.createProduct(actor, name: 'Riz parfumé 1 kg', salePrice: 1200, categoryId: cat, initialStock: '20', expiryDate: '2027-06-30', barcode: '6001234567890');
    await catalog.createProduct(actor, name: 'Huile 1 L', salePrice: 1500, categoryId: cat, initialStock: '15', expiryDate: '2027-06-30');
    await catalog.createProduct(actor, name: 'Sucre 1 kg', salePrice: 900, categoryId: cat, initialStock: '18', expiryDate: '2027-06-30');
    await catalog.createProduct(actor, name: 'Lait en poudre', salePrice: 2500, categoryId: cat, initialStock: '6', expiryDate: '2027-06-30');
    await catalog.createProduct(actor, name: 'Savon', salePrice: 350, categoryId: cat, initialStock: '40', expiryDate: '2027-06-30');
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
