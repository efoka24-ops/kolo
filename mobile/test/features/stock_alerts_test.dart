import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/notify/local_notifier.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/catalog/stock_alerts.dart';
import 'package:kolo/features/catalog/stock_service.dart';

const shopId = 'a0000000-0000-4000-8000-000000000109';
const actor = Actor(deviceId: 'd0000000-0000-4000-8000-000000000109', shopId: shopId, userId: 'b0000000-0000-4000-8000-000000000109');

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late KoloDatabase db;
  late CatalogService catalog;
  late StockService stock;
  late MemoryNotifier notifier;
  late StockAlerts alerts;

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    final events = EventStore(db);
    catalog = CatalogService(db, events);
    stock = StockService(db, events);
    notifier = MemoryNotifier();
    alerts = StockAlerts(db, notifier);
  });
  tearDown(() => db.close());

  test('une notification au passage sous le seuil, pas à chaque vente, et de nouveau après réassort', () async {
    final riz = await catalog.createProduct(actor, name: 'Riz', salePrice: 1200, initialStock: '8', alertThreshold: '5');
    expect(await alerts.check(shopId), 0);
    expect(notifier.shown, isEmpty);

    await stock.adjust(actor, riz, StockMove.exit, quantity: '3', reason: 'Casse');
    expect(await alerts.check(shopId), 1);
    expect(notifier.shown.single, (NoticeIds.lowStock, 'Stock bas', 'Riz : il en reste 5.'));

    await stock.adjust(actor, riz, StockMove.exit, quantity: '1', reason: 'Casse');
    expect(await alerts.check(shopId), 1, reason: 'toujours sous le seuil');
    expect(notifier.shown, hasLength(1), reason: 'déjà prévenu');

    await stock.adjust(actor, riz, StockMove.reception, quantity: '10', reason: 'Réception fournisseur');
    expect(await alerts.check(shopId), 0);
    await stock.adjust(actor, riz, StockMove.inventory, quantity: '0', reason: StockService.inventoryReason);
    expect(await alerts.check(shopId), 1);
    expect(notifier.shown.last.$3, 'Riz : plus de stock.');
  });

  test('plusieurs produits à la fois, quantités au poids, produits désactivés ignorés', () async {
    final sucre = await catalog.createProduct(actor, name: 'Sucre', salePrice: 900, unit: 'kg', initialStock: '2', alertThreshold: '1');
    await catalog.createProduct(actor, name: 'Huile', salePrice: 1500, initialStock: '2', alertThreshold: '5');
    await catalog.createProduct(actor, name: 'Savon', salePrice: 300, initialStock: '0');
    final vieux = await catalog.createProduct(actor, name: 'Vieux', salePrice: 100, initialStock: '0');
    await db.exec('UPDATE products SET active = 0 WHERE id = ?', [vieux]);

    expect(await alerts.check(shopId), 2);
    expect(notifier.shown.single.$2, 'Stock bas : 2 produits');
    expect(notifier.shown.single.$3, 'Huile, Savon.');

    await stock.adjust(actor, sucre, StockMove.exit, quantity: '1,5', reason: 'Casse');
    expect(await alerts.check(shopId), 3);
    expect(notifier.shown.last.$3, 'Sucre : il en reste 0,5.');
  });

  test('le badge suit le nombre de produits sous le seuil', () async {
    final vault = MemoryTokenVault()..value = 'jeton';
    await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [actor.deviceId]);
    await SessionStore(db, vault, () => 'x').save(const SessionData(
        deviceId: 'd0000000-0000-4000-8000-000000000109', token: 'jeton', userId: 'b0000000-0000-4000-8000-000000000109', userName: 'Awa',
        shopId: shopId, shopName: 'Boutique', role: 'owner', seriesPrefix: 'C01'));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      tokenVaultProvider.overrideWithValue(vault),
      localNotifierProvider.overrideWithValue(notifier),
    ]);
    addTearDown(c.dispose);
    await c.read(sessionProvider.future);
    expect(await c.read(lowStockProvider.future), 0);
    await catalog.createProduct(actor, name: 'Lait', salePrice: 500, initialStock: '1');
    c.read(dataVersionProvider.notifier).bump();
    expect(await c.read(lowStockProvider.future), 1);
    expect(notifier.shown, hasLength(1));
  });
}
