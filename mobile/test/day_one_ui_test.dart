// Sortie de phase 1 (T083) : le parcours « jour 1 » par les vrais écrans, comme un commerçant.
// Inscription → code affiché → boutique → 5 produits → caisse 50 000 → vente Riz × 2 (reçu 5 000) → clôture juste.
// Le serveur est simulé ; le réseau de synchro reste coupé : la journée se fait hors ligne.
// SC-003 (moins de 15 minutes) : le test compte les gestes de la personne ; la durée réelle se mesure en recette.
import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/auth/pin_service.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/main.dart';

const _user = 'b0000000-0000-4000-8000-0000000000d1';
const _customer = 'c0000000-0000-4000-8000-0000000000d1';

/// Faux serveur : inscription et création du commerce répondent ; la synchro n'a pas de réseau.
class FakeServer extends ApiClient {
  FakeServer() : super(baseUrl: 'http://localhost');
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    calls.add(path);
    final b = (body as Map?)?.cast<String, dynamic>() ?? {};
    switch (path) {
      case '/auth/code':
        return {'challenge_id': 'ch-1', 'code': '482913', 'expires_in_s': 300};
      case '/auth/signup':
        expect(b['code'], '482913');
        return {
          'token': 'jeton', 'user': {'id': _user, 'name': b['name']}, 'memberships': <Object>[],
          'device': {'series_prefix': 'C01'},
        };
      case '/shops':
        return {'shop_id': b['shop_id'], 'status': 'active', 'series_prefix': 'C01', 'default_customer_id': _customer};
      default:
        throw ApiError(0, 'network', 'Pas de connexion. Tes données restent sur le téléphone.');
    }
  }

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query}) async =>
      throw ApiError(0, 'network', 'Pas de connexion. Tes données restent sur le téléphone.');
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('parcours « jour 1 » par les écrans, hors ligne, clôture sans écart', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = KoloDatabase(NativeDatabase.memory());
    final vault = MemoryTokenVault();
    final server = FakeServer();
    var gestures = 0;

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        tokenVaultProvider.overrideWithValue(vault),
        pinServiceProvider.overrideWithValue(PinService(db, vault, EventStore(db), iterations: 3, derive: (i) async => pbkdf2(i))),
        apiClientProvider.overrideWithValue(server),
      ],
      child: const KoloApp(),
    ));
    await tester.pumpAndSettle();

    Future<void> tap(Finder f) async {
      gestures++;
      await tester.ensureVisible(f.first);
      await tester.pumpAndSettle();
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> type(Finder f, String text) async {
      gestures++;
      await tester.enterText(f, text);
      await tester.pumpAndSettle();
    }

    void go(String path) => GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);

    // 1. Inscription : le code s'affiche, déjà rempli.
    await tap(find.text('Créer mon compte'));
    await type(find.widgetWithText(TextFormField, 'Ton nom'), 'Awa Mballa');
    await type(find.widgetWithText(TextFormField, 'Ton e-mail'), 'awa@exemple.cm');
    await type(find.widgetWithText(TextFormField, 'Ton numéro'), '6 99 00 00 00');
    await type(find.widgetWithText(TextFormField, 'Mot de passe (8 caractères au moins)'), 'demo-demo-1');
    await tap(find.widgetWithText(FilledButton, 'Continuer'));
    expect(find.text('Ton code de confirmation'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Continuer'));

    // 2. La boutique : le nom suffit.
    expect(find.text('Ta boutique'), findsOneWidget);
    await type(find.widgetWithText(TextFormField, 'Nom de la boutique'), 'Boutique Awa');
    await tap(find.text('Créer ma boutique'));
    expect(server.calls, ['/auth/code', '/auth/signup', '/shops']);
    expect(await db.scalar('SELECT name FROM customers WHERE id = ?', [_customer]), 'Client divers');

    // 3. Cinq produits par le formulaire.
    for (final (name, price) in [('Riz 1 kg', '2000'), ('Sucre 1 kg', '1000'), ('Huile 1 L', '1500'), ('Savon', '500'), ('Lait', '2500')]) {
      go('/stock');
      await tester.pumpAndSettle();
      await tap(find.text('Produit'));
      await type(find.widgetWithText(TextField, 'Nom du produit'), name);
      await type(find.widgetWithText(TextField, 'Prix de vente'), price);
      await type(find.widgetWithText(TextField, 'Stock initial'), '20');
      await tap(find.text('Enregistrer'));
    }
    expect(await db.scalar('SELECT COUNT(*) FROM products WHERE active = 1'), 5);

    // 4. Ouvrir la caisse avec 50 000.
    go('/vendre');
    await tester.pumpAndSettle();
    await tap(find.text('Ouvrir la caisse'));
    await type(find.byType(TextField), '50000');
    await tap(find.widgetWithText(FilledButton, 'Ouvrir la caisse'));

    // 5. Vente Riz × 2, le client donne 5 000 : rendu 1 000.
    go('/vendre');
    await tester.pumpAndSettle();
    await tap(find.text('Riz 1 kg'));
    await tap(find.text('Riz 1 kg'));
    await tap(find.textContaining('Encaisser'));
    await type(find.byType(TextField), '5000');
    expect(find.textContaining('Rendu : 1'), findsOneWidget);
    await tap(find.text('Valider la vente'));
    expect(find.text('Vente enregistrée'), findsOneWidget);
    expect(await db.scalar('SELECT stock_milli FROM products WHERE name = ?', ['Riz 1 kg']), 18000);

    // 6. Clôture : 54 000 comptés, la caisse tombe juste.
    go('/jour');
    await tester.pumpAndSettle();
    unawaited(GoRouter.of(tester.element(find.byType(Scaffold).first)).push('/caisse/cloturer'));
    await tester.pumpAndSettle();
    await type(find.byType(TextField), '54000');
    expect(find.text('La caisse tombe juste.'), findsOneWidget);
    await tap(find.text('Clôturer'));
    expect(find.text('Caisse clôturée'), findsOneWidget);
    expect(await db.scalar("SELECT gap FROM cash_sessions WHERE status = 'closed'"), 0);

    // Hors ligne : tout est gardé, prêt à partir.
    final pending = await db.scalar("SELECT COUNT(*) FROM outbox WHERE status = 'pending'") as int;
    expect(pending, greaterThan(5));
    expect(await EventStore(db).verifyChain(await db.scalar("SELECT value FROM sync_state WHERE key = 'device_id'") as String), isTrue);
    expect(gestures, lessThan(60), reason: 'SC-003 : un parcours court ($gestures gestes)');
    // ignore: avoid_print
    print('Parcours « jour 1 » : $gestures gestes, $pending éléments en attente d’envoi.');

    await tester.pumpWidget(const SizedBox());
    await db.close();
    await tester.pump(const Duration(seconds: 1));
  });
}
