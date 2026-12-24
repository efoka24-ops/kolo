import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/db/database.dart';
import '../../core/money/fcfa.dart';
import 'cash_session_service.dart';

/// Espaces fines et signe moins typographique absents de certaines polices PDF.
String _plain(String s) => s.replaceAll('\u202F', '\u00A0').replaceAll('\u2212', '-');

String _date(Object? iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Rapport de clôture (FR-036), produit sur le téléphone : marche hors ligne.
Future<Uint8List> closingReportPdf(KoloDatabase db, CashSessionService cash, String sessionId, {required String shopName, required String cashier, pw.Font? font}) async {
  final s = await db.row('SELECT * FROM cash_sessions WHERE id = ?', [sessionId]);
  if (s == null || s['status'] != 'closed') throw CashSessionError('Le rapport existe seulement après la clôture.');
  final f = await cash.figures(sessionId);
  final moves = await db.rows('SELECT * FROM cash_movements WHERE session_id = ? ORDER BY occurred_at', [sessionId]);
  final sales = await db.scalar('SELECT COUNT(*) FROM sales WHERE session_id = ? AND cancels_sale_id IS NULL', [sessionId]);
  final cancels = await db.scalar('SELECT COUNT(*) FROM sales WHERE session_id = ? AND cancels_sale_id IS NOT NULL', [sessionId]) as int;
  pw.Widget line(String label, int v) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text(_plain(label)), pw.Text(_plain(Fcfa.format(v)))]),
      );
  final doc = pw.Document(theme: font == null ? null : pw.ThemeData.withFont(base: font, bold: font));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a5,
    build: (_) => [
      pw.Text(_plain(shopName), style: const pw.TextStyle(fontSize: 18)),
      pw.Text('Rapport de clôture de caisse', style: const pw.TextStyle(fontSize: 14)),
      pw.SizedBox(height: 6),
      pw.Text(_plain('Caisse tenue par $cashier')),
      pw.Text('Ouverte le ${_date(s['opened_at'])}, clôturée le ${_date(s['closed_at'])}'),
      pw.Divider(),
      pw.Text('Ventes : $sales'),
      if (cancels > 0) pw.Text('Annulations : $cancels'),
      line('Fond de caisse', f.openingFloat),
      line('Ventes en espèces', f.cashSales),
      line('Apports', f.deposits),
      if (f.creditRepaidCash != 0) line('Remboursements crédit', f.creditRepaidCash),
      line('Dépenses', -f.expenses),
      pw.Divider(),
      line('Attendu dans le tiroir', s['theoretical'] as int),
      line('Compté', s['counted'] as int),
      line('Écart', s['gap'] as int),
      pw.Divider(),
      line('Mobile money (hors tiroir)', f.mobileMoneySales),
      line('Crédit (hors tiroir)', f.creditSales),
      if (moves.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text('Dépenses et apports', style: const pw.TextStyle(fontSize: 13)),
        for (final m in moves)
          line('${_date(m['occurred_at'])} · ${(m['label'] as String?)?.isNotEmpty ?? false ? m['label'] : (m['reason'] as String).replaceAll('_', ' ')}',
              (m['type'] == 'out' ? -1 : 1) * (m['amount'] as int)),
      ],
    ],
  ));
  return doc.save();
}

Future<void> shareClosingPdf(KoloDatabase db, CashSessionService cash, String sessionId, {required String shopName, required String cashier}) async {
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/InstrumentSans.ttf'));
  final bytes = await closingReportPdf(db, cash, sessionId, shopName: shopName, cashier: cashier, font: font);
  await Printing.sharePdf(bytes: bytes, filename: 'cloture-caisse.pdf');
}
