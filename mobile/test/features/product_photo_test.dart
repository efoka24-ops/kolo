import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/features/catalog/product_photos.dart';

Map<String, dynamic> _product(String name) => {
      'entity': 'product', 'id': 'p1', 'op': 'upsert',
      'data': <String, dynamic>{
        'id': 'p1', 'shop_id': 's1', 'name': name, 'sale_price': 400, 'unit': 'piece', 'alert_threshold': '5.000',
        'stock_qty': '3.000', 'active': 1, 'updated_at': '2026-12-24T10:00:00.000Z',
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('kolo_photo'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('la photo est rangée sur le téléphone, survit à la synchro et peut être retirée', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    await ChangeApplier(db)(_product('Coca 33cl'));
    final shot = File('${tmp.path}/camera.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    final photos = ProductPhotos(db, capture: () async => shot.path, folder: () async => tmp);

    final taken = await photos.take();
    final path = await photos.attach('p1', taken!);
    expect(path, endsWith('product_photos/p1.jpg'));
    expect(File(path).existsSync(), isTrue);
    expect(photoFile(await db.scalar('SELECT photo_path FROM products')), isNotNull);

    // Le serveur renvoie le produit (sans photo) : la photo locale reste.
    await ChangeApplier(db)(_product('Coca 33 cl'));
    expect(await db.scalar('SELECT name FROM products'), 'Coca 33 cl');
    expect(await db.scalar('SELECT photo_path FROM products'), path);

    await photos.remove('p1');
    expect(await db.scalar('SELECT photo_path FROM products'), isNull);
    expect(File(path).existsSync(), isFalse);
    expect(photoFile(null), isNull);
    expect(photoFile('${tmp.path}/absente.jpg'), isNull, reason: 'photo effacée par une réinstallation');
    await db.close();
  });

  test('annuler l’appareil photo ne change rien', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    final photos = ProductPhotos(db, capture: () async => null, folder: () async => tmp);
    expect(await photos.take(), isNull);
    await db.close();
  });
}
