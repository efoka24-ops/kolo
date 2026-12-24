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
import 'package:kolo/core/money/fcfa.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/customers/customer_service.dart';
import 'package:kolo/features/customers/customers_screen.dart';
import 'package:kolo/features/customers/debtors_screen.dart';
import 'package:kolo/features/customers/loyalty_service.dart';
import 'package:kolo/features/customers/repayment_service.dart';
import 'package:kolo/features/sale/cancel_sale_service.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/sale_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000117';
const owner = 'b0000000-0000-4000-8000-000000000117';
const defaultCustomer = 'c0000000-0000-4000-8000-000000000117';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000117', shopId: shopId, userId: owner);

/// Écrit les montants comme Fcfa.format (espaces insécables) : « 20 000 F ».
String fr(String s) {
  final ref = Fcfa.format(1000);
  return s.replaceAllMapped(RegExp(r'(\d) (\d{3})'), (m) => '${m[1]}${ref[1]}${m[2]}').replaceAllMapped(RegExp(r'(\d) F'), (m) => '${m[1]}${ref[5]}F');
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late KoloDatabase db;
  late EventStore events;
  late CustomerService customers;
  late RepaymentService repayments;
  late SaleService sales;
  late CashSessionService cash;
  late String riz;
  late Actor till;

  setUp(() async {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    customers = CustomerService(db, events);
    repayments = RepaymentService(db, events);
    sales = SaleService(db, events);
    cash = CashSessionService(db, events);
    await db.insertRow('customers', {
      'id': defaultCustomer, 'shop_id': shopId, 'name': 'Client divers', 'credit_limit': 0, 'balance': 0, 'points': 0, 'is_default': 1, 'updated_at': 'x',
    });
    riz = await CatalogService(db, events).createProduct(actor, name: 'Riz', salePrice: 1000, initialStock: '500');
    till = actor.withSession(await cash.open(actor, 5000));
  });
  tearDown(() => db.close());

  Cart cartOf(int thousands, String? customer) => Cart()
    ..add(productId: riz, name: 'Riz', unitPrice: 1000)
    ..setQty(riz, thousands * 1000)
    ..customerId = customer;

  Future<SaleReceipt> onCredit(int thousands, String customer) =>
      sales.validate(till, cartOf(thousands, customer), seriesPrefix: 'C01', payments: [PaymentInput('credit', thousands * 1000)]);

  Future<Map<String, Object?>> row(String id) async => (await customers.get(id))!;

  Future<List<String>> sent(String type) async =>
      [for (final r in await db.rows('SELECT payload FROM local_events WHERE type = ? ORDER BY device_seq', [type])) r['payload'] as String];

  group('US13 — fiches et vente à crédit', () {
    test('plafond 50 000, encours 30 000 : 15 000 acceptés, 25 000 refusés avec le disponible', () async {
      final awa = await customers.upsert(actor, name: ' Awa ', msisdn: '690 00 00 99');
      expect((await row(awa))['msisdn'], '+237690000099');
      await customers.setLimit(actor, awa, limit: 50000, isManager: true);
      await onCredit(30, awa);
      expect((await row(awa))['balance'], 30000);

      final ok = await onCredit(15, awa);
      expect(ok.credit, 15000);
      expect((await row(awa))['balance'], 45000);
      // Il reste 5 000 : 25 000 de plus sont refusés, rien n'est écrit.
      final before = await events.pendingCount();
      await expectLater(onCredit(25, awa), throwsA(isA<SaleError>().having((e) => e.message, 'message', fr('Plafond de crédit dépassé : disponible 5 000 F.'))));
      expect(await events.pendingCount(), before);
      expect(CustomerService.creditRefusal(await row(awa), 25000), fr('Plafond de crédit dépassé : disponible 5 000 F.'));
      expect(CustomerService.creditRefusal({'credit_limit': 50000, 'balance': 30000, 'is_default': 0}, 25000), fr('Plafond de crédit dépassé : disponible 20 000 F.'));
    });

    test('client divers, plafond réservé au gérant, changements de plafond tracés', () async {
      await expectLater(onCredit(1, defaultCustomer), throwsA(isA<SaleError>().having((e) => e.message, 'm', 'Choisis un client nommé pour une vente à crédit.')));
      await expectLater(customers.setLimit(actor, defaultCustomer, limit: 1000, isManager: true), throwsA(isA<CustomerError>()));
      final bob = await customers.upsert(actor, name: 'Bob');
      await expectLater(customers.setLimit(actor, bob, limit: 1000, isManager: false), throwsA(isA<CustomerError>()));
      await expectLater(onCredit(1, bob), throwsA(isA<SaleError>().having((e) => e.message, 'm', fr('Plafond de crédit atteint : disponible 0 F.'))));
      await customers.setLimit(actor, bob, limit: 20000, isManager: true);
      await customers.setLimit(actor, bob, limit: 10000, isManager: true);
      await customers.setLimit(actor, bob, limit: 10000, isManager: true); // inchangé : rien ne part
      expect([for (final p in await sent('customer.credit_limit_set')) (jsonDecode(p) as Map<String, Object?>)['limit']], [20000, 10000]);
      final trace = await db.rows('SELECT old_limit, new_limit, user_id FROM customer_limit_changes ORDER BY rowid');
      expect(trace, [
        {'old_limit': 0, 'new_limit': 20000, 'user_id': owner},
        {'old_limit': 20000, 'new_limit': 10000, 'user_id': owner},
      ]);
      await expectLater(customers.upsert(actor, name: 'Carl', msisdn: '12345'), throwsA(isA<CustomerError>()));
      await expectLater(customers.upsert(actor, name: '  '), throwsA(isA<CustomerError>()));
    });
  });

  group('US14 — remboursement et relances', () {
    test('encours 45 000, remboursement espèces 20 000 : encours 25 000, reçu, entrée en caisse', () async {
      final awa = await customers.upsert(actor, name: 'Awa', msisdn: '690000099');
      await customers.setLimit(actor, awa, limit: 50000, isManager: true);
      await onCredit(45, awa);

      await expectLater(repayments.repay(till, awa, amount: 50000), throwsA(isA<CustomerError>().having((e) => e.message, 'm', fr('Le remboursement dépasse l’encours (45 000 F).'))));
      await expectLater(repayments.repay(actor, awa, amount: 1000), throwsA(isA<CustomerError>()), reason: 'caisse fermée');
      final id = await repayments.repay(till, awa, amount: 20000);
      expect((await row(awa))['balance'], 25000);
      final f = await cash.figures(till.sessionId!);
      expect([f.deposits, f.creditRepaidCash, f.creditSales, f.theoretical], [0, 20000, 45000, 25000]);
      expect(jsonDecode((await sent('credit.repaid')).single),
          {'repayment_id': id, 'customer_id': awa, 'method': 'cash', 'amount': 20000, 'session_id': till.sessionId});
      final text = await repayments.receipt(id, shopName: 'Boutique Awa');
      expect(text, contains(fr('Montant reçu : 20 000 F (espèces)')));
      expect(text, contains(fr('Reste à payer : 25 000 F')));
      expect(RepaymentService.reminder('Awa', 25000, 'Boutique Awa'),
          fr('Bonjour Awa, vous avez un encours de 25 000 F chez Boutique Awa. Pouvez-vous passer rembourser ? Merci.'));
    });

    test('clients à relancer triés par encours décroissant', () async {
      for (final (name, debt) in [('Awa', 5), ('Bob', 25), ('Carl', 12), ('Dina', 0)]) {
        final id = await customers.upsert(actor, name: name);
        await customers.setLimit(actor, id, limit: 100000, isManager: true);
        if (debt > 0) await onCredit(debt, id);
      }
      expect([for (final c in await customers.debtors(shopId)) [c['name'], c['balance']]], [['Bob', 25000], ['Carl', 12000], ['Awa', 5000]]);
    });
  });

  group('US15 — fidélité', () {
    test('vente de 4 000 : +40 points ; 100 points donnent 500 F de remise ; annulation restituée', () async {
      final awa = await customers.upsert(actor, name: 'Awa');
      final first = await sales.payCash(till, cartOf(4, awa), seriesPrefix: 'C01', received: 4000);
      expect((await row(awa))['points'], 40);
      await sales.payCash(till, cartOf(3, defaultCustomer), seriesPrefix: 'C01', received: 3000);
      expect((await row(defaultCustomer))['points'], 0, reason: 'pas de points pour le client divers');
      await sales.payCash(till, cartOf(7, awa), seriesPrefix: 'C01', received: 7000);
      expect((await row(awa))['points'], 110);

      expect(LoyaltyService.redeemable(110, const LoyaltySettings()), 1);
      final cart = cartOf(2, awa);
      expect(cart.setRedeem(1, 500), isTrue);
      expect(cart.total, 1500);
      final r = await sales.payCash(till, cart, seriesPrefix: 'C01', received: 2000);
      expect(r.change, 500);
      expect((await row(awa))['points'], 110 - 100 + 15);
      expect(jsonDecode((await sent('loyalty.redeemed')).single), containsPair('points', 100));
      expect(jsonDecode((await sent('sale.validated')).last), containsPair('discount_total', 500));

      // Pas assez de points : la vente n'est pas validée.
      final again = cartOf(2, awa)..setRedeem(1, 500);
      await expectLater(sales.payCash(till, again, seriesPrefix: 'C01', received: 2000), throwsA(isA<SaleError>()));

      // Annuler la vente avec remise rend les 100 points et reprend les 15 gagnés ; la première reprend 40.
      final cancel = CancelSaleService(db, events);
      const by = Authorizer(owner, 'Awa', 'owner');
      await cancel.cancel(till, r.saleId, reason: 'Erreur', by: by);
      expect((await row(awa))['points'], 110);
      await cancel.cancel(till, first.saleId, reason: 'Erreur', by: by);
      expect((await row(awa))['points'], 70);
    });

    test('barème du commerce', () async {
      final svc = LoyaltyService(db, events);
      await svc.saveSettings(actor, const LoyaltySettings(fcfaPerPoint: 200, redeemPoints: 50, redeemValue: 250));
      final awa = await customers.upsert(actor, name: 'Awa');
      await sales.payCash(till, cartOf(3, awa), seriesPrefix: 'C01', received: 3000);
      expect((await row(awa))['points'], 15, reason: '3 000 / 200, arrondi à l’inférieur');
      await expectLater(svc.saveSettings(actor, const LoyaltySettings(fcfaPerPoint: 0)), throwsA(isA<LoyaltyError>()));
    });
  });

  testWidgets('écrans : liste des clients et clients à relancer', (tester) async {
    final vault = MemoryTokenVault()..value = 'jeton';
    await tester.runAsync(() async {
      for (final (name, debt) in [('Awa', 5), ('Bob', 25)]) {
        final id = await customers.upsert(actor, name: name, msisdn: name == 'Bob' ? '670000001' : null);
        await customers.setLimit(actor, id, limit: 30000, isManager: true);
        await onCredit(debt, id);
      }
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [actor.deviceId]);
      await SessionStore(db, vault, () => 'x').save(const SessionData(
          deviceId: 'd0000000-0000-4000-8000-000000000117', token: 'jeton', userId: owner, userName: 'Awa',
          shopId: shopId, shopName: 'Boutique', role: 'owner', seriesPrefix: 'C01'));
    });
    Future<void> show(Widget w) async {
      await tester.pumpWidget(ProviderScope(overrides: [databaseProvider.overrideWithValue(db), tokenVaultProvider.overrideWithValue(vault)], child: MaterialApp(theme: KoloTheme.light(), home: w)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    await show(const CustomersScreen());
    expect(find.text('Awa'), findsOneWidget);
    expect(find.text(fr('25 000 F')), findsOneWidget);
    expect(find.text('Client divers'), findsNothing);

    await show(const DebtorsScreen());
    expect(find.text(fr('30 000 F')), findsOneWidget, reason: 'encours total');
    expect(find.text('Relancer sur WhatsApp'), findsOneWidget, reason: 'Bob a un numéro');
    expect(find.text('Sans numéro'), findsOneWidget, reason: 'Awa n’en a pas');
    final names = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).where((d) => d == 'Awa' || d == 'Bob').toList();
    expect(names, ['Bob', 'Awa']);
    await tester.pumpWidget(const SizedBox());
  });
}
