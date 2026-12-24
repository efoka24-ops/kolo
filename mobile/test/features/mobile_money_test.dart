import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/theme.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/features/cash_session/cash_session_service.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/customers/customer_service.dart';
import 'package:kolo/features/sale/cart.dart';
import 'package:kolo/features/sale/mixed_payment_screen.dart';
import 'package:kolo/features/sale/mobile_money.dart';
import 'package:kolo/features/sale/mobile_money_screen.dart';
import 'package:kolo/features/sale/receipt.dart';
import 'package:kolo/features/sale/sale_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000129';
const owner = 'b0000000-0000-4000-8000-000000000129';
const defaultCustomer = 'c0000000-0000-4000-8000-000000000129';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000129', shopId: shopId, userId: owner);

/// Passerelle simulée : rend les statuts prévus l'un après l'autre (le dernier se répète).
class FakeClient implements MobileMoneyClient {
  FakeClient(this.script);
  final List<String> script;
  final requests = <Map<String, Object?>>[];
  var polls = 0;

  MobileMoneyStatus _at(String id, int i) {
    final s = script[i.clamp(0, script.length - 1)];
    return MobileMoneyStatus(id, s, operatorRef: s == 'confirmed' ? 'SGK-0001' : null, message: s == 'failed' ? 'solde insuffisant' : null);
  }

  @override
  Future<MobileMoneyStatus> request({required String paymentId, required String saleId, required String msisdn, required int amount}) async {
    requests.add({'payment_id': paymentId, 'sale_id': saleId, 'msisdn': msisdn, 'amount': amount});
    return _at(paymentId, 0);
  }

  @override
  Future<MobileMoneyStatus> status(String paymentId) async => _at(paymentId, ++polls);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('US16 — demande et suivi TRU GROUP Money', () {
    test('numéro normalisé, attente puis confirmation avec la référence de l’opérateur', () async {
      final client = FakeClient(['pending', 'pending', 'confirmed']);
      final seen = <String>[];
      final s = await MobileMoneyFlow(client, interval: Duration.zero)
          .run(paymentId: 'p1', saleId: 's1', msisdn: '6 70 00 00 05', amount: 2500, onUpdate: (s) => seen.add(s.status));
      expect(client.requests.single, {'payment_id': 'p1', 'sale_id': 's1', 'msisdn': '+237670000005', 'amount': 2500});
      expect(seen, ['pending', 'pending', 'confirmed']);
      expect(s.status, 'confirmed');
      expect(MobileMoneyFlow.label(s), contains('SGK-0001'));
    });

    test('numéro mal formé : rien n’est envoyé', () async {
      final client = FakeClient(['pending']);
      await expectLater(MobileMoneyFlow(client).run(paymentId: 'p', saleId: 's', msisdn: '12345', amount: 100), throwsA(isA<MobileMoneyError>()));
      expect(client.requests, isEmpty);
    });

    test('refus et absence de réponse : message clair, relance ou espèces', () async {
      final refused = await MobileMoneyFlow(FakeClient(['pending', 'failed']), interval: Duration.zero)
          .run(paymentId: 'p', saleId: 's', msisdn: '670000001', amount: 100);
      expect(MobileMoneyFlow.label(refused), allOf(contains('refusé'), contains('solde insuffisant'), contains('espèces')));
      final silent = await MobileMoneyFlow(FakeClient(['pending']), interval: Duration.zero, timeout: Duration.zero)
          .run(paymentId: 'p', saleId: 's', msisdn: '670000001', amount: 100);
      expect(silent.status, 'pending', reason: 'le délai passé, l’écran affiche l’expiration');
      expect(MobileMoneyFlow.label(const MobileMoneyStatus('p', 'expired')), contains('Relance'));
      expect(mobileMoneyErrorText(ApiError(503, 'mobile_money_unavailable', 'x')), contains('indisponible'));
      expect(mobileMoneyErrorText(ApiError(0, 'network', 'x')), contains('Pas de réseau'));
    });
  });

  group('ventes payées en mobile money et paiement mixte', () {
    late KoloDatabase db;
    late EventStore events;
    late SaleService sales;
    late CashSessionService cash;
    late CustomerService customers;
    late String riz;
    late Actor till;

    setUp(() async {
      db = KoloDatabase(NativeDatabase.memory());
      events = EventStore(db);
      sales = SaleService(db, events);
      cash = CashSessionService(db, events);
      customers = CustomerService(db, events);
      await db.insertRow('customers', {
        'id': defaultCustomer, 'shop_id': shopId, 'name': 'Client divers', 'credit_limit': 0, 'balance': 0, 'points': 0, 'is_default': 1, 'updated_at': 'x',
      });
      riz = await CatalogService(db, events).createProduct(actor, name: 'Riz', salePrice: 1000, initialStock: '500');
      till = actor.withSession(await cash.open(actor, 5000));
    });
    tearDown(() => db.close());

    Cart cartOf(int thousands, [String? customer]) => Cart()
      ..add(productId: riz, name: 'Riz', unitPrice: 1000)
      ..setQty(riz, thousands * 1000)
      ..customerId = customer ?? defaultCustomer;

    test('vente validée seulement après confirmation, avec l’identifiant de la demande ; hors théorique espèces', () async {
      await expectLater(
        sales.validate(till, cartOf(3), seriesPrefix: 'M01', payments: [const PaymentInput('mobile_money', 3000, id: 'e0000000-0000-4000-8000-000000000001')]),
        throwsA(isA<SaleError>().having((e) => e.message, 'message', contains('pas encore confirmée'))),
      );
      expect(await db.scalar('SELECT COUNT(*) FROM sales'), 0, reason: 'rien d’enregistré tant que l’argent n’est pas reçu');

      const saleId = 'f0000000-0000-4000-8000-000000000001';
      const payId = 'e0000000-0000-4000-8000-000000000002';
      final r = await sales.validate(till, cartOf(3), seriesPrefix: 'M01', saleId: saleId, payments: [
        const PaymentInput('mobile_money', 3000, id: payId, operatorRef: 'SGK-0001', status: 'confirmed'),
      ]);
      expect(r.saleId, saleId);
      final pay = (await db.rows('SELECT * FROM payments WHERE sale_id = ?', [saleId])).single;
      expect(pay, containsPair('id', payId));
      expect(pay['status'], 'confirmed');
      final payload = jsonDecode((await db.scalar("SELECT payload FROM local_events WHERE type = 'sale.validated'")) as String) as Map;
      expect((payload['payments'] as List).single, containsPair('payment_id', payId));
      expect(await receiptText(db, saleId, shopName: 'Boutique', cashier: 'Awa'), contains('TRU GROUP Money : '));
      expect(await receiptText(db, saleId, shopName: 'Boutique', cashier: 'Awa'), contains('(réf. SGK-0001)'));

      final f = await cash.figures(till.sessionId!);
      expect(f.mobileMoneySales, 3000);
      expect(f.cashSales, 0);
      expect(f.theoretical, 5000, reason: 'le mobile money ne va pas dans le tiroir');
    });

    test('retour opérateur reçu par la synchro : la ligne de paiement suit', () async {
      const saleId = 'f0000000-0000-4000-8000-000000000003';
      const payId = 'e0000000-0000-4000-8000-000000000003';
      await sales.validate(till, cartOf(1), seriesPrefix: 'M01', saleId: saleId, payments: [
        const PaymentInput('mobile_money', 1000, id: payId, status: 'confirmed'),
      ]);
      await ChangeApplier(db)({
        'entity': 'payment', 'id': payId,
        'data': {'payment_id': payId, 'status': 'refunded', 'operator_ref': 'SGK-9', 'sale_id': saleId, 'amount': 1000},
      });
      final pay = await db.row('SELECT status, operator_ref FROM payments WHERE id = ?', [payId]);
      expect(pay, {'status': 'refunded', 'operator_ref': 'SGK-9'});
    });

    test('répartition : total exact, mobile money ouvert, plafond de crédit', () async {
      expect(const MixedSplit(cash: 1000, mobileMoney: 1000).problem(3000), contains('Il manque'));
      expect(const MixedSplit(cash: 4000).problem(3000), contains('Trop réparti'));
      expect(const MixedSplit(cash: 1000, mobileMoney: 2000).problem(3000, mobileMoneyOpen: false), contains('pas disponible'));
      expect(const MixedSplit(cash: 1000, credit: 2000).problem(3000, customer: {'is_default': 1, 'balance': 0, 'credit_limit': 0}), isNotNull);
      expect(const MixedSplit(cash: 1000, mobileMoney: 2000).problem(3000), isNull);
      final lines = const MixedSplit(cash: 1000, mobileMoney: 2000).payments(confirmed: const MobileMoneyStatus('p9', 'confirmed', operatorRef: 'R'));
      expect([for (final p in lines) '${p.method}:${p.amount}:${p.id}'], ['cash:1000:null', 'mobile_money:2000:p9']);
    });

    test('espèces + crédit : seule la part crédit augmente l’encours ; une ligne par mode au ticket', () async {
      final awa = await customers.upsert(actor, name: 'Awa', msisdn: '690000129');
      await customers.setLimit(actor, awa, limit: 10000, isManager: true);
      const split = MixedSplit(cash: 2000, credit: 3000);
      expect(split.problem(5000, customer: await customers.get(awa)), isNull);
      final r = await sales.validate(till, cartOf(5, awa), seriesPrefix: 'M01', payments: split.payments(), received: 2000);
      expect((await customers.get(awa))!['balance'], 3000);
      expect(r.credit, 3000);
      final f = await cash.figures(till.sessionId!);
      expect(f.cashSales, 2000);
      expect(f.creditSales, 3000);
      final ticket = await receiptText(db, r.saleId, shopName: 'Boutique', cashier: 'Awa');
      expect(ticket, allOf(contains('Espèces : '), contains('Crédit : ')));
    });
  });

  testWidgets('écran : refus de l’opérateur, puis bascule vers les espèces', (tester) async {
    final client = FakeClient(['pending', 'failed']);
    var cash = false;
    MobileMoneyStatus? confirmed;
    await tester.pumpWidget(ProviderScope(
      overrides: [mobileMoneyFlowProvider.overrideWithValue(MobileMoneyFlow(client, interval: Duration.zero))],
      child: MaterialApp(theme: KoloTheme.light(),
        home: Scaffold(
          body: MobileMoneyPanel(amount: 2500, saleId: 's1', onConfirmed: (s) => confirmed = s, onCash: () => cash = true),
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), '670000001');
    await tester.tap(find.textContaining('Demander'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paiement refusé'), findsOneWidget);
    expect(find.text('Relancer la demande'), findsOneWidget);
    await tester.tap(find.text('Encaisser en espèces'));
    expect(cash, isTrue);
    expect(confirmed, isNull);
  });

  testWidgets('écran : confirmation transmise une seule fois', (tester) async {
    final client = FakeClient(['pending', 'confirmed']);
    final got = <MobileMoneyStatus>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [mobileMoneyFlowProvider.overrideWithValue(MobileMoneyFlow(client, interval: Duration.zero))],
      child: MaterialApp(theme: KoloTheme.light(), home: Scaffold(body: MobileMoneyPanel(amount: 2500, saleId: 's1', onConfirmed: got.add))),
    ));
    await tester.enterText(find.byType(TextField), '670000005');
    await tester.tap(find.textContaining('Demander'));
    await tester.pumpAndSettle();
    expect(got.single.operatorRef, 'SGK-0001');
    expect(find.textContaining('Paiement reçu'), findsOneWidget);
    expect(find.textContaining('Demander'), findsNothing);
  });
}
