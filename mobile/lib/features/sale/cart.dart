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

  /// Points convertis à la validation (US15) : nombre de paquets et remise correspondante.
  int redeemTimes = 0;
  int loyaltyDiscount = 0;

  int get discountTotal => discount + loyaltyDiscount;

  bool get isEmpty => lines.isEmpty;
  int get subtotal => lines.fold(0, (s, l) => s + l.total);
  int get total => (subtotal - discountTotal).clamp(0, subtotal);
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
    if (amount < 0 || amount + loyaltyDiscount > subtotal) return false;
    discount = amount;
    return true;
  }

  /// Un panier réduit sous le montant de la remise la perd.
  void _checkDiscount() {
    if (discount > subtotal) discount = 0;
    if (discountTotal > subtotal) setRedeem(0, 0);
  }

  /// Remise en points ; refusée (false) si elle dépasse le panier.
  bool setRedeem(int times, int value) {
    if (times < 0 || discount + value > subtotal) return false;
    redeemTimes = times;
    loyaltyDiscount = times == 0 ? 0 : value;
    return true;
  }

  /// Changer de client retire la remise en points de l'ancien.
  void setCustomer(String? id) {
    if (id != customerId) setRedeem(0, 0);
    customerId = id;
  }

  void clear() {
    lines.clear();
    discount = 0;
    customerId = null;
    redeemTimes = 0;
    loyaltyDiscount = 0;
  }
}
