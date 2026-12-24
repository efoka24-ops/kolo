import '../../core/db/database.dart';
import '../../core/money/fcfa.dart';

/// Numéro utilisable par wa.me : chiffres seuls, indicatif 237 ajouté aux numéros camerounais. Null si inutilisable.
String? whatsappNumber(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.length == 9 && d.startsWith('6')) return '237$d';
  return d.length >= 10 && d.length <= 15 ? d : null;
}

Uri whatsappUri(String number, String text) => Uri.parse('https://wa.me/$number?text=${Uri.encodeComponent(text)}');

/// Texte du ticket (FR-024), relu depuis la base locale.
Future<String> receiptText(KoloDatabase db, String saleId, {required String shopName, required String cashier}) async {
  final s = await db.row('SELECT * FROM sales WHERE id = ?', [saleId]);
  if (s == null) throw StateError('Vente introuvable.');
  final shop = await db.row('SELECT name, niu FROM shops WHERE id = ?', [s['shop_id']]);
  final lines = await db.rows('SELECT * FROM sale_lines WHERE sale_id = ? ORDER BY rowid', [saleId]);
  final pays = await db.rows('SELECT * FROM payments WHERE sale_id = ? ORDER BY rowid', [saleId]);
  final niu = (shop?['niu'] as String?)?.trim() ?? '';
  final d = DateTime.parse(s['occurred_at'] as String).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  const methods = {'cash': 'Espèces', 'mobile_money': 'TRU GROUP Money', 'credit': 'Crédit'};
  final discount = s['discount_total'] as int;
  final change = s['change_given'] as int;
  return [
    shop?['name'] ?? shopName,
    if (niu.isNotEmpty) 'NIU : $niu',
    'Ticket ${s['ticket_no']}',
    '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}',
    'Caisse : $cashier',
    '',
    for (final l in lines)
      '${l['name_snapshot']} · ${Qty.display(l['qty_milli'] as int)} × ${Fcfa.format(l['unit_price'] as int)} = ${Fcfa.format(l['line_total'] as int)}',
    '',
    if (discount > 0) 'Remise : ${Fcfa.format(-discount)}',
    'TOTAL : ${Fcfa.format(s['total'] as int)}',
    for (final p in pays)
      '${methods[p['method']] ?? p['method']} : ${Fcfa.format(p['amount'] as int)}${p['operator_ref'] == null ? '' : ' (réf. ${p['operator_ref']})'}',
    if (s['received'] != null && change > 0) ...['Reçu : ${Fcfa.format(s['received'] as int)}', 'Rendu : ${Fcfa.format(change)}'],
    if (pays.any((p) => p['method'] == 'credit')) 'Vente à crédit, à régler',
    '',
    'Merci et à bientôt !',
  ].join('\n');
}
