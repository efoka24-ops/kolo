// Essai sur appareil (simulateur iPhone en CI) : la vraie application, avec son vrai fichier SQLite,
// son vrai coffre à jetons (Trousseau iOS) et ses vrais modules natifs. Seul le serveur est simulé.
// Lancer : flutter test integration_test -d <appareil>
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/main.dart';

class _FakeServer extends ApiClient {
  _FakeServer() : super(baseUrl: 'http://localhost');

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    final b = (body as Map?)?.cast<String, dynamic>() ?? {};
    return switch (path) {
      '/auth/code' => {'challenge_id': 'ch-1', 'code': '482913', 'expires_in_s': 300},
      '/auth/signup' => {
        'token': 'jeton', 'user': {'id': 'b0000000-0000-4000-8000-0000000000d1', 'name': b['name']},
        'memberships': <Object>[], 'device': {'series_prefix': 'C01'},
      },
      '/shops' => {
        'shop_id': b['shop_id'], 'status': 'active', 'series_prefix': 'C01',
        'default_customer_id': 'c0000000-0000-4000-8000-0000000000d1',
      },
      _ => throw ApiError(0, 'network', 'Pas de connexion.'),
    };
  }

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query}) async => throw ApiError(0, 'network', 'Pas de connexion.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('une journée de caisse sur l’appareil', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(_FakeServer())], child: const KoloApp()));

    // Sur l'appareil, la base et le Trousseau répondent en temps réel : on attend chaque écran.
    var step = 'démarrage';
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        if (f.evaluate().isNotEmpty) return;
      }
      final seen = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().join(' | ');
      // Une seule ligne, reprise en entier dans les annotations de GitHub.
      // ignore: avoid_print
      print('bloquée : étape « $step ». À l’écran : $seen // Cherché : $f'.replaceAll('\n', ' '));
      fail('Étape « $step » bloquée');
    }

    Future<void> pause() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> tap(Finder f) async {
      await waitFor(f);
      // Une page recouverte garde ses boutons : on touche celui qui est visible,
      // sinon on fait défiler jusqu'à celui de la page du dessus (le dernier).
      if (f.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(f.last);
        await pause();
      }
      await tester.tap(f.hitTestable().last);
      await pause();
    }

    Future<void> type(Finder f, String text) async {
      await waitFor(f);
      await tester.enterText(f.first, text);
      await pause();
      // Le vrai clavier de l'iPhone couvre le bas de l'écran : on le referme, comme la touche « OK ».
      FocusManager.instance.primaryFocus?.unfocus();
      await pause();
    }

    void go(String path) => GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);

    step = 'inscription';
    await tap(find.text('Créer mon compte'));
    await type(find.widgetWithText(TextFormField, 'Ton nom'), 'Awa Mballa');
    await type(find.widgetWithText(TextFormField, 'Ton e-mail'), 'awa@exemple.cm');
    await type(find.widgetWithText(TextFormField, 'Ton numéro'), '6 99 00 00 00');
    await type(find.widgetWithText(TextFormField, 'Mot de passe (8 caractères au moins)'), 'demo-demo-1');
    await tap(find.widgetWithText(FilledButton, 'Continuer', skipOffstage: false));
    step = 'code';
    await waitFor(find.text('Ton code de confirmation'));
    await tap(find.widgetWithText(FilledButton, 'Continuer', skipOffstage: false));
    step = 'boutique';
    await type(find.widgetWithText(TextFormField, 'Nom de la boutique'), 'Boutique Awa');
    await tap(find.text('Créer ma boutique', skipOffstage: false));
    await pause();

    step = 'produit';
    go('/stock');
    await tap(find.text('Produit'));
    await type(find.widgetWithText(TextField, 'Nom du produit'), 'Riz 1 kg');
    await type(find.widgetWithText(TextField, 'Prix de vente'), '2000');
    await type(find.widgetWithText(TextField, 'Stock initial'), '20');
    await tap(find.text('Enregistrer', skipOffstage: false));
    await waitFor(find.text('Riz 1 kg'));

    step = 'ouverture de caisse';
    go('/vendre');
    await tap(find.text('Ouvrir la caisse'));
    await type(find.byType(TextField), '50000');
    await tap(find.widgetWithText(FilledButton, 'Ouvrir la caisse', skipOffstage: false));
    step = 'vente';
    go('/vendre');
    await tap(find.text('Riz 1 kg'));
    await tap(find.textContaining('Encaisser'));
    await type(find.byType(TextField), '5000');
    await tap(find.text('Valider la vente', skipOffstage: false));
    await waitFor(find.text('Vente enregistrée'));

    // Les écrans qui dépendent le plus du téléphone s'ouvrent sans erreur.
    for (final path in ['/jour', '/clients', '/rapports', '/reglages/imprimante']) {
      go(path);
      await pause();
      expect(tester.takeException(), isNull, reason: path);
    }
  });
}
