import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/router.dart';
import 'package:kolo/app/session.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/core/auth/biometrics.dart';
import 'package:kolo/core/auth/pin_service.dart';
import 'package:kolo/core/db/database.dart';
import 'package:kolo/core/events/event_store.dart';
import 'package:kolo/core/sync/change_applier.dart';
import 'package:kolo/core/sync/sync_engine.dart';
import 'package:kolo/features/settings/devices_screen.dart';
import 'package:kolo/features/settings/team_service.dart';

class _Server implements SyncTransport {
  String? rejectWith;
  bool online = true;
  @override
  Future<Map<String, dynamic>> push(String deviceId, List<Map<String, Object?>> events) async {
    if (!online) throw ApiError(0, 'network', 'hors ligne');
    return {
      'acks': [for (final e in events) {'event_id': e['event_id'], 'status': rejectWith == null ? 'applied' : 'rejected', 'reason': ?rejectWith}]
    };
  }

  @override
  Future<Map<String, dynamic>> pull(String cursor, int limit) async {
    if (!online) throw ApiError(0, 'network', 'hors ligne');
    return {'changes': <Object>[], 'next_cursor': cursor, 'has_more': false};
  }
}

class _Finger implements Biometrics {
  bool present = true;
  bool match = true;
  int asked = 0;
  @override
  Future<bool> available() async => present;
  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return match;
  }
}

void main() {
  late KoloDatabase db;
  late EventStore events;
  late MemoryTokenVault vault;
  late DateTime now;
  const actor = Actor(deviceId: 'dev', shopId: 'shop', userId: 'bob');
  const bob = SessionData(deviceId: 'dev', token: 't-bob', userId: 'bob', userName: 'Bob', shopId: 'shop', role: 'cashier', seriesPrefix: 'C01');
  const awa = SessionData(deviceId: 'dev', token: 't-awa', userId: 'awa', userName: 'Awa', shopId: 'shop', role: 'owner', seriesPrefix: 'C01');

  setUp(() {
    db = KoloDatabase(NativeDatabase.memory());
    events = EventStore(db);
    vault = MemoryTokenVault();
    now = DateTime.utc(2026, 12, 17, 8);
  });
  tearDown(() => db.close());

  PinService service() => PinService(db, vault, events, iterations: 5, derive: (i) async => pbkdf2(i), clock: () => now);

  test('PBKDF2-HMAC-SHA256 conforme au vecteur connu', () {
    // Valeur calculée par hash_pbkdf2 de PHP, une autre implémentation.
    expect(pbkdf2((pin: 'password', salt: 'c2FsdA==', iterations: 2)), 'rk0Mla9rRtMtCt/5KPBt0CowP47zwlHf1uLYWpVHTEM=');
  });

  test('PIN : jamais en clair, 5 erreurs bloquent 15 minutes, échecs transmis', () async {
    final pins = service();
    await expectLater(pins.setPin('bob', '123'), throwsA(isA<PinError>()));
    await expectLater(pins.setPin('bob', '1111'), throwsA(isA<PinError>()));
    await expectLater(pins.setPin('bob', '1234'), throwsA(isA<PinError>()));
    await pins.setPin('bob', '4827');
    expect(vault.keys.values.single, isNot(contains('4827')));
    expect((await pins.verify(actor, '4827')).ok, isTrue);
    for (var i = 1; i <= 4; i++) {
      expect((await pins.verify(actor, '0000')).remaining, 5 - i);
    }
    expect((await pins.verify(actor, '0000')).lockedUntil, now.add(const Duration(minutes: 15)));
    expect((await pins.verify(actor, '4827')).ok, isFalse, reason: 'bloqué même avec le bon code');
    now = now.add(const Duration(minutes: 16));
    for (var i = 0; i < 5; i++) {
      await pins.verify(actor, '0000');
    }
    final sent = await db.rows("SELECT payload FROM local_events WHERE type = 'pin.failed' ORDER BY device_seq");
    expect(sent.length, 10);
    expect(sent.last['payload'], contains('"count":10'));
    expect(sent.join(), isNot(contains('4827')));
    now = now.add(const Duration(minutes: 16));
    expect((await pins.verify(actor, '4827')).ok, isTrue);
    expect((await pins.verify(actor, '0000')).remaining, 4, reason: 'le compteur repart après un succès');
  });

  test('empreinte : au choix de la personne, jamais pendant un blocage, retombe sur le PIN', () async {
    final finger = _Finger();
    final pins = PinService(db, vault, events, iterations: 5, derive: (i) async => pbkdf2(i), clock: () => now, biometrics: finger);
    await pins.setBiometrics('bob', true);
    expect(await pins.biometricsEnabled('bob'), isFalse, reason: 'pas de PIN, pas d’empreinte');
    await pins.setPin('bob', '4827');
    expect(await pins.biometricsEnabled('bob'), isTrue);
    expect(await pins.biometricsEnabled('awa'), isFalse, reason: 'chacun son choix');
    expect((await pins.verifyBiometrics(actor)).ok, isTrue);

    finger.match = false;
    expect((await pins.verifyBiometrics(actor)).ok, isFalse);
    expect(await db.rows("SELECT 1 FROM local_events WHERE type = 'pin.failed'"), isEmpty, reason: 'un doigt mal posé n’est pas un PIN faux');

    finger.match = true;
    for (var i = 0; i < 5; i++) {
      await pins.verify(actor, '0000');
    }
    final asked = finger.asked;
    final locked = await pins.verifyBiometrics(actor);
    expect(locked.ok, isFalse);
    expect(locked.lockedUntil, isNotNull);
    expect(finger.asked, asked, reason: 'le capteur n’est même pas sollicité pendant le blocage');

    now = now.add(const Duration(minutes: 16));
    expect((await pins.verifyBiometrics(actor)).ok, isTrue);
    finger.present = false;
    expect(await pins.biometricsEnabled('bob'), isFalse, reason: 'empreintes retirées du téléphone');
    finger.present = true;
    await pins.clear('bob');
    await pins.setPin('bob', '4827');
    expect(await pins.biometricsEnabled('bob'), isFalse, reason: 'effacer le PIN efface aussi le choix');
    expect(await pins.biometricsAvailable(), isTrue);
    expect(await service().biometricsAvailable(), isFalse, reason: 'sans lecteur');
  });

  test('deux personnes sur un téléphone, chacune son jeton ; une personne retirée disparaît', () async {
    final store = SessionStore(db, vault, () => 'dev');
    await service().setPin('awa', '4827');
    await store.save(awa);
    await service().setPin('bob', '9153');
    await store.save(bob);
    final persons = await store.persons('dev');
    expect({for (final p in persons) p.userName: p.token}, {'Awa': 't-awa', 'Bob': 't-bob'});
    expect((await store.load()).role, 'cashier');
    await store.forget('bob');
    expect((await store.persons('dev')).single.userName, 'Awa');
    expect(await service().hasPin('bob'), isFalse);
  });

  test('redirections : PIN obligatoire pour l’équipe, verrou, droits du caissier', () {
    final cashier = bob.copyWith(hasPin: true);
    expect(redirectFor(bob, '/jour'), '/pin');
    expect(redirectFor(bob, '/pin'), isNull);
    expect(redirectFor(awa, '/jour', locked: true), isNull, reason: 'propriétaire seul, sans PIN');
    expect(redirectFor(cashier, '/vendre', locked: true), '/verrou');
    expect(redirectFor(cashier, '/pin', locked: true), '/verrou');
    expect(redirectFor(cashier, '/activation', locked: true), isNull);
    expect(redirectFor(cashier, '/verrou'), '/jour');
    for (final p in ['/rapports', '/equipe', '/stock/nouveau', '/categories', '/appareils']) {
      expect(redirectFor(cashier, p), '/jour');
      expect(redirectFor(awa, p), isNull);
    }
  });

  test('appareils : depuis quand un téléphone n’a pas synchronisé', () {
    final at = DateTime.utc(2026, 12, 17, 8);
    expect(describeSync(null, at), 'Jamais synchronisé');
    expect(describeSync(at, at.add(const Duration(seconds: 20))), 'Synchronisé à l’instant');
    expect(describeSync(at, at.add(const Duration(minutes: 5))), 'Synchronisé il y a 5 min');
    expect(describeSync(at, at.add(const Duration(hours: 3))), 'Synchronisé il y a 3 h');
    expect(describeSync(at, at.add(const Duration(days: 2))), startsWith('Dernière synchro le 17/12 à '));
    expect(isLate(at, at.add(const Duration(hours: 23))), isFalse);
    expect(isLate(at, at.add(const Duration(hours: 25))), isTrue);
    expect(isLate(null, at), isTrue);
  });

  test('équipe : refus du serveur annulé sur le téléphone, réseau exigé', () async {
    final server = _Server();
    final team = TeamService(db, events, SyncEngine(db, server, deviceId: 'dev'), ApiClient(baseUrl: 'https://exemple.invalid'));
    const owner = Actor(deviceId: 'dev', shopId: 'shop', userId: 'awa');
    Future<String> add() => team.add(owner, name: 'Bob', msisdn: '+237670000002', role: 'cashier');

    server.rejectWith = 'Ce numéro a déjà un compte Kolo.';
    await expectLater(add(), throwsA(isA<TeamError>().having((e) => e.message, 'message', contains('déjà un compte'))));
    expect(await team.members('shop'), isEmpty);

    server.rejectWith = null;
    server.online = false;
    await expectLater(add(), throwsA(isA<TeamError>()));
    expect(await events.pendingCount(), 0, reason: 'rien n’est écrit hors ligne');

    server.online = true;
    final id = await add();
    expect((await team.members('shop')).single['name'], 'Bob');
    await team.setActive(owner, id, false);
    expect((await team.members('shop')).single['status'], 'disabled');
    await ChangeApplier(db).call({'entity': 'membership', 'data': {'id': id, 'user_id': (await team.members('shop')).single['user_id'], 'shop_id': 'shop', 'role': 'cashier', 'can_cancel_sales': '0', 'status': 'active', 'name': 'Bob'}});
    expect((await team.members('shop')).single['status'], 'active');
  });
}
