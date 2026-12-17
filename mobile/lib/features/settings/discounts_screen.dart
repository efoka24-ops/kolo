import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import '../cash_session/cash_session_screens.dart';
import '../sale/sale_service.dart';

final discountsProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return s.shopId == null ? const [] : ref.watch(discountServiceProvider).active(s.shopId!);
});

/// Remises que les caissiers peuvent appliquer sans autorisation (FR-026). Réservé au gérant.
class DiscountsScreen extends ConsumerStatefulWidget {
  const DiscountsScreen({super.key});
  @override
  ConsumerState<DiscountsScreen> createState() => _DiscountsScreenState();
}

class _DiscountsScreenState extends ConsumerState<DiscountsScreen> {
  final _label = TextEditingController();
  final _amount = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    try {
      await ref.read(discountServiceProvider).add(actorOf(ref.read(sessionProvider).requireValue)!, label: _label.text, amount: parseAmount(_amount.text));
      ref.read(dataVersionProvider.notifier).bump();
      if (!mounted) return;
      _label.clear();
      _amount.clear();
      setState(() => _error = null);
    } on SaleError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _remove(Map<String, Object?> d) async {
    await ref.read(discountServiceProvider).remove(actorOf(ref.read(sessionProvider).requireValue)!, d);
    ref.read(dataVersionProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(discountsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Remises')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Les caissiers pourront appliquer ces remises sans te demander.', style: TextStyle(color: KoloColors.muted)),
        const SizedBox(height: 12),
        for (final d in list)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(d['label'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(Fcfa.format(d['amount'] as int)),
              trailing: IconButton(tooltip: 'Retirer', icon: const Icon(Icons.delete_outline), onPressed: () => _remove(d)),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Montant', suffixText: 'F'),
        ),
        const SizedBox(height: 12),
        TextField(controller: _label, maxLength: 60, decoration: const InputDecoration(labelText: 'Nom (facultatif)', hintText: 'Client fidèle', counterText: '')),
        ErrorNote(_error),
        const SizedBox(height: 16),
        FilledButton(onPressed: _add, child: const Text('Ajouter la remise')),
      ]),
    );
  }
}
