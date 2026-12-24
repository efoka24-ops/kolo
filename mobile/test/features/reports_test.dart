import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/reports/report_pdf.dart';
import 'package:kolo/features/reports/report_queries.dart';
import 'package:kolo/features/sale/cancel_sale_service.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/sale_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000135';
const owner = 'b0000000-0000-4000-8000-000000000135';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000135', shopId: shopId, userId: owner);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late KoloDatabase db;
  late EventStore events;
  late SaleService sales;
  late Actor till;
  late String biscuit;
  late String sel;
  final today = DateTime.now();
  final week = ReportRange.of(ReportPeriod.week, today);

  setUp(() async {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    sales = SaleService(db, events);
    final catalog = CatalogService(db, events);
    biscuit = await catalog.createProduct(actor, name: 'Biscuit', salePrice: 120, purchasePrice: 100, initialStock: '200');
    sel = await catalog.createProduct(actor, name: 'Sel', salePrice: 300, initialStock: '200');
    till = actor.withSession(await CashSessionService(db, events).open(actor, 0));
  });
  tearDown(() => db.close());

  Future<SaleReceipt> sell(String id, String name, int price, int qty) {
    final cart = Cart()
      ..add(productId: id, name: name, unitPrice: price)
      ..setQty(id, qty * 1000);
    return sales.payCash(till, cart, seriesPrefix: 'R01', received: price * qty);
  }

  test('acheté 100, vendu 120, 50 unités : marge 1 000 F ; sans prix d’achat : non calculable', () async {
    await sell(biscuit, 'Biscuit', 120, 50);
    await sell(sel, 'Sel', 300, 3);
    final m = await ReportQueries(db).margin(shopId, week);
    expect(m.revenue, 6900);
    expect(m.margin, 1000);
    expect(m.rows.first.name, 'Biscuit');
    expect(m.rows.first.margin, 1000);
    expect(m.rows.last.margin, isNull);
    expect(m.hasUncomputable, isTrue);
  });

  test('marge sur le dernier prix d’achat ; ventes annulées exclues ; top par quantité ou par chiffre', () async {
    await sell(biscuit, 'Biscuit', 120, 50);
    final cancelled = await sell(sel, 'Sel', 300, 40);
    await sell(sel, 'Sel', 300, 10);
    await db.exec('UPDATE products SET last_purchase_price = 110 WHERE id = ?', [biscuit]);
    await CancelSaleService(db, events).cancel(till, cancelled.saleId, reason: 'Erreur', by: const Authorizer(owner, 'Awa', 'owner'));

    final q = ReportQueries(db);
    expect((await q.margin(shopId, week)).rows.firstWhere((r) => r.name == 'Biscuit').margin, 500, reason: '(120 − 110) × 50');
    final byQty = await q.top(shopId, week);
    expect([for (final r in byQty) '${r.name}:${r.qtyMilli ~/ 1000}'], ['Biscuit:50', 'Sel:10']);
    final byRevenue = await q.top(shopId, week, byRevenue: true);
    expect([for (final r in byRevenue) '${r.name}:${r.revenue}'], ['Biscuit:6000', 'Sel:3000']);
  });

  test('périodes : jour, semaine, mois ; fin avant début refusée ; hors période exclu', () async {
    final d = DateTime(2026, 12, 24); // jeudi
    expect(ReportRange.of(ReportPeriod.week, d).start, DateTime(2026, 12, 21));
    expect(ReportRange.of(ReportPeriod.month, d).start, DateTime(2026, 12));
    expect(ReportRange.of(ReportPeriod.day, d).label, 'Jour du 24/12/2026');
    expect(() => ReportRange(ReportPeriod.custom, d, d.subtract(const Duration(days: 1))), throwsA(isA<ReportError>()));

    await sell(biscuit, 'Biscuit', 120, 5);
    final past = ReportRange(ReportPeriod.custom, DateTime(2024, 1, 1), DateTime(2024, 1, 31));
    expect((await ReportQueries(db).margin(shopId, past)).revenue, 0);
  });

  test('PDF : produit hors ligne avec en-tête et période', () async {
    await sell(biscuit, 'Biscuit', 120, 50);
    final q = ReportQueries(db);
    final bytes = await reportPdf(
      shopName: 'Épicerie Test', niu: 'M0123', range: week, margin: await q.margin(shopId, week), top: await q.top(shopId, week), editedAt: DateTime(2026, 12, 24, 10),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  test('stock : valeur au dernier prix d’achat et stock bas', () async {
    await sell(biscuit, 'Biscuit', 120, 198);
    final rows = await ReportQueries(db).stock(shopId);
    final b = rows.firstWhere((r) => r.name == 'Biscuit');
    expect(b.value, 200);
    expect(b.low, isTrue);
    expect(rows.first.name, 'Biscuit', reason: 'le plus bas en premier');
  });
}
