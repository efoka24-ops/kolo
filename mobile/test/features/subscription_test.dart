import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/router.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/app/theme.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/money/fcfa.dart';
import 'package:kolo/core/subscription/subscription_status.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/features/subscription/subscription_screen.dart';

const _owner = SessionData(
  deviceId: 'dev-1', token: 'jeton', userId: 'user-1', userName: 'Awa', shopId: 'shop-1',
  shopName: 'Épicerie Bello', role: 'owner', seriesPrefix: 'C01', defaultCustomerId: 'cust-0',
);

class _Api extends ApiClient {
  _Api(this.answer) : super(baseUrl: 'https://exemple.invalid/api/v1');
  Map<String, dynamic> Function() answer;
  final paths = <String>[];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query}) async {
    paths.add(path);
    return answer();
  }
}

void main() {
  test('date du Cameroun : UTC+1, le jour change à 23 h UTC', () {
    expect(cameroonDate(DateTime.utc(2026, 12, 24, 22, 59)), '2026-12-24');
    expect(cameroonDate(DateTime.utc(2026, 12, 24, 23, 0)), '2026-12-25');
  });

  test('état : l’échéance est incluse, bandeau à J-7, inconnue = ouvert', () {
    expect(const SubscriptionStatus(accessUntil: '2026-12-24', today: '2026-12-24').locked, isFalse);
    expect(const SubscriptionStatus(accessUntil: '2026-12-24', today: '2026-12-25').locked, isTrue);
    expect(const SubscriptionStatus(accessUntil: '2026-12-31', today: '2026-12-24').daysLeft, 7);
    expect(const SubscriptionStatus(accessUntil: '2026-12-31', today: '2026-12-24').warn, isTrue);
    expect(const SubscriptionStatus(accessUntil: '2027-01-01', today: '2026-12-24').warn, isFalse);
    expect(const SubscriptionStatus(accessUntil: null, today: '2026-12-24').locked, isFalse);
    // Délai de grâce : en retard, la caisse vend encore jusqu'au blocage.
    const late = SubscriptionStatus(accessUntil: '2026-12-20', blockedAfter: '2027-03-20', today: '2026-12-24');
    expect(late.locked, isFalse);
    expect(late.late, isTrue);
    expect(late.warn, isTrue);
    expect(late.daysBeforeBlock, 86);
    expect(const SubscriptionStatus(accessUntil: '2026-12-20', blockedAfter: '2027-03-20', today: '2027-03-21').locked, isTrue);
  });

  test('reculer l’horloge ne rouvre pas l’accès', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ChangeApplier(db).call({'entity': 'shop', 'data': {'id': 'shop-1', 'name': 'Bello', 'access_until': '2026-12-24', 'created_at': '2026-09-25T08:00:00Z'}});
    var now = DateTime.utc(2026, 12, 26, 9);
    final clock = SubscriptionClock(db, now: () => now);
    expect((await clock.status('shop-1')).locked, isTrue);
    for (final back in [const Duration(days: 1), const Duration(days: 30), const Duration(days: 365)]) {
      now = DateTime.utc(2026, 12, 26, 9).subtract(back);
      expect((await clock.status('shop-1')).locked, isTrue, reason: 'horloge reculée de ${back.inDays} j');
    }
  });

  test('l’heure du serveur vue à la synchro compte aussi', () async {
    final db = KoloDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ChangeApplier(db).call({'entity': 'shop', 'data': {'id': 'shop-1', 'name': 'Bello', 'access_until': '2026-12-24', 'created_at': '2026-09-25T08:00:00Z'}});
    await db.exec("INSERT INTO sync_state (key, value) VALUES ('server_time_seen', '2026-12-25T10:00:00.000Z')");
    final clock = SubscriptionClock(db, now: () => DateTime.utc(2026, 12, 1));
    expect((await clock.status('shop-1')).locked, isTrue);
  });

  test('routeur : impayé → seules les pages sûres restent ouvertes', () {
    expect(redirectFor(_owner, '/vendre', unpaid: true), '/abonnement');
    expect(redirectFor(_owner, '/jour', unpaid: true), '/abonnement');
    expect(redirectFor(_owner, '/stock/nouveau', unpaid: true), '/abonnement');
    expect(redirectFor(_owner, '/vendre/encaisser', unpaid: true), isNull, reason: 'la vente en cours se termine');
    expect(redirectFor(_owner, '/caisse/cloturer', unpaid: true), isNull);
    expect(redirectFor(_owner, '/reglages/support', unpaid: true), isNull, reason: 'on peut toujours écrire au support');
    expect(redirectFor(_owner, '/ventes/abc', unpaid: true), isNull);
    expect(redirectFor(_owner, '/abonnement', unpaid: true), isNull);
    expect(redirectFor(_owner, '/vendre'), isNull, reason: 'en règle : rien ne change');
    expect(redirectFor(_owner, '/abonnement'), isNull);
    expect(redirectFor(_owner.copyWith(hasPin: true), '/vendre', locked: true, unpaid: true), '/verrou', reason: 'le PIN passe d’abord');
  });

  Future<KoloDatabase> show(WidgetTester tester, _Api api, {SessionData session = _owner, String until = '2026-01-01'}) async {
    final db = KoloDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ChangeApplier(db).call({'entity': 'shop', 'data': {'id': 'shop-1', 'name': 'Bello', 'access_until': until, 'created_at': '2025-10-01T08:00:00Z'}});
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(api),
        sessionProvider.overrideWith(() => _FixedSession(session)),
      ],
      child: MaterialApp(theme: KoloTheme.light(), home: const SubscriptionScreen()),
    ));
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('propriétaire impayé : montant, comment payer, vérifier sans paiement', (tester) async {
    final api = _Api(() => {
          'state': 'unpaid', 'access_until': '2026-01-01', 'size_name': 'Moyenne boutique', 'monthly_fee_fcfa': 5000,
          'server_date': '2026-12-24', 'support_email': 'tru.partners@trugroup.cm', 'payments': <Object>[],
        });
    await show(tester, api);
    expect(find.text('Abonnement à renouveler'), findsOneWidget);
    expect(find.textContaining('Rien n’est perdu'), findsOneWidget);
    expect(find.text('${Fcfa.format(5000)} par mois'), findsOneWidget);
    expect(find.text('Moyenne boutique'), findsOneWidget);
    expect(api.paths, ['/subscription']);
    await tester.tap(find.text('J’ai payé, vérifier'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucun paiement enregistré'), findsOneWidget);
  });

  testWidgets('caissier : pas de montant, renvoi vers le propriétaire', (tester) async {
    final api = _Api(() => {'state': 'unpaid', 'access_until': '2026-01-01', 'monthly_fee_fcfa': 5000, 'server_date': '2026-12-24'});
    await show(tester, api, session: _owner.copyWith(role: 'cashier'));
    expect(find.textContaining('Contacte le propriétaire'), findsOneWidget);
    expect(find.textContaining(Fcfa.format(5000)), findsNothing);
  });

  testWidgets('paiement enregistré : « vérifier » met à jour l’échéance locale', (tester) async {
    var paid = false;
    final api = _Api(() => {
          'state': paid ? 'paid' : 'unpaid', 'access_until': paid ? '2099-01-31' : '2026-01-01', 'monthly_fee_fcfa': 3000, 'server_date': '2026-12-24',
          'payments': paid ? [{'date': '2026-12-24', 'months': 1, 'amount_fcfa': 3000, 'period_start': '2026-12-24', 'period_end': '2099-01-31'}] : <Object>[],
        });
    final db = await show(tester, api);
    paid = true;
    await tester.tap(find.text('J’ai payé, vérifier'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(await db.scalar("SELECT access_until FROM shops WHERE id = 'shop-1'"), '2099-01-31');
  });
}

class _FixedSession extends SessionNotifier {
  _FixedSession(this.value);
  final SessionData value;
  @override
  Future<SessionData> build() async => value;
}
