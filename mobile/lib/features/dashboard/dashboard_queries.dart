import '../../core/db/database.dart';

enum Period { today, yesterday, week, month }

class DayStats {
  const DayStats({required this.revenue, required this.salesCount, required this.top, required this.lowStock});
  final int revenue;
  final int salesCount;
  final List<Map<String, Object?>> top;
  final int lowStock;
  int get averageBasket => salesCount == 0 ? 0 : (revenue / salesCount).round();
}

/// Indicateurs du « Tableau du jour » (US6), calculés sur la base locale : marchent hors ligne.
class DashboardQueries {
  DashboardQueries(this.db);
  final KoloDatabase db;

  static (String, String) range(Period p, DateTime nowLocal) {
    final day = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final (start, end) = switch (p) {
      Period.today => (day, day.add(const Duration(days: 1))),
      Period.yesterday => (day.subtract(const Duration(days: 1)), day),
      Period.week => (day.subtract(Duration(days: day.weekday - 1)), day.add(const Duration(days: 1))),
      Period.month => (DateTime(day.year, day.month), day.add(const Duration(days: 1))),
    };
    return (start.toUtc().toIso8601String(), end.toUtc().toIso8601String());
  }

  Future<DayStats> stats(String shopId, Period period, {DateTime? now, String? userId}) async {
    final (from, to) = range(period, now ?? DateTime.now());
    final mine = userId == null ? '' : ' AND user_id = ?';
    final args = [shopId, from, to, ?userId];
    final where = "shop_id = ? AND status = 'validated' AND occurred_at >= ? AND occurred_at < ?$mine";
    final agg = await db.row('SELECT COALESCE(SUM(total), 0) AS revenue, COUNT(*) AS n FROM sales WHERE $where', args);
    final top = await db.rows(
      'SELECT l.name_snapshot AS name, SUM(l.qty_milli) AS qty_milli, SUM(l.line_total) AS amount '
      'FROM sale_lines l JOIN sales s ON s.id = l.sale_id '
      "WHERE s.shop_id = ? AND s.status = 'validated' AND s.occurred_at >= ? AND s.occurred_at < ?${userId == null ? '' : ' AND s.user_id = ?'} "
      'GROUP BY l.product_id ORDER BY amount DESC LIMIT 3',
      args,
    );
    final low = await db.scalar('SELECT COUNT(*) FROM products WHERE shop_id = ? AND active = 1 AND stock_milli <= alert_threshold', [shopId]);
    return DayStats(revenue: agg!['revenue'] as int, salesCount: agg['n'] as int, top: top, lowStock: low as int);
  }
}
