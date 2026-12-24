import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/features/catalog/catalog_service.dart';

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
}
