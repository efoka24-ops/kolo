import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/main.dart';

void main() {
  testWidgets('la coquille affiche les 5 onglets et change d’onglet', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'CM')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const ProviderScope(child: KoloApp()));
    await tester.pumpAndSettle();
    for (final label in ['Jour', 'Vendre', 'Stock', 'Clients', 'Rapports']) {
      expect(find.text(label), findsWidgets);
    }
    await tester.tap(find.text('Stock').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Stock'), findsOneWidget);
  });
}
