import '../../core/db/database.dart';

enum ReportPeriod { day, week, month, custom }

/// Période d'un rapport, en jours locaux (Cameroun) : [start] inclus, [end] inclus.
class ReportRange {
  ReportRange(this.kind, DateTime start, DateTime end)
      : start = DateTime(start.year, start.month, start.day),
        end = DateTime(end.year, end.month, end.day) {
    if (this.end.isBefore(this.start)) throw ReportError('La date de fin est avant la date de début.');
  }

  factory ReportRange.of(ReportPeriod kind, DateTime today) {
    final d = DateTime(today.year, today.month, today.day);
    return switch (kind) {
      ReportPeriod.day => ReportRange(kind, d, d),
      ReportPeriod.week => ReportRange(kind, d.subtract(Duration(days: d.weekday - 1)), d),
      ReportPeriod.month || ReportPeriod.custom => ReportRange(kind, DateTime(d.year, d.month), d),
    };
  }

  final ReportPeriod kind;
  final DateTime start;
  final DateTime end;

  /// Bornes UTC pour `sales.occurred_at` : [début, lendemain de la fin[.
  (String, String) get utc => (start.toUtc().toIso8601String(), end.add(const Duration(days: 1)).toUtc().toIso8601String());

  String get label {
    String f(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return switch (kind) {
      ReportPeriod.day => 'Jour du ${f(start)}',
      ReportPeriod.week => 'Semaine du ${f(start)} au ${f(end)}',
      ReportPeriod.month => 'Mois du ${f(start)} au ${f(end)}',
      ReportPeriod.custom => start == end ? 'Le ${f(start)}' : 'Du ${f(start)} au ${f(end)}',
    };
  }
}

class ReportError implements Exception {
  ReportError(this.message);
  final String message;
  @override
  String toString() => message;
}

class ProductSales {
  const ProductSales({required this.productId, required this.name, required this.qtyMilli, required this.revenue, this.salePrice, this.purchasePrice, this.margin});
  final String productId;
  final String name;
  final int qtyMilli;
  final int revenue;
  final int? salePrice;
  final int? purchasePrice;

  /// null : « non calculable » (pas de prix d'achat connu).
  final int? margin;
}

class MarginReport {
  const MarginReport(this.revenue, this.margin, this.rows);
  final int revenue;

  /// Somme des marges calculables.
  final int margin;
  final List<ProductSales> rows;
  bool get hasUncomputable => rows.any((r) => r.margin == null);
}

class StockRow {
  const StockRow(this.name, this.stockMilli, this.threshold, this.value);
  final String name;
  final int stockMilli;
  final int threshold;
  final int? value;
  bool get low => stockMilli <= threshold;
}

/// Rapports (US19, US20) calculés sur la base locale : marchent hors ligne. Ventes annulées exclues.
/// La spec 002 a retiré les limites par palier : tous les produits sont classés.
class ReportQueries {
  ReportQueries(this.db);
  final KoloDatabase db;

  static const _sold = "s.shop_id = ? AND s.status = 'validated' AND s.cancels_sale_id IS NULL AND s.occurred_at >= ? AND s.occurred_at < ?";

  Future<List<ProductSales>> _byProduct(String shopId, ReportRange r) async {
    final (from, to) = r.utc;
    final rows = await db.rows(
      'SELECT l.product_id, COALESCE(p.name, MAX(l.name_snapshot)) AS name, SUM(l.qty_milli) AS qty_milli, SUM(l.line_total) AS revenue, '
      'p.sale_price, p.last_purchase_price '
      'FROM sale_lines l JOIN sales s ON s.id = l.sale_id LEFT JOIN products p ON p.id = l.product_id '
      'WHERE $_sold GROUP BY l.product_id',
      [shopId, from, to],
    );
    return [
      for (final x in rows)
        () {
          final qty = x['qty_milli'] as int;
          final revenue = x['revenue'] as int;
          final buy = x['last_purchase_price'] as int?;
          // Marge brute = (prix de vente − dernier prix d'achat) × quantité ; prix de vente réel des lignes.
          return ProductSales(
            productId: x['product_id'] as String, name: x['name'] as String, qtyMilli: qty, revenue: revenue,
            salePrice: x['sale_price'] as int?, purchasePrice: buy,
            margin: buy == null ? null : revenue - (buy * qty / 1000).round(),
          );
        }(),
    ];
  }

  /// Top produits par quantité ([byRevenue] faux) ou par chiffre d'affaires.
  Future<List<ProductSales>> top(String shopId, ReportRange r, {bool byRevenue = false}) async {
    final rows = await _byProduct(shopId, r);
    rows.sort((a, b) => byRevenue ? b.revenue.compareTo(a.revenue) : b.qtyMilli.compareTo(a.qtyMilli));
    return rows;
  }

  Future<MarginReport> margin(String shopId, ReportRange r) async {
    final rows = await _byProduct(shopId, r);
    rows.sort((a, b) => (b.margin ?? -1 << 40).compareTo(a.margin ?? -1 << 40));
    final (from, to) = r.utc;
    // Chiffre d'affaires réel (remises comprises) ; la marge reste par produit.
    final revenue = await db.scalar('SELECT COALESCE(SUM(s.total), 0) FROM sales s WHERE $_sold', [shopId, from, to]) as int;
    return MarginReport(revenue, rows.fold(0, (s, x) => s + (x.margin ?? 0)), rows);
  }

  Future<List<StockRow>> stock(String shopId) async => [
        for (final p in await db.rows('SELECT name, stock_milli, alert_threshold, last_purchase_price FROM products WHERE shop_id = ? AND active = 1 ORDER BY stock_milli * 1.0 / MAX(alert_threshold, 1), name', [shopId]))
          StockRow(p['name'] as String, p['stock_milli'] as int, p['alert_threshold'] as int,
              p['last_purchase_price'] == null ? null : ((p['stock_milli'] as int) * (p['last_purchase_price'] as int) / 1000).round()),
      ];
}
