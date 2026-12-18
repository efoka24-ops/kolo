import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/catalog/stock_service.dart';
import 'package:kolo/features/dashboard/alert_service.dart';

/// Survente constatée par le serveur, régularisée en un geste (US8, T096).
void main() {
  late KoloDatabase db;
  late EventStore events;
  late AlertService alerts;
  const awa = Actor(deviceId: 'dev', shopId: 'shop', userId: 'awa');

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    alerts = AlertService(db, events, StockService(db, events));
  });
  tearDown(() => db.close());

  Future<void> receive(Map<String, Object?> alert) =>
      ChangeApplier(db)({'entity': 'alert', 'data': {'shop_id': 'shop', 'status': 'open', 'raised_at': '2026-12-18T08:00:00Z', ...alert}});

  test('régulariser : réception du manque, alerte close, événements envoyés', () async {
    final p = await CatalogService(db, events).createProduct(awa, name: 'Coca', salePrice: 400);
    await db.exec('UPDATE products SET stock_milli = -2000 WHERE id = ?', [p]);
    await receive({'id': 'a1', 'type': 'oversell', 'subject_ref': p, 'recipient_role': 'manager',
      'message': 'Produit Coca en rupture de stock observée, 2 unités vendues hors stock (Bob). À régulariser.'});

    final list = await alerts.open('shop', 'manager');
    expect(list.single['product_name'], 'Coca');
    expect(AlertService.missing(list.single), 2000);
    expect(await alerts.open('shop', 'cashier'), isEmpty);

    await alerts.regularize(awa, list.single);
    expect(await db.scalar('SELECT stock_milli FROM products WHERE id = ?', [p]), 0);
    expect(await db.scalar("SELECT reason FROM stock_movements WHERE type = 'in'"), 'Réception fournisseur');
    expect(await alerts.open('shop', 'owner'), isEmpty);
    expect((await db.rows('SELECT type FROM local_events ORDER BY device_seq')).map((e) => e['type']).skip(1), ['stock.adjusted', 'alert.closed']);
  });

  test('alerte réservée au propriétaire, et clôture simple', () async {
    await receive({'id': 'a2', 'type': 'pin_failures', 'recipient_role': 'owner', 'message': '10 codes PIN erronés.'});
    expect(await alerts.open('shop', 'manager'), isEmpty);
    final mine = await alerts.open('shop', 'owner');
    expect(AlertService.missing(mine.single), 0);
    await alerts.close(awa, 'a2');
    expect(await alerts.open('shop', 'owner'), isEmpty);
  });
}
