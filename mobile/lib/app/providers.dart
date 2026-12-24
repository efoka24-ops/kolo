import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/auth/biometrics.dart';
import '../core/auth/pin_service.dart';
import '../core/db/database.dart';
import '../core/events/event_store.dart';
import '../core/sync/change_applier.dart';
import '../core/sync/sync_engine.dart';
import '../features/cash_session/cash_session_service.dart';
import '../features/catalog/catalog_service.dart';
import '../features/catalog/stock_service.dart';
import '../features/customers/customer_service.dart';
import '../features/customers/loyalty_service.dart';
import '../features/customers/repayment_service.dart';
import '../features/dashboard/alert_service.dart';
import '../features/dashboard/dashboard_queries.dart';
import '../features/sale/cancel_sale_service.dart';
import '../features/sale/sale_service.dart';
import 'session.dart';

/// Adresse de l'API : surchargeable à la construction (--dart-define=KOLO_API=…).
const apiBaseUrl = String.fromEnvironment('KOLO_API', defaultValue: 'https://kolo.trugroup.cm/api/v1');

final databaseProvider = Provider<KoloDatabase>((ref) {
  final db = KoloDatabase(driftDatabase(name: 'kolo'));
  ref.onDispose(db.close);
  return db;
});

final tokenVaultProvider = Provider<TokenVault>((ref) => SecureTokenVault());
final eventStoreProvider = Provider((ref) => EventStore(ref.watch(databaseProvider)));
final sessionStoreProvider =
    Provider((ref) => SessionStore(ref.watch(databaseProvider), ref.watch(tokenVaultProvider), ref.watch(eventStoreProvider).newId));

final catalogServiceProvider = Provider((ref) => CatalogService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final cashSessionServiceProvider = Provider((ref) => CashSessionService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final saleServiceProvider = Provider((ref) => SaleService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final stockServiceProvider = Provider((ref) => StockService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final alertServiceProvider = Provider((ref) => AlertService(ref.watch(databaseProvider), ref.watch(eventStoreProvider), ref.watch(stockServiceProvider)));
final cancelSaleServiceProvider = Provider((ref) => CancelSaleService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final discountServiceProvider = Provider((ref) => DiscountService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final customerServiceProvider = Provider((ref) => CustomerService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final repaymentServiceProvider = Provider((ref) => RepaymentService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final loyaltyServiceProvider = Provider((ref) => LoyaltyService(ref.watch(databaseProvider), ref.watch(eventStoreProvider)));
final dashboardQueriesProvider = Provider((ref) => DashboardQueries(ref.watch(databaseProvider)));

/// Session courante ; null tant qu'elle n'est pas chargée.
class SessionNotifier extends AsyncNotifier<SessionData> {
  @override
  Future<SessionData> build() => ref.watch(sessionStoreProvider).load();

  Future<void> save(SessionData Function(SessionData) change) async {
    final next = change(state.requireValue);
    await ref.read(sessionStoreProvider).save(next);
    state = AsyncData(next);
  }

  /// Passe la caisse à une autre personne déjà activée sur ce téléphone.
  Future<void> switchTo(SessionData person) => save((_) => person);

  /// Accès retiré par le propriétaire : la personne disparaît de ce téléphone.
  Future<void> forgetCurrent() async {
    final s = state.requireValue;
    if (s.userId == null) return;
    final store = ref.read(sessionStoreProvider);
    await store.forget(s.userId!);
    final others = await store.persons(s.deviceId);
    ref.read(appLockProvider.notifier).lock();
    await save((_) => others.where((p) => p.hasPin).firstOrNull ?? SessionData(deviceId: s.deviceId));
  }
}

/// Écran verrouillé : vrai au démarrage et après 5 minutes sans toucher l'écran (FR-007).
/// Sans effet tant que la personne n'a pas de PIN.
class AppLock extends Notifier<bool> {
  @override
  bool build() => true;
  void lock() => state = true;
  void unlock() => state = false;
}

final appLockProvider = NotifierProvider<AppLock, bool>(AppLock.new);

final biometricsProvider = Provider<Biometrics>((ref) => DeviceBiometrics());
final pinServiceProvider = Provider((ref) => PinService(ref.watch(databaseProvider), ref.watch(tokenVaultProvider), ref.watch(eventStoreProvider), biometrics: ref.watch(biometricsProvider)));

final sessionProvider = AsyncNotifierProvider<SessionNotifier, SessionData>(SessionNotifier.new);

final apiClientProvider = Provider<ApiClient>((ref) {
  final session = ref.watch(sessionProvider).value;
  return ApiClient(baseUrl: apiBaseUrl, token: session?.token);
});

final syncEngineProvider = Provider<SyncEngine?>((ref) {
  final session = ref.watch(sessionProvider).value;
  if (session == null || !session.ready) return null;
  final db = ref.watch(databaseProvider);
  return SyncEngine(db, ApiSyncTransport(ref.watch(apiClientProvider)), deviceId: session.deviceId, applyChange: ChangeApplier(db).call);
});

/// L'acteur courant pour écrire des événements (null si pas de commerce).
Actor? actorOf(SessionData? s, {String? sessionId}) =>
    s == null || !s.ready ? null : Actor(deviceId: s.deviceId, shopId: s.shopId!, userId: s.userId!, sessionId: sessionId);

/// Signal de rafraîchissement des écrans après une écriture locale ou une synchro.
final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

class DataVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}
