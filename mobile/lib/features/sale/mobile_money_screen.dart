import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'mobile_money.dart';

/// Encaissement TRU GROUP Money d'un montant (US16, T129) : numéro du client, demande USSD push,
/// attente de sa validation, refus ou expiration avec relance ou bascule en espèces.
/// [onConfirmed] reçoit le paiement confirmé ; la vente n'est validée qu'à ce moment-là.
class MobileMoneyPanel extends ConsumerStatefulWidget {
  const MobileMoneyPanel({super.key, required this.amount, required this.saleId, required this.onConfirmed, this.onCash});
  final int amount;
  final String saleId;
  final ValueChanged<MobileMoneyStatus> onConfirmed;
  final VoidCallback? onCash;

  @override
  ConsumerState<MobileMoneyPanel> createState() => _MobileMoneyPanelState();
}

class _MobileMoneyPanelState extends ConsumerState<MobileMoneyPanel> {
  final _phone = TextEditingController();
  MobileMoneyStatus? _status;
  bool _busy = false;
  bool _gone = false;
  String? _error;

  @override
  void dispose() {
    _gone = true;
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      // Un nouvel identifiant à chaque tentative : un refus n'empêche pas de relancer.
      final s = await ref
          .read(mobileMoneyFlowProvider)
          .run(
            paymentId: ref.read(eventStoreProvider).newId(),
            saleId: widget.saleId,
            msisdn: _phone.text,
            amount: widget.amount,
            onUpdate: (s) {
              if (!_gone) setState(() => _status = s);
            },
            cancelled: () => _gone,
          );
      if (_gone) return;
      setState(() => _status = s.status == 'pending' ? MobileMoneyStatus(s.paymentId, 'expired') : s);
      if (s.status == 'confirmed') widget.onConfirmed(s);
    } catch (e) {
      if (!_gone) setState(() => _error = mobileMoneyErrorText(e));
    } finally {
      if (!_gone) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final waiting = _busy && (s == null || s.status == 'pending');
    final failed = s != null && (s.status == 'failed' || s.status == 'expired');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _phone,
          enabled: !_busy && s?.status != 'confirmed',
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 +]'))],
          decoration: const InputDecoration(labelText: 'Numéro du client', prefixText: '+237 ', hintText: '6 70 00 00 00'),
        ),
        const SizedBox(height: 12),
        if (s != null)
          Container(
            key: const Key('mm-status'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: s.status == 'confirmed' ? KoloColors.mint : (failed ? KoloColors.dangerSoft : KoloColors.soft),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                if (waiting)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                Expanded(
                  child: Text(MobileMoneyFlow.label(s), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ErrorNote(_error),
        const SizedBox(height: 12),
        if (s?.status != 'confirmed')
          BusyButton(
            label: failed ? 'Relancer la demande' : 'Demander ${Fcfa.format(widget.amount)}',
            busy: _busy,
            onPressed: widget.amount > 0 ? _send : null,
          ),
        if (widget.onCash != null && s?.status != 'confirmed' && (failed || _error != null)) ...[
          const SizedBox(height: 8),
          OutlinedButton(onPressed: widget.onCash, child: const Text('Encaisser en espèces')),
        ],
      ],
    );
  }
}
