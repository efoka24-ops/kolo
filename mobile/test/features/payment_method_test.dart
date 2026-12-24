import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/theme.dart';
import 'package:kolo/features/sale/payment_method_picker.dart';

void main() {
  test('mobile money : jamais hors ligne, repli espèces annoncé ; espèces toujours possibles', () {
    for (final online in [true, false]) {
      expect(optionFor(PayMethod.cash, online: online).enabled, isTrue);
    }
    final offline = optionFor(PayMethod.mobileMoney, online: false, mobileMoneyReady: true);
    expect(offline.enabled, isFalse, reason: 'même prêt, le mobile money exige le réseau');
    expect(offline.note, contains('Pas de réseau'));
    expect(offline.note, contains('espèces'));
    expect(offline.note, isNot(contains('crédit')), reason: 'pas de crédit proposé tant qu’il n’existe pas');
    expect(optionFor(PayMethod.mobileMoney, online: false, mobileMoneyReady: true, creditReady: true).note, contains('à crédit pour un client connu'));
    expect(optionFor(PayMethod.mobileMoney, online: true, mobileMoneyReady: true).enabled, isTrue);
    expect(optionFor(PayMethod.mobileMoney, online: true).enabled, isFalse, reason: 'pas encore branché (T129)');
    expect(optionFor(PayMethod.credit, online: false, creditReady: true).enabled, isTrue, reason: 'le crédit marche hors ligne');
    expect(PayMethod.values.map((m) => m.code), ['cash', 'mobile_money', 'credit']);
  });

  testWidgets('sélecteur hors ligne : TRU GROUP Money grisé avec le message', (tester) async {
    var chosen = PayMethod.cash;
    await tester.pumpWidget(ProviderScope(
      overrides: [onlineProvider.overrideWith((ref) => Stream.value(false))],
      child: MaterialApp(theme: KoloTheme.light(),
        home: Scaffold(body: StatefulBuilder(builder: (context, set) => PaymentMethodPicker(selected: chosen, onChanged: (m) => set(() => chosen = m)))),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pas de réseau : TRU GROUP Money a besoin d’Internet'), findsOneWidget);
    final momo = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'TRU GROUP Money'));
    expect(momo.onSelected, isNull);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Espèces')).selected, isTrue);
  });
}
