import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/sync/change_applier.dart';

void main() {
  test('applique les lignes serveur (formats MySQL/SQLite) aux tables locales', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    final apply = ChangeApplier(db);
    // Forme exacte d'un snapshot serveur (ChangeLog::snapshot) : nombres parfois en texte.
    await apply({'entity': 'product', 'id': 'p1', 'op': 'upsert', 'data': {
      'id': 'p1', 'shop_id': 's1', 'category_id': null, 'name': 'Coca 33cl', 'sale_price': '400', 'last_purchase_price': null,
      'unit': 'piece', 'pack_size': null, 'barcode': '5449000000996', 'alert_threshold': '5.000', 'expiry_date': null,
      'photo_path': null, 'stock_qty': '-1.500', 'active': '1', 'updated_at': '2026-12-10T10:00:00.000Z',
    }});
    await apply({'entity': 'customer', 'id': 'c1', 'op': 'upsert', 'data': {
      'id': 'c1', 'shop_id': 's1', 'name': 'Client divers', 'msisdn': null, 'credit_limit': 0, 'balance': 0, 'points': 0, 'is_default': 1, 'updated_at': 'x',
    }});
    await apply({'entity': 'sale', 'id': 'x', 'op': 'upsert', 'data': <String, dynamic>{}});
    final p = await db.row('SELECT * FROM products');
    expect(p!['stock_milli'], -1500);
    expect(p['sale_price'], 400);
    expect(p['active'], 1);
    expect((await db.row('SELECT is_default FROM customers'))!['is_default'], 1);
    await db.close();
  });
}
