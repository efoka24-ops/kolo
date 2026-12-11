import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/money/fcfa.dart';

void main() {
  test('format avec espace des milliers et suffixe F', () {
    expect(Fcfa.format(128500), '128 500 F');
    expect(Fcfa.format(0), '0 F');
    expect(Fcfa.format(-4000), '−4 000 F');
  });

  test('rendu décomposé en billets et pièces', () {
    expect(Fcfa.breakdown(5000), {5000: 1});
    expect(Fcfa.breakdown(7650), {5000: 1, 2000: 1, 500: 1, 100: 1, 50: 1});
    expect(Fcfa.breakdown(0), isEmpty);
  });

  test('quantités en millièmes', () {
    expect(Qty.toMilli('1.5'), 1500);
    expect(Qty.toMilli('2,250'), 2250);
    expect(Qty.fromMilli(-1000), '-1.000');
    expect(Qty.display(1500), '1,5');
    expect(Qty.display(2000), '2');
    expect(Qty.lineTotal(1200, 1500), 1800);
    expect(Qty.lineTotal(333, 1500), 500); // 499,5 arrondi au franc
  });
}
