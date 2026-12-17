import '../../core/money/fcfa.dart';

class CartLine {
  CartLine({required this.productId, required this.name, required this.unitPrice, required this.unit, this.qtyMilli = 1000});
  final String productId;
  final String name;

  /// Prix figé à l'ajout au panier (un changement de prix pendant la vente n'a pas d'effet).
  final int unitPrice;
  final String unit;
  int qtyMilli;

  int get total => Qty.lineTotal(unitPrice, qtyMilli);
}

/// Panier (FR-020 à FR-022), sans dépendance à l'interface : testable seul.
class Cart {
  final List<CartLine> lines = [];
  int discount = 0;
  String? customerId;

  bool get isEmpty => lines.isEmpty;
  int get subtotal => lines.fold(0, (s, l) => s + l.total);
  int get total => (subtotal - discount).clamp(0, subtotal);
  int get itemCount => lines.length;

  /// Un appui sur un produit déjà au panier ajoute 1 (ou 1 kg/l).
  void add({required String productId, required String name, required int unitPrice, String unit = 'piece'}) {
    final existing = lines.where((l) => l.productId == productId);
    if (existing.isNotEmpty) {
      existing.first.qtyMilli += 1000;
    } else {
      lines.add(CartLine(productId: productId, name: name, unitPrice: unitPrice, unit: unit));
    }
  }

  void setQty(String productId, int qtyMilli) {
    if (qtyMilli <= 0) {
      remove(productId);
      return;
    }
    for (final l in lines) {
      if (l.productId == productId) l.qtyMilli = qtyMilli;
    }
    _checkDiscount();
  }

  void remove(String productId) {
    lines.removeWhere((l) => l.productId == productId);
    _checkDiscount();
  }

  /// Applique une remise ; refusée (false) si elle dépasse le panier (FR-026).
  bool applyDiscount(int amount) {
    if (amount < 0 || amount > subtotal) return false;
    discount = amount;
    return true;
  }

  /// Un panier réduit sous le montant de la remise la perd.
  void _checkDiscount() {
    if (discount > subtotal) discount = 0;
  }

  void clear() {
    lines.clear();
    discount = 0;
    customerId = null;
  }
}
