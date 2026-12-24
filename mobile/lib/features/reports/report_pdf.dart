import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/money/fcfa.dart';
import 'report_queries.dart';

String _plain(String s) => s.replaceAll('\u202F', '\u00A0').replaceAll('\u2212', '-');

String _stamp(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Rapport de la période (US20, FR-046) produit sur le téléphone, hors ligne : en-tête commerce,
/// période, date d'édition, chiffre d'affaires, marge brute, top ventes.
Future<Uint8List> reportPdf({
  required String shopName,
  String? niu,
  required ReportRange range,
  required MarginReport margin,
  required List<ProductSales> top,
  required DateTime editedAt,
  pw.Font? font,
}) {
  final doc = pw.Document(theme: font == null ? null : pw.ThemeData.withFont(base: font, bold: font));
  pw.Widget row(List<String> cells, {bool head = false}) => pw.Row(children: [
        for (var i = 0; i < cells.length; i++)
          pw.Expanded(
            flex: i == 0 ? 3 : 1,
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Text(_plain(cells[i]), textAlign: i == 0 ? pw.TextAlign.left : pw.TextAlign.right, style: pw.TextStyle(fontSize: head ? 9 : 10, color: head ? PdfColors.grey700 : null)),
            ),
          ),
      ]);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (_) => [
      pw.Text(_plain(shopName), style: const pw.TextStyle(fontSize: 18)),
      if (niu != null && niu.trim().isNotEmpty) pw.Text('NIU : $niu'),
      pw.Text('Rapport des ventes', style: const pw.TextStyle(fontSize: 14)),
      pw.Text(_plain('Période : ${range.label}')),
      pw.Text('Édité le ${_stamp(editedAt)}'),
      pw.Divider(),
      row(['Chiffre d\'affaires', Fcfa.format(margin.revenue)]),
      row(['Marge brute', Fcfa.format(margin.margin)]),
      if (margin.hasUncomputable) pw.Text('Certains produits sans prix d\'achat : marge non calculable, non comptée.', style: const pw.TextStyle(fontSize: 9)),
      pw.SizedBox(height: 12),
      pw.Text('Marge par produit', style: const pw.TextStyle(fontSize: 13)),
      row(['Produit', 'Vendus', 'Chiffre', 'Marge'], head: true),
      for (final r in margin.rows) row([r.name, Qty.display(r.qtyMilli), Fcfa.format(r.revenue), r.margin == null ? 'non calculable' : Fcfa.format(r.margin!)]),
      pw.SizedBox(height: 12),
      pw.Text('Top ventes (quantité)', style: const pw.TextStyle(fontSize: 13)),
      row(['Produit', 'Vendus', 'Chiffre'], head: true),
      for (final r in top.take(20)) row([r.name, Qty.display(r.qtyMilli), Fcfa.format(r.revenue)]),
      pw.SizedBox(height: 8),
      pw.Text('Marge brute = (prix de vente - dernier prix d\'achat) x quantité. Ventes annulées exclues.', style: const pw.TextStyle(fontSize: 9)),
    ],
  ));
  return doc.save();
}

/// Ouvre la feuille de partage (WhatsApp, e-mail au comptable…).
Future<void> shareReportPdf(Uint8List bytes, ReportRange range) =>
    Printing.sharePdf(bytes: bytes, filename: 'rapport-${range.start.toIso8601String().substring(0, 10)}-${range.end.toIso8601String().substring(0, 10)}.pdf');

Future<pw.Font> reportFont() async => pw.Font.ttf(await rootBundle.load('assets/fonts/InstrumentSans.ttf'));
