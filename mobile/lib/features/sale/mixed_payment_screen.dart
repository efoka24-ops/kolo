import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import '../cash_session/cash_session_screens.dart';
import '../customers/customer_service.dart';
import 'customer_picker.dart';
import 'mobile_money.dart';
import 'mobile_money_screen.dart';
import 'payment_method_picker.dart';
import 'sale_screens.dart';
import 'sale_service.dart';

/// Répartition d'un total entre espèces, TRU GROUP Money et crédit (US17, FR-030).
class MixedSplit {
  const MixedSplit({this.cash = 0, this.mobileMoney = 0, this.credit = 0});
  final int cash;
  final int mobileMoney;
  final int credit;

  int get sum => cash + mobileMoney + credit;
  int get parts => [cash, mobileMoney, credit].where((v) => v > 0).length;

  /// Ce qui empêche de valider, ou null.
  String? problem(int total, {Map<String, Object?>? customer, bool mobileMoneyOpen = true}) {
    if (cash < 0 || mobileMoney < 0 || credit < 0) return 'Un montant ne peut pas être négatif.';
    if (sum < total) return 'Il manque ${Fcfa.format(total - sum)}.';
    if (sum > total) return 'Trop réparti : ${Fcfa.format(sum - total)} de plus que le total.';
    if (mobileMoney > 0 && !mobileMoneyOpen) return 'TRU GROUP Money n’est pas disponible : répartis entre espèces et crédit.';
    if (credit > 0) return CustomerService.creditRefusal(customer, credit);
    return null;
  }

  /// Lignes de paiement de la vente ; la part mobile money porte la confirmation de l'opérateur.
  List<PaymentInput> payments({MobileMoneyStatus? confirmed}) => [
    if (cash > 0) PaymentInput('cash', cash),
    if (mobileMoney > 0) PaymentInput('mobile_money', mobileMoney, id: confirmed?.paymentId, operatorRef: confirmed?.operatorRef, status: confirmed?.status),
    if (credit > 0) PaymentInput('credit', credit),
  ];
}

/// Paiement mixte (T131). La vente reste en attente (rien n'est enregistré, la part espèces n'est pas
/// comptée) tant que la part TRU GROUP Money n'est pas confirmée ; seule la part crédit augmente l'encours.
/// Rend le ticket [SaleReceipt] à l'écran d'encaissement.
class MixedPaymentScreen extends ConsumerStatefulWidget {
  const MixedPaymentScreen({super.key});
  @override
  ConsumerState<MixedPaymentScreen> createState() => _MixedPaymentScreenState();
}

class _MixedPaymentScreenState extends ConsumerState<MixedPaymentScreen> {
  final _cash = TextEditingController();
  final _mm = TextEditingController();
  final _credit = TextEditingController();
  late final String _saleId = ref.read(eventStoreProvider).newId();
  MobileMoneyStatus? _confirmed;
  bool _busy = false;
  String? _error;

  MixedSplit get _split => MixedSplit(cash: parseAmount(_cash.text), mobileMoney: parseAmount(_mm.text), credit: parseAmount(_credit.text));

  Future<void> _validate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final open = await ref.read(openSessionProvider.future);
      final cart = ref.read(cartProvider);
      cart.customerId ??=
          s.defaultCustomerId ??
          await ref.read(databaseProvider).scalar('SELECT id FROM customers WHERE shop_id = ? AND is_default = 1', [s.shopId]) as String?;
      final actor = actorOf(s, sessionId: open!['id'] as String)!;
      final split = _split;
      final r = await ref
          .read(saleServiceProvider)
          .validate(
            actor,
            cart,
            seriesPrefix: s.seriesPrefix!,
            payments: split.payments(confirmed: _confirmed),
            received: split.cash > 0 ? split.cash : null,
            saleId: _saleId,
          );
      ref.read(cartProvider.notifier).touch((c) => c.clear());
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop(r);
    } on SaleError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _amount(String label, TextEditingController c, {bool enabled = true}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      enabled: enabled,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: KoloTheme.amount(22),
      decoration: InputDecoration(labelText: label, suffixText: 'F'),
      onChanged: (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final online = ref.watch(onlineProvider).value ?? true;
    final mmOpen = online && (ref.watch(mobileMoneyEnabledProvider).value ?? false);
    final customer = ref.watch(cartCustomerProvider).value?.$1;
    final split = _split;
    final problem = split.problem(cart.total, customer: customer, mobileMoneyOpen: mmOpen);
    final locked = _confirmed != null; // montants figés une fois l'argent reçu
    final needsMm = split.mobileMoney > 0 && _confirmed == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Paiement mixte')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Total à payer', style: TextStyle(color: KoloColors.muted)),
          Text(Fcfa.format(cart.total), style: KoloTheme.amount(32)),
          const SizedBox(height: 16),
          _amount('Espèces', _cash, enabled: !locked),
          _amount('TRU GROUP Money', _mm, enabled: !locked && mmOpen),
          if (!mmOpen)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('TRU GROUP Money indisponible ici : espèces et crédit seulement.', style: TextStyle(color: KoloColors.muted)),
            ),
          _amount('Crédit', _credit, enabled: !locked),
          if (split.credit > 0) const CartCustomerRow(),
          if (split.sum > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                problem ?? 'Réparti : ${Fcfa.format(split.sum)} en ${split.parts} paiement${split.parts > 1 ? 's' : ''}.',
                style: TextStyle(fontWeight: FontWeight.w700, color: problem == null ? KoloColors.forest : KoloColors.danger),
              ),
            ),
          if (problem == null && needsMm) ...[
            const SizedBox(height: 8),
            const Text('Encaisse d’abord la part TRU GROUP Money : la vente attend sa confirmation.', style: TextStyle(color: KoloColors.muted)),
            const SizedBox(height: 8),
            MobileMoneyPanel(amount: split.mobileMoney, saleId: _saleId, onConfirmed: (s) => setState(() => _confirmed = s)),
          ],
          ErrorNote(_error),
          const SizedBox(height: 16),
          BusyButton(label: 'Valider la vente', busy: _busy, onPressed: cart.isEmpty || problem != null || needsMm ? null : _validate),
        ],
      ),
    );
  }
}
