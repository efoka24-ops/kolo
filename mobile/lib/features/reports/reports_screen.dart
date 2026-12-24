import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money/fcfa.dart';
import '../catalog/expiry_alerts.dart' show todayProvider;
import 'report_pdf.dart';
import 'report_queries.dart';

final reportRangeProvider = NotifierProvider<ReportRangeNotifier, ReportRange?>(ReportRangeNotifier.new);

class ReportRangeNotifier extends Notifier<ReportRange?> {
  @override
  ReportRange? build() => null; // null : semaine en cours

  void set(ReportRange r) => state = r;
}

ReportRange _range(Ref ref) => ref.watch(reportRangeProvider) ?? ReportRange.of(ReportPeriod.week, ref.watch(todayProvider)());

final marginReportProvider = FutureProvider<MarginReport>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ReportQueries(ref.watch(databaseProvider)).margin(s.shopId!, _range(ref));
});

final topByRevenueProvider = NotifierProvider<_Flag, bool>(_Flag.new);

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final topReportProvider = FutureProvider<List<ProductSales>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ReportQueries(ref.watch(databaseProvider)).top(s.shopId!, _range(ref), byRevenue: ref.watch(topByRevenueProvider));
});

final stockReportProvider = FutureProvider<List<StockRow>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ReportQueries(ref.watch(databaseProvider)).stock(s.shopId!);
});

String _qty(int milli) => Qty.display(milli);

/// Rapports (maquette 7, US19, US20) : marge, top ventes, stock ; filtres de période ; export PDF.
/// Réservé au propriétaire et au gérant (la route est refusée au caissier).
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final today = ref.read(todayProvider)();
    final kind = await showModalBottomSheet<ReportPeriod>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (k, label) in [(ReportPeriod.day, 'Aujourd’hui'), (ReportPeriod.week, 'Cette semaine'), (ReportPeriod.month, 'Ce mois'), (ReportPeriod.custom, 'Choisir les dates…')])
            ListTile(title: Text(label), onTap: () => Navigator.pop(context, k)),
        ]),
      ),
    );
    if (kind == null || !context.mounted) return;
    if (kind != ReportPeriod.custom) return ref.read(reportRangeProvider.notifier).set(ReportRange.of(kind, today));
    final picked = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: today, currentDate: today);
    if (picked != null) ref.read(reportRangeProvider.notifier).set(ReportRange(ReportPeriod.custom, picked.start, picked.end));
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final s = await ref.read(sessionProvider.future);
      final db = ref.read(databaseProvider);
      final range = ref.read(reportRangeProvider) ?? ReportRange.of(ReportPeriod.week, ref.read(todayProvider)());
      final q = ReportQueries(db);
      final niu = await db.scalar('SELECT niu FROM shops WHERE id = ?', [s.shopId]) as String?;
      final bytes = await reportPdf(
        shopName: s.shopName ?? 'Ma boutique', niu: niu, range: range,
        margin: await q.margin(s.shopId!, range), top: await q.top(s.shopId!, range), editedAt: DateTime.now(), font: await reportFont(),
      );
      await shareReportPdf(bytes, range);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export impossible : $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(reportRangeProvider) ?? ReportRange.of(ReportPeriod.week, ref.watch(todayProvider)());
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Rapports'),
          actions: [TextButton(onPressed: () => _choose(context, ref), child: Text(range.kind == ReportPeriod.week && ref.watch(reportRangeProvider) == null ? 'Cette semaine' : range.label))],
          bottom: const TabBar(tabs: [Tab(text: 'Marge'), Tab(text: 'Top ventes'), Tab(text: 'Stock')]),
        ),
        body: const TabBarView(children: [_MarginTab(), _TopTab(), _StockTab()]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => _export(context, ref), child: const Text('Exporter en PDF'))),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: KoloColors.gold, foregroundColor: KoloColors.ink),
                  onPressed: () => _export(context, ref),
                  child: const Text('Au comptable'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

Widget _async<T>(AsyncValue<T> v, Widget Function(T) data) =>
    v.when(loading: () => const Center(child: CircularProgressIndicator()), error: (e, _) => Center(child: Text('$e')), data: data);

class _MarginTab extends ConsumerWidget {
  const _MarginTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _async(ref.watch(marginReportProvider), (m) {
        return ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: KoloColors.forest, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Chiffre d’affaires', style: TextStyle(color: Colors.white70)),
                  Text(Fcfa.format(m.revenue), style: KoloTheme.amount(24, color: Colors.white)),
                ]),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Marge brute', style: TextStyle(color: Colors.white70)),
                  Text(Fcfa.format(m.margin), style: KoloTheme.amount(24, color: KoloColors.gold)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          if (m.rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Aucune vente sur la période.'))),
          for (final r in m.rows)
            ListTile(
              title: Text(r.name),
              subtitle: Text(r.purchasePrice == null ? 'Prix d’achat inconnu' : '${Fcfa.format(r.salePrice ?? 0)} − ${Fcfa.format(r.purchasePrice!)}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_qty(r.qtyMilli)),
                const SizedBox(width: 16),
                SizedBox(
                  width: 110,
                  child: Text(
                    r.margin == null ? 'non calculable' : Fcfa.format(r.margin!),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: r.margin == null ? KoloColors.muted : (r.margin! <= r.revenue * 0.05 ? KoloColors.danger : KoloColors.forest),
                    ),
                  ),
                ),
              ]),
            ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Marge brute = (prix de vente − dernier prix d’achat) × quantité. Ventes annulées exclues.', style: TextStyle(color: KoloColors.muted)),
          ),
        ]);
      });
}

class _TopTab extends ConsumerWidget {
  const _TopTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byRevenue = ref.watch(topByRevenueProvider);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('Quantité')), ButtonSegment(value: true, label: Text('Chiffre'))],
          selected: {byRevenue},
          onSelectionChanged: (v) => ref.read(topByRevenueProvider.notifier).set(v.first),
        ),
      ),
      Expanded(
        child: _async(ref.watch(topReportProvider), (rows) {
          if (rows.isEmpty) return const Center(child: Text('Aucune vente sur la période.'));
          return ListView(children: [
            for (final (i, r) in rows.indexed)
              ListTile(
                leading: CircleAvatar(backgroundColor: KoloColors.mint, child: Text('${i + 1}')),
                title: Text(r.name),
                subtitle: Text('${_qty(r.qtyMilli)} vendus'),
                trailing: Text(Fcfa.format(r.revenue), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ]);
        }),
      ),
    ]);
  }
}

class _StockTab extends ConsumerWidget {
  const _StockTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _async(ref.watch(stockReportProvider), (rows) {
        final value = rows.fold<int>(0, (s, r) => s + (r.value ?? 0));
        return ListView(children: [
          ListTile(title: const Text('Valeur du stock (prix d’achat)'), trailing: Text(Fcfa.format(value), style: const TextStyle(fontWeight: FontWeight.w700))),
          const Divider(height: 1),
          for (final r in rows)
            ListTile(
              title: Text(r.name),
              subtitle: r.low ? const Text('Stock bas', style: TextStyle(color: KoloColors.danger)) : null,
              trailing: Text(_qty(r.stockMilli), style: TextStyle(fontWeight: FontWeight.w700, color: r.low ? KoloColors.danger : null)),
            ),
        ]);
      });
}
