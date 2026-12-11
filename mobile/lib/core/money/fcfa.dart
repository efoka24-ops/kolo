/// Montants en francs CFA entiers (FR : « 12 500 F »).
class Fcfa {
  /// Billets et pièces en circulation, du plus grand au plus petit.
  static const denominations = [10000, 5000, 2000, 1000, 500, 100, 50, 25, 10, 5, 1];

  static String format(int amount) {
    final negative = amount < 0;
    final digits = amount.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(' ');
      buf.write(digits[i]);
    }
    return '${negative ? '−' : ''}$buf F';
  }

  /// Décomposition du rendu : {5000: 1, 500: 1}.
  static Map<int, int> breakdown(int change) {
    final out = <int, int>{};
    var rest = change;
    for (final d in denominations) {
      if (rest >= d) {
        out[d] = rest ~/ d;
        rest %= d;
      }
    }
    return out;
  }

  /// « 1 × 5 000 · 1 × 500 »
  static String breakdownLabel(int change) => breakdown(change)
      .entries
      .map((e) => '${e.value} × ${format(e.key).replaceAll(' F', '')}')
      .join(' · ');
}

/// Quantités à 3 décimales manipulées en millièmes entiers (« 1.500 » ↔ 1500).
class Qty {
  static int toMilli(String value) {
    final m = RegExp(r'^(-?)(\d{1,9})(?:[.,](\d{1,3}))?$').firstMatch(value.trim());
    if (m == null) throw FormatException('Quantité invalide : $value');
    final milli = int.parse(m.group(2)!) * 1000 + int.parse((m.group(3) ?? '').padRight(3, '0'));
    return m.group(1) == '-' ? -milli : milli;
  }

  static String fromMilli(int milli) {
    final sign = milli < 0 ? '-' : '';
    final abs = milli.abs();
    return '$sign${abs ~/ 1000}.${(abs % 1000).toString().padLeft(3, '0')}';
  }

  /// Affichage court : « 2 », « 1,5 ».
  static String display(int milli) {
    final s = fromMilli(milli);
    final trimmed = s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
    return trimmed.replaceAll('.', ',');
  }

  /// Montant d'une ligne : prix unitaire × quantité, arrondi au franc (comme le serveur).
  static int lineTotal(int unitPrice, int qtyMilli) => (unitPrice * qtyMilli + 500) ~/ 1000;
}
