import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/api_client.dart';
import '../onboarding/onboarding_api.dart' show normalizeMsisdn;

/// TRU GROUP Money ouvert par le serveur (redescendu à chaque synchro) ; fermé tant qu'on ne sait pas.
final mobileMoneyEnabledProvider = FutureProvider<bool>((ref) async {
  ref.watch(dataVersionProvider);
  return (await ref.watch(databaseProvider).scalar("SELECT value FROM sync_state WHERE key = 'feature.mobile_money'")) == '1';
});

final mobileMoneyClientProvider = Provider<MobileMoneyClient>((ref) => ApiMobileMoneyClient(ref.watch(apiClientProvider)));

class MobileMoneyStatus {
  const MobileMoneyStatus(this.paymentId, this.status, {this.operatorRef, this.message, this.late = false});
  final String paymentId;
  final String status; // pending | confirmed | failed | expired | refunded
  final String? operatorRef;
  final String? message;
  final bool late;

  bool get done => status != 'pending';

  static MobileMoneyStatus from(Map<String, dynamic> j) => MobileMoneyStatus(
    j['payment_id'] as String,
    j['status'] as String,
    operatorRef: j['operator_ref'] as String?,
    message: j['message'] as String?,
    late: j['late'] == true,
  );
}

/// Ce dont l'écran a besoin du serveur (remplaçable en test).
abstract class MobileMoneyClient {
  Future<MobileMoneyStatus> request({required String paymentId, required String saleId, required String msisdn, required int amount});
  Future<MobileMoneyStatus> status(String paymentId);
}

class ApiMobileMoneyClient implements MobileMoneyClient {
  ApiMobileMoneyClient(this.api);
  final ApiClient api;

  @override
  Future<MobileMoneyStatus> request({required String paymentId, required String saleId, required String msisdn, required int amount}) async =>
      MobileMoneyStatus.from(await api.post('/payments/mobile-money', {'payment_id': paymentId, 'sale_id': saleId, 'msisdn': msisdn, 'amount': amount}));

  @override
  Future<MobileMoneyStatus> status(String paymentId) async => MobileMoneyStatus.from(await api.get('/payments/$paymentId'));
}

class MobileMoneyError implements Exception {
  MobileMoneyError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Une demande USSD push suivie jusqu'à la réponse de l'opérateur (US16, FR-029).
/// La vente n'est validée qu'à la confirmation ; un refus ou une expiration laisse relancer ou basculer.
class MobileMoneyFlow {
  MobileMoneyFlow(this.client, {this.interval = const Duration(seconds: 2), this.timeout = const Duration(seconds: 190)});
  final MobileMoneyClient client;
  final Duration interval;
  final Duration timeout;

  /// Numéro camerounais normalisé, ou erreur : un numéro mal formé n'est jamais envoyé.
  static String checkMsisdn(String input) {
    final m = normalizeMsisdn(input);
    if (m == null) throw MobileMoneyError('Numéro invalide : 9 chiffres, par exemple 6 70 00 00 00.');
    return m;
  }

  /// Envoie la demande puis interroge le statut. [onUpdate] reçoit chaque étape.
  Future<MobileMoneyStatus> run({
    required String paymentId,
    required String saleId,
    required String msisdn,
    required int amount,
    void Function(MobileMoneyStatus)? onUpdate,
    bool Function()? cancelled,
  }) async {
    var s = await client.request(paymentId: paymentId, saleId: saleId, msisdn: checkMsisdn(msisdn), amount: amount);
    onUpdate?.call(s);
    final until = DateTime.now().add(timeout);
    while (!s.done && DateTime.now().isBefore(until) && !(cancelled?.call() ?? false)) {
      await Future<void>.delayed(interval);
      try {
        s = await client.status(paymentId);
      } on ApiError catch (e) {
        if (e.status != 0) rethrow; // réseau coupé un instant : on réessaie au tour suivant
      }
      onUpdate?.call(s);
    }
    return s;
  }

  /// Ce que le caissier lit pour chaque issue.
  static String label(MobileMoneyStatus s) => switch (s.status) {
    'pending' => 'Le client valide sur son téléphone avec son code secret…',
    'confirmed' => 'Paiement reçu${s.operatorRef == null ? '' : ' (réf. ${s.operatorRef})'}.',
    'failed' => 'Paiement refusé${s.message == null ? '' : ' : ${s.message}'}. Relance ou encaisse en espèces.',
    'expired' => 'Pas de réponse du client. Relance ou encaisse en espèces.',
    _ => 'Paiement ${s.status}.',
  };
}

final mobileMoneyFlowProvider = Provider<MobileMoneyFlow>((ref) => MobileMoneyFlow(ref.watch(mobileMoneyClientProvider)));

/// Message à afficher quand la demande n'a pas pu partir.
String mobileMoneyErrorText(Object e) => switch (e) {
  MobileMoneyError(:final message) => message,
  ApiError(status: 0) => 'Pas de réseau : TRU GROUP Money a besoin d’Internet. Encaisse en espèces.',
  ApiError(code: 'mobile_money_unavailable') => 'TRU GROUP Money est momentanément indisponible. Encaisse en espèces.',
  ApiError(:final message) => message,
  _ => 'La demande n’a pas pu partir. Réessaie ou encaisse en espèces.',
};
