import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/money/fcfa.dart';
import 'package:kolo/features/sale/escpos_printer.dart';

class FakePrinter implements ReceiptPrinter {
  var on = true;
  final sent = <List<int>>[];

  @override
  Future<List<PrinterDevice>> paired() async => const [PrinterDevice('MPT-II', '00:11:22:33:44:55')];

  @override
  Future<bool> send(String address, List<int> bytes) async {
    if (!on) return false;
    sent.add(bytes);
    return true;
  }
}

bool has(List<int> hay, List<int> needle) {
  for (var i = 0; i + needle.length <= hay.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length && ok; j++) {
      ok = hay[i + j] == needle[j];
    }
    if (ok) return true;
  }
  return false;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('CP858 : accents français, guillemets, montants Fcfa sans caractère inconnu', () {
    expect(EscPos.encode('é è à ç ô ù Ê É'), [0x82, 32, 0x8A, 32, 0x85, 32, 0x87, 32, 0x93, 32, 0x97, 32, 0xD2, 32, 0x90]);
    expect(EscPos.encode('« Merci »'), [0xAE, 32, ...'Merci'.codeUnits, 32, 0xAF]);
    expect(EscPos.encode('l’œuf'), "l'oeuf".codeUnits);
    final amount = EscPos.encode('TOTAL : ${Fcfa.format(12500)}');
    expect(amount, isNot(predicate<List<int>>((a) => has(a, [0x3F]))), reason: 'espaces insécables convertis');
    expect(String.fromCharCodes(amount), 'TOTAL : 12 500 F');
  });

  test('lignes de 32 caractères maximum, coupées sur les espaces', () {
    final parts = EscPos.wrap('Riz parfumé 25 kg · 2 × 18 500 F = 37 000 F');
    expect(parts.every((p) => p.length <= EscPos.width), isTrue);
    expect(parts.join(' '), 'Riz parfumé 25 kg · 2 × 18 500 F = 37 000 F');
  });

  group('impression', () {
    late KoloDatabase db;
    late FakePrinter printer;
    late PrintService svc;
    setUp(() {
      db = KoloDatabase(NativeDatabase.memory());
      printer = FakePrinter();
      svc = PrintService(db, printer);
    });
    tearDown(() => db.close());

    test('original puis duplicata ; imprimante éteinte : erreur claire, la vente n’est pas marquée imprimée', () async {
      await expectLater(svc.printSale('s1', 'Boutique\nTicket C01-000001'), throwsA(isA<PrintError>().having((e) => e.message, 'm', contains('Aucune imprimante'))));
      await svc.choose((await printer.paired()).single);

      printer.on = false;
      await expectLater(svc.printSale('s1', 'Boutique\nTicket C01-000001'), throwsA(isA<PrintError>().having((e) => e.message, 'm', contains('WhatsApp'))));
      expect(await svc.wasPrinted('s1'), isFalse);

      printer.on = true;
      expect(await svc.printSale('s1', 'Boutique\nTicket C01-000001'), isFalse);
      expect(has(printer.sent.last, 'DUPLICATA'.codeUnits), isFalse);
      expect(has(printer.sent.last, [0x1B, 0x74, 19]), isTrue, reason: 'page de code CP858 choisie');
      expect(await svc.printSale('s1', 'Boutique\nTicket C01-000001'), isTrue);
      expect(has(printer.sent.last, 'DUPLICATA'.codeUnits), isTrue);
      expect(has(printer.sent.last, 'Ticket C01-000001'.codeUnits), isTrue);
    });
  });
}
