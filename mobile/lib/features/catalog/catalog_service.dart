import '../../core/db/database.dart';
import '../../core/events/event_store.dart';
import '../../core/money/fcfa.dart';

class CatalogError implements Exception {
  CatalogError(this.field, this.message);
  final String field;
  final String message;
  @override
  String toString() => message;
}

/// Catalogue (US2, FR-010 à FR-014) : chaque écriture passe par un événement.
class CatalogService {
  CatalogService(this.db, this.events);
  final KoloDatabase db;
  final EventStore events;

  static const units = ['piece', 'kg', 'l', 'pack'];

  Future<String> upsertCategory(Actor actor, {String? id, required String name, required String color, bool isFood = false}) async {
    final categoryId = id ?? events.newId();
    final clean = name.trim();
    if (clean.isEmpty) throw CatalogError('name', 'Donne un nom à la catégorie.');
    final payload = {'category_id': categoryId, 'name': clean, 'color': color.toUpperCase(), 'is_food': isFood};
    await events.record(actor, 'category.upserted', payload, apply: () => db.upsertRow('categories', {
          'id': categoryId, 'shop_id': actor.shopId, 'name': clean, 'color': color.toUpperCase(), 'is_food': isFood ? 1 : 0, 'updated_at': events.now(),
        }));
    return categoryId;
  }

  Future<String> createProduct(
    Actor actor, {
    required String name,
    required int salePrice,
    String? categoryId,
    int? purchasePrice,
    String unit = 'piece',
    int? packSize,
    String? barcode,
    String initialStock = '0',
    String alertThreshold = '5',
    String? expiryDate,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw CatalogError('name', 'Le nom est obligatoire.');
    if (salePrice <= 0) throw CatalogError('sale_price', 'Le prix de vente doit être supérieur à 0.');
    if (!units.contains(unit)) throw CatalogError('unit', 'Unité inconnue.');
    final code = barcode?.trim().isEmpty ?? true ? null : barcode!.trim();
    if (code != null) {
      final taken = await db.row('SELECT name FROM products WHERE shop_id = ? AND barcode = ? AND active = 1', [actor.shopId, code]);
      if (taken != null) throw CatalogError('barcode', 'Ce code-barres est déjà utilisé par « ${taken['name']} ».');
    }
    final stock = _qty(initialStock, 'initial_stock');
    if (stock < 0) throw CatalogError('initial_stock', 'Le stock initial ne peut pas être négatif.');
    final threshold = _qty(alertThreshold, 'alert_threshold');
    final id = events.newId();
    final now = events.now();
    final payload = <String, Object?>{
      'product_id': id,
      'name': clean,
      'sale_price': salePrice,
      'category_id': categoryId,
      'last_purchase_price': purchasePrice,
      'unit': unit,
      'pack_size': packSize,
      'barcode': code,
      'alert_threshold': Qty.fromMilli(threshold),
      'expiry_date': expiryDate,
      'initial_stock': Qty.fromMilli(stock),
    };
    await events.record(actor, 'product.created', payload, apply: () async {
      await db.insertRow('products', {
        'id': id, 'shop_id': actor.shopId, 'category_id': categoryId, 'name': clean, 'sale_price': salePrice,
        'last_purchase_price': purchasePrice, 'unit': unit, 'pack_size': packSize, 'barcode': code,
        'alert_threshold': threshold, 'expiry_date': expiryDate, 'stock_milli': stock, 'active': 1, 'updated_at': now,
      });
      if (stock != 0) {
        await db.insertRow('stock_movements', {
          'id': events.newId(), 'shop_id': actor.shopId, 'product_id': id, 'type': 'initial', 'qty_milli': stock,
          'resulting_milli': stock, 'reason': 'Stock initial', 'user_id': actor.userId, 'occurred_at': now,
        });
      }
    });
    return id;
  }

  Future<void> updateProduct(Actor actor, String productId, {String? name, int? salePrice, String? barcode, String? categoryId}) async {
    final payload = <String, Object?>{'product_id': productId};
    final set = <String, Object?>{};
    if (name != null) {
      if (name.trim().isEmpty) throw CatalogError('name', 'Le nom est obligatoire.');
      payload['name'] = set['name'] = name.trim();
    }
    if (salePrice != null) {
      if (salePrice <= 0) throw CatalogError('sale_price', 'Le prix de vente doit être supérieur à 0.');
      payload['sale_price'] = set['sale_price'] = salePrice;
    }
    if (barcode != null) payload['barcode'] = set['barcode'] = barcode.isEmpty ? null : barcode;
    if (categoryId != null) payload['category_id'] = set['category_id'] = categoryId;
    if (set.isEmpty) return;
    set['updated_at'] = events.now();
    await events.record(actor, 'product.updated', payload, apply: () async {
      final cols = set.keys.map((k) => '$k = ?').join(', ');
      await db.exec('UPDATE products SET $cols WHERE id = ? AND shop_id = ?', [...set.values, productId, actor.shopId]);
    });
  }

  Future<void> deactivate(Actor actor, String productId) => events.record(actor, 'product.deactivated', {'product_id': productId},
      apply: () => db.exec('UPDATE products SET active = 0, updated_at = ? WHERE id = ?', [events.now(), productId]));

  Future<List<Map<String, Object?>>> products(String shopId, {String? search, String? categoryId, bool lowOnly = false}) {
    final where = <String>['p.shop_id = ?', 'p.active = 1'];
    final args = <Object?>[shopId];
    if (search != null && search.trim().isNotEmpty) {
      where.add('(p.name LIKE ? OR p.barcode = ?)');
      args..add('%${search.trim()}%')..add(search.trim());
    }
    if (categoryId != null) {
      where.add('p.category_id = ?');
      args.add(categoryId);
    }
    if (lowOnly) where.add('p.stock_milli <= p.alert_threshold');
    return db.rows(
      'SELECT p.*, c.name AS category_name, c.color AS category_color FROM products p '
      'LEFT JOIN categories c ON c.id = p.category_id WHERE ${where.join(' AND ')} ORDER BY p.name COLLATE NOCASE',
      args,
    );
  }

  Future<List<Map<String, Object?>>> categories(String shopId) =>
      db.rows('SELECT * FROM categories WHERE shop_id = ? ORDER BY name COLLATE NOCASE', [shopId]);

  Future<Map<String, Object?>?> byBarcode(String shopId, String code) =>
      db.row('SELECT * FROM products WHERE shop_id = ? AND barcode = ? AND active = 1', [shopId, code.trim()]);

  static int _qty(String v, String field) {
    try {
      return Qty.toMilli(v.isEmpty ? '0' : v);
    } on FormatException {
      throw CatalogError(field, 'Quantité invalide.');
    }
  }
}
