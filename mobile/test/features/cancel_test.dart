import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/router.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/dashboard/dashboard_queries.dart';
import 'package:kolo/features/sale/cancel_sale_service.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/receipt.dart';
import 'package:kolo/features/sale/sale_service.dart';

/// Remises et annulation (US9).
void main() {
  late KoloDatabase db;
  late EventStore events;
  late CashSessionService cash;
  late SaleService sales;
  late CancelSaleService cancels;
  late String product;
  const awa = Actor(deviceId: 'dev', shopId: 'shop', userId: 'awa');
  const bob = Actor(deviceId: 'dev', shopId: 'shop', userId: 'bob');
  const owner = Authorizer('awa', 'Awa', 'owner');
  const cashier = Authorizer('bob', 'Bob', 'cashier');

  setUp(() async {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    cash = CashSessionService(db, events);
    sales = SaleService(db, events);
    cancels = CancelSaleService(db, events);
    product = await CatalogService(db, events).createProduct(awa, name: 'Huile', salePrice: 2000, initialStock: '10');
  });
  tearDown(() => db.close());

  Cart two() => Cart()..add(productId: product, name: 'Huile', unitPrice: 2000)..add(productId: product, name: 'Huile', unitPrice: 2000);
  Future<int> stock() async => (await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [product])) as int;

  test('remise : 1 000 sur 4 000 donne 3 000, jamais plus que le panier', () async {
    final cart = two();
    expect(cart.applyDiscount(4001), isFalse);
    expect(cart.applyDiscount(1000), isTrue);
    expect(cart.total, 3000);
    final s = await cash.open(awa, 0);
    final r = await sales.payCash(awa.withSession(s), cart, seriesPrefix: 'C01', received: 3000);
    expect(await receiptText(db, r.saleId, shopName: 'x', cashier: 'Awa'), contains('Remise : '));
    expect((await cash.figures(s)).theoretical, 3000);

    final shrinking = two()..applyDiscount(3000);
    shrinking.setQty(product, 1000);
    expect(shrinking.discount, 0, reason: 'le panier est passé sous la remise');
    expect(shrinking.total, 2000);
  });

  test('liste de remises : ajout, retrait, réception du serveur, réservée au gérant', () async {
    final d = DiscountService(db, events);
    await expectLater(d.add(awa, label: '', amount: 0), throwsA(isA<SaleError>()));
    await d.add(awa, label: 'Habitué', amount: 500);
    await ChangeApplier(db)({'entity': 'discount', 'data': {'id': 'd2', 'shop_id': 'shop', 'label': 'Gros', 'amount': 1000, 'active': 1, 'updated_at': 'x'}});
    expect((await d.active('shop')).map((x) => x['amount']), [500, 1000]);
    await d.remove(awa, (await d.active('shop')).first);
    expect((await d.active('shop')).single['label'], 'Gros');
    const s = SessionData(deviceId: 'd', token: 't', userId: 'u', shopId: 'shop', role: 'cashier', seriesPrefix: 'C01', hasPin: true);
    expect(redirectFor(s, '/remises'), '/jour');
    expect(redirectFor(s, '/ventes'), isNull);
  });

  test('annulation : stock, caisse et chiffre du jour remis, ticket conservé, numérotation sans trou', () async {
    final s = await cash.open(awa, 5000);
    final a = awa.withSession(s);
    final r = await sales.payCash(a, two(), seriesPrefix: 'C01', received: 4000);
    expect(await stock(), 8000);
    await expectLater(cancels.cancel(a, r.saleId, reason: ' ', by: owner), throwsA(isA<SaleError>()));
    await cancels.cancel(a, r.saleId, reason: 'Erreur de saisie', by: owner);

    expect(await stock(), 10000);
    expect((await cash.figures(s)).theoretical, 5000);
    expect((await DashboardQueries(db).stats('shop', Period.today)).salesCount, 0);
    final v = (await db.row('SELECT * FROM sales WHERE id = ?', [r.saleId]))!;
    expect([v['status'], v['ticket_no'], v['total']], ['cancelled', 'C01-000001', 4000]);
    expect((await cancels.recent('shop')).length, 1, reason: 'la vente inverse n’est pas une vente de plus');

    final count = await events.pendingCount();
    await expectLater(cancels.cancel(a, r.saleId, reason: 'x', by: owner), throwsA(isA<SaleError>()));
    expect(await events.pendingCount(), count, reason: 'un refus n’écrit rien');
    expect((await sales.payCash(a, two(), seriesPrefix: 'C01', received: 4000)).ticketNo, 'C01-000002');
    expect(await events.verifyChain('dev'), isTrue);
  });

  test('caisse clôturée : intacte, l’annulation sort de la caisse du jour', () async {
    final first = await cash.open(awa, 5000);
    final r = await sales.payCash(awa.withSession(first), two(), seriesPrefix: 'C01', received: 4000);
    await cash.close(awa, first, counted: 9000);
    await expectLater(cancels.cancel(awa, r.saleId, reason: 'x', by: owner), throwsA(isA<SaleError>()));
    final second = await cash.open(awa, 5000);
    await cancels.cancel(awa.withSession(second), r.saleId, reason: 'x', by: owner);
    expect((await cash.figures(first)).theoretical, 9000);
    expect((await cash.figures(second)).theoretical, 1000);
  });

  test('caissier : PIN d’un gérant, ou droit donné par le propriétaire', () async {
    final s = await cash.open(bob, 0);
    final b = bob.withSession(s);
    final r = await sales.payCash(b, two(), seriesPrefix: 'C01', received: 4000);
    await db.insertRow('members', {'user_id': 'bob', 'shop_id': 'shop', 'name': 'Bob', 'role': 'cashier'});
    await expectLater(cancels.cancel(b, r.saleId, reason: 'x', by: cashier), throwsA(isA<SaleError>()));
    expect(await cancels.canAuthorize(b, const Authorizer('zoe', 'Zoé', 'cashier')), isFalse);
    expect(await cancels.canAuthorize(b, owner), isTrue);
    await db.exec("UPDATE members SET can_cancel_sales = 1 WHERE user_id = 'bob'");
    await cancels.cancel(b, r.saleId, reason: 'x', by: cashier);
    expect(await stock(), 10000);
  });

  test('crédit : encours repris au client', () async {
    await db.insertRow('customers', {'id': 'rose', 'shop_id': 'shop', 'name': 'Rose', 'credit_limit': 9000, 'updated_at': 'x'});
    final a = awa.withSession(await cash.open(awa, 0));
    final r = await sales.validate(a, two()..customerId = 'rose', seriesPrefix: 'C01', payments: [const PaymentInput('credit', 4000)]);
    await cancels.cancel(a, r.saleId, reason: 'x', by: owner);
    expect(await db.scalar("SELECT balance FROM customers WHERE id = 'rose'"), 0);
  });
}
