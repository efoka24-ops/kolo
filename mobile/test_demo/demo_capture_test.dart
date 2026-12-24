// Captures de la page « Voir la démo » du site (server/templates/site/demo.html.twig).
// Les vrais écrans de l'application, avec des données fictives (Boutique Awa), rendus sur ce poste.
// Lancer : flutter test test_demo/demo_capture_test.dart --update-goldens
// puis : uv run --no-project --with pillow python ../deploy/demo-images.py
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/auth/pin_service.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/subscription/subscription_status.dart';
import 'package:kolo/features/catalog/catalog_service.dart';
import 'package:kolo/features/onboarding/onboarding_screens.dart';
import 'package:kolo/features/subscription/subscription_screen.dart';
import 'package:kolo/main.dart';

const _shop = 'a0000000-0000-4000-8000-0000000000de';
const _owner = 'b0000000-0000-4000-8000-0000000000de';
const _device = 'd0000000-0000-4000-8000-0000000000de';
const _session = SessionData(
  deviceId: _device, token: 'jeton-demo', userId: _owner, userName: 'Awa', shopId: _shop,
  shopName: 'Boutique Awa', role: 'owner', seriesPrefix: 'C01', defaultCustomerId: 'c0000000-0000-4000-8000-0000000000de',
);

Future<void> _fonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  final material = '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/flutter'}/bin/cache/artifacts/material_fonts';
  await load('Bricolage', ['assets/fonts/BricolageGrotesque.ttf']);
  await load('Instrument', ['assets/fonts/InstrumentSans.ttf']);
  await load('MaterialIcons', ['$material/materialicons-regular.otf']);
  await load('Roboto', ['$material/roboto-regular.ttf', '$material/roboto-medium.ttf', '$material/roboto-bold.ttf']);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(_fonts);

  late KoloDatabase db;

  Future<void> start(WidgetTester tester, {SessionData? session, Future<void> Function()? seed}) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'CM')];
    tester.platformDispatcher.localeTestValue = const Locale('fr', 'CM');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    db = KoloDatabase(NativeDatabase.memory());
    final vault = MemoryTokenVault()..value = session?.token;
    final pins = PinService(db, vault, EventStore(db), iterations: 3, derive: (i) async => pbkdf2(i));
    if (session != null) {
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [session.deviceId]);
      await SessionStore(db, vault, () => 'x').save(session);
    }
    if (seed != null) await tester.runAsync(seed);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db), tokenVaultProvider.overrideWithValue(vault), pinServiceProvider.overrideWithValue(pins),
        // Réponse fictive du serveur pour l'écran « Mon abonnement » (essai gratuit en cours).
        subscriptionDetailsProvider.overrideWith((ref) async => {
              'state': 'trial', 'size': 'petite', 'size_name': 'Petite boutique', 'monthly_fee_fcfa': 3000,
              'support_email': 'tru.partners@trugroup.cm', 'payments': <Object>[],
            }),
      ],
      child: const KoloApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await db.close();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    debugDisableShadows = false; // vraies ombres (le mode test les dessine en noir)
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await expectLater(find.byType(KoloApp), matchesGoldenFile('shots/$name.png'));
    debugDisableShadows = true;
  }

  void go(WidgetTester tester, String path, {Object? extra}) =>
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path, extra: extra);

  void push(WidgetTester tester, String path, {Object? extra}) =>
      GoRouter.of(tester.element(find.byType(Scaffold).first)).push(path, extra: extra);

  testWidgets('1 à 3 : inscription', (tester) async {
    await start(tester);
    await shot(tester, '01-bienvenue');
    await tester.tap(find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Ton nom'), 'Awa Mballa');
    await tester.enterText(find.widgetWithText(TextFormField, 'Ton e-mail'), 'awa.boutique@exemple.cm');
    await tester.enterText(find.widgetWithText(TextFormField, 'Ton numéro'), '6 99 00 00 00');
    await tester.enterText(find.widgetWithText(TextFormField, 'Mot de passe (8 caractères au moins)'), 'demo-demo-1');
    await shot(tester, '02-inscription');
    push(tester, '/confirmation', extra: const PendingAuth(
        purpose: 'signup', challengeId: 'demo', code: '482 913', email: 'awa.boutique@exemple.cm', password: 'x', name: 'Awa Mballa'));
    await shot(tester, '03-code');
    await stop(tester);
  });

  testWidgets('4 : le commerce', (tester) async {
    await start(tester, session: const SessionData(deviceId: _device, token: 'jeton-demo', userId: _owner, userName: 'Awa'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom de la boutique'), 'Boutique Awa');
    await tester.enterText(find.widgetWithText(TextFormField, 'Adresse (quartier, ville)'), 'Marché Mokolo, Yaoundé');
    await shot(tester, '04-commerce');
    await stop(tester);
  });

  testWidgets('5 à 12 : une journée de caisse', (tester) async {
    final today = cameroonDate(DateTime.now());
    String inDays(int d) => cameroonDate(DateTime.now().add(Duration(days: d)));
    await start(tester, session: _session, seed: () async {
      await db.insertRow('customers', {'id': _session.defaultCustomerId, 'shop_id': _shop, 'name': 'Client divers', 'is_default': 1, 'updated_at': 'x'});
      await db.upsertRow('shops', {
        'id': _shop, 'name': 'Boutique Awa', 'address': 'Marché Mokolo, Yaoundé', 'sector': 'grocery', 'locale': 'fr', 'status': 'active',
        'plan_code': 'petite', 'updated_at': 'x', 'access_until': inDays(83), 'blocked_after': inDays(173), 'monthly_fee_fcfa': 3000,
      });
      final catalog = CatalogService(db, EventStore(db));
      const actor = Actor(deviceId: _device, shopId: _shop, userId: _owner);
      final food = await catalog.upsertCategory(actor, name: 'Épicerie', color: '#14804F');
      final drinks = await catalog.upsertCategory(actor, name: 'Boissons', color: '#2F6FD0');
      final home = await catalog.upsertCategory(actor, name: 'Maison', color: '#E8A33D');
      for (final (name, price, cat, stock) in [
        ('Riz parfumé 1 kg', 1200, food, '24'), ('Huile végétale 1 L', 1500, food, '12'), ('Sucre en morceaux', 800, food, '30'),
        ('Spaghetti 500 g', 450, food, '40'), ('Lait en poudre 400 g', 2500, food, '4'), ('Eau minérale 1,5 L', 400, drinks, '48'),
        ('Jus d’orange 1 L', 1000, drinks, '10'), ('Savon de ménage', 300, home, '60'),
      ]) {
        await catalog.createProduct(actor, name: name, salePrice: price, categoryId: cat, initialStock: stock, alertThreshold: '5');
      }
    });
    expect(today, isNotEmpty);

    go(tester, '/stock');
    await shot(tester, '05-produits');
    push(tester, '/stock/nouveau');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nom du produit'), 'Tomate concentrée 400 g');
    await tester.enterText(find.widgetWithText(TextField, 'Prix de vente'), '650');
    await tester.enterText(find.widgetWithText(TextField, 'Stock initial'), '18');
    await shot(tester, '06-nouveau-produit');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    go(tester, '/jour');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouvrir la caisse').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '50000');
    await shot(tester, '07-ouvrir-caisse');
    await tester.tap(find.widgetWithText(FilledButton, 'Ouvrir la caisse'));
    await tester.pumpAndSettle();

    // Deux ventes rapides, puis la vente montrée.
    Future<void> sell(List<String> items, String given, {bool capture = false}) async {
      go(tester, '/vendre');
      await tester.pumpAndSettle();
      if (find.text('Tout').evaluate().isNotEmpty) {
        await tester.tap(find.text('Tout').first);
        await tester.pumpAndSettle();
      }
      for (final i in items) {
        if (find.text(i).evaluate().isEmpty) {
          fail('Introuvable « $i » ; à l’écran : ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().join(' | ')}');
        }
        await tester.tap(find.text(i).first);
        await tester.pumpAndSettle();
      }
      if (capture) await shot(tester, '08-vente');
      await tester.tap(find.textContaining('Encaisser'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), given);
      await tester.pumpAndSettle();
      if (capture) await shot(tester, '09-encaisser');
      await tester.tap(find.text('Valider la vente'));
      await tester.pumpAndSettle();
      if (capture) await shot(tester, '10-ticket');
      await tester.tap(find.text('Nouvelle vente').last);
      await tester.pumpAndSettle();
    }

    await sell(['Eau minérale 1,5 L', 'Eau minérale 1,5 L', 'Savon de ménage'], '1100');
    await sell(['Jus d’orange 1 L', 'Savon de ménage'], '2000');
    await sell(['Riz parfumé 1 kg', 'Riz parfumé 1 kg', 'Huile végétale 1 L', 'Jus d’orange 1 L'], '5000', capture: true);

    go(tester, '/jour');
    await shot(tester, '11-jour');
    push(tester, '/caisse/cloturer');
    await tester.pumpAndSettle();
    final theoretical = 50000 + 1100 + 1300 + 4900;
    await tester.enterText(find.byType(TextField), '$theoretical');
    await tester.pumpAndSettle();
    await shot(tester, '12-cloture');

    push(tester, '/abonnement');
    await shot(tester, '13-abonnement');
    await stop(tester);
  });
}
