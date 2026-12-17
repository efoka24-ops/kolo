import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/router.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/auth/pin_service.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/main.dart';

const _ready = SessionData(
  deviceId: 'dev-1', token: 'jeton', userId: 'user-1', userName: 'Awa', shopId: 'shop-1',
  shopName: 'Épicerie Bello', role: 'owner', seriesPrefix: 'C01', defaultCustomerId: 'cust-0',
);

void main() {
  late KoloDatabase db;

  Future<void> start(WidgetTester tester, {SessionData? session, String? pin}) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'CM')];
    tester.platformDispatcher.localeTestValue = const Locale('fr', 'CM');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    db = KoloDatabase(NativeDatabase.memory());
    final vault = MemoryTokenVault()..value = session?.token;
    final pins = PinService(db, vault, EventStore(db), iterations: 3, derive: (i) async => pbkdf2(i));
    if (pin != null) await pins.setPin(session!.userId!, pin);
    if (session != null) {
      await db.exec("INSERT INTO sync_state (key, value) VALUES ('device_id', ?)", [session.deviceId]);
      await SessionStore(db, vault, () => 'x').save(session);
      await db.insertRow('customers', {'id': 'cust-0', 'shop_id': 'shop-1', 'name': 'Client divers', 'is_default': 1, 'updated_at': 'x'});
    }
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), tokenVaultProvider.overrideWithValue(vault), pinServiceProvider.overrideWithValue(pins)],
      child: const KoloApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await db.close();
    await tester.pump(const Duration(seconds: 1));
  }

  test('redirections selon la session', () {
    const none = SessionData(deviceId: 'd');
    const noShop = SessionData(deviceId: 'd', token: 't', userId: 'u');
    expect(redirectFor(none, '/jour'), '/bienvenue');
    expect(redirectFor(none, '/inscription'), isNull);
    expect(redirectFor(noShop, '/jour'), '/commerce');
    expect(redirectFor(_ready, '/bienvenue'), '/jour');
    expect(redirectFor(_ready, '/stock'), isNull);
  });

  testWidgets('sans compte : écran de bienvenue', (tester) async {
    await start(tester);
    expect(find.text('Créer mon compte'), findsOneWidget);
    await tester.tap(find.text('Créer mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(find.text('Indique ton nom.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('produit, ouverture de caisse, vente, clôture : tout à l’écran', (tester) async {
    await start(tester, session: _ready);
    expect(find.text('Crée ton premier produit'), findsOneWidget);

    await tester.tap(find.text('+ Produit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nom du produit'), 'Riz 1 kg');
    await tester.enterText(find.widgetWithText(TextField, 'Prix de vente'), '1200');
    await tester.enterText(find.widgetWithText(TextField, 'Stock initial'), '20');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ouvrir la caisse'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '50000');
    await tester.tap(find.widgetWithText(FilledButton, 'Ouvrir la caisse'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Vendre'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riz 1 kg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riz 1 kg').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Encaisser'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '5000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider la vente'));
    await tester.pumpAndSettle();
    expect(find.text('Ticket C01-000001'), findsOneWidget);
    expect(find.text('2 600 F'), findsOneWidget);
    await tester.tap(find.text('Nouvelle vente').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Jour'));
    await tester.pumpAndSettle();
    expect(find.text('2 400 F'), findsWidgets);
    await tester.ensureVisible(find.text('Clôturer la caisse'));
    await tester.tap(find.text('Clôturer la caisse'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '52400');
    await tester.pumpAndSettle();
    expect(find.text('La caisse tombe juste.'), findsOneWidget);
    await tester.ensureVisible(find.text('Clôturer'));
    await tester.tap(find.text('Clôturer'));
    await tester.pumpAndSettle();
    expect(find.text('Caisse clôturée'), findsOneWidget);
    expect(await db.scalar('SELECT COUNT(*) FROM local_events'), 4);
    await stop(tester);
  });

  testWidgets('caissier : verrou au démarrage, PIN, puis seulement ses écrans', (tester) async {
    final cashier = SessionData(
      deviceId: 'dev-1', token: 'jeton', userId: 'user-2', userName: 'Bob', shopId: 'shop-1',
      shopName: 'Épicerie Bello', role: 'cashier', seriesPrefix: 'C01',
    );
    await start(tester, session: cashier, pin: '4827');
    expect(find.text('Qui tient la caisse ?'), findsOneWidget);
    Future<void> type(String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.widgetWithText(OutlinedButton, d));
        await tester.pumpAndSettle();
      }
    }

    await type('4820');
    expect(find.text('PIN incorrect. Encore 4 essais.'), findsOneWidget);
    await type('4827');
    expect(find.text('Mes ventes du jour'), findsOneWidget);
    expect(find.text('Rapports'), findsNothing);
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    expect(find.text('Équipe'), findsNothing);
    // Cinq minutes sans toucher l'écran.
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Qui tient la caisse ?'), findsOneWidget);
    await stop(tester);
  });
}
