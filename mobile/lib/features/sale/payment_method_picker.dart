import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import 'mobile_money.dart';

/// Le téléphone a-t-il un réseau (Wi-Fi, données mobiles) ? Sans réseau, rien d'autre que le
/// mobile money n'est bloqué : la vente en espèces part plus tard avec la synchro (FR-047).
final onlineProvider = StreamProvider<bool>((ref) async* {
  final c = Connectivity();
  bool up(List<ConnectivityResult> r) => r.any((x) => x != ConnectivityResult.none);
  try {
    yield up(await c.checkConnectivity());
    yield* c.onConnectivityChanged.map(up);
  } catch (_) {
    // Plugin absent (tests) : on ne bloque rien sur une supposition.
    yield true;
  }
});

enum PayMethod { cash, mobileMoney, credit }

extension PayMethodLabel on PayMethod {
  String get label => switch (this) {
        PayMethod.cash => 'Espèces',
        PayMethod.mobileMoney => 'TRU GROUP Money',
        PayMethod.credit => 'Crédit',
      };

  /// Valeur du champ `method` des paiements (contrat de synchro).
  String get code => switch (this) {
        PayMethod.cash => 'cash',
        PayMethod.mobileMoney => 'mobile_money',
        PayMethod.credit => 'credit',
      };
}

class PaymentOption {
  const PaymentOption(this.enabled, [this.note]);
  final bool enabled;

  /// Pourquoi l'option est grisée, et quoi faire à la place.
  final String? note;
}

/// Règle d'accès à chaque moyen de paiement (T070). Le mobile money exige le réseau : hors ligne,
/// on le dit tout de suite et on renvoie vers les espèces (ou le crédit pour un client connu).
/// [mobileMoneyReady] : TRU GROUP Money ouvert par le serveur pour ce commerce.
PaymentOption optionFor(PayMethod m, {required bool online, bool mobileMoneyReady = false, bool creditReady = false}) => switch (m) {
      PayMethod.cash => const PaymentOption(true),
      PayMethod.mobileMoney when !online => PaymentOption(false,
          'Pas de réseau : TRU GROUP Money a besoin d’Internet. Encaisse en espèces${creditReady ? ' ou à crédit pour un client connu' : ''}.'),
      PayMethod.mobileMoney when !mobileMoneyReady => const PaymentOption(false, 'TRU GROUP Money n’est pas encore ouvert. Encaisse en espèces.'),
      PayMethod.mobileMoney => const PaymentOption(true),
      PayMethod.credit when !creditReady => const PaymentOption(false, 'La vente à crédit arrive avec les fiches clients.'),
      PayMethod.credit => const PaymentOption(true),
    };

/// Choix du moyen de paiement à l'encaissement.
class PaymentMethodPicker extends ConsumerWidget {
  const PaymentMethodPicker({super.key, required this.selected, required this.onChanged, this.creditReady = true});
  final PayMethod selected;
  final ValueChanged<PayMethod> onChanged;
  final bool creditReady;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineProvider).value ?? true;
    final mmReady = ref.watch(mobileMoneyEnabledProvider).value ?? false;
    final options = {for (final m in PayMethod.values) m: optionFor(m, online: online, mobileMoneyReady: mmReady, creditReady: creditReady)};
    final notes = {for (final o in options.values) ?o.note};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in options.entries)
          ChoiceChip(
            label: Text(e.key.label),
            selected: e.key == selected,
            onSelected: e.value.enabled ? (_) => onChanged(e.key) : null,
          ),
      ]),
      for (final n in notes)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(n, style: const TextStyle(color: KoloColors.muted, fontSize: 13)),
        ),
    ]);
  }
}
