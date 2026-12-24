import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'customer_service.dart';

/// Fiche client (T118) : nom, numéro, et plafond de crédit pour le gérant et le propriétaire.
/// Avec [customerId], modifie la fiche. [pop] rend l'identifiant créé à l'écran appelant (caisse).
class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({super.key, this.customerId});
  final String? customerId;
  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _limit = TextEditingController(text: '0');
  late bool _loading = widget.customerId != null;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_loading) _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final c = await ref.read(customerServiceProvider).get(widget.customerId!);
    if (!mounted) return;
    if (c == null) return context.pop();
    setState(() {
      _name.text = c['name'] as String;
      final m = c['msisdn'] as String?;
      _phone.text = m == null ? '' : m.replaceFirst('+237', '');
      _limit.text = '${c['credit_limit']}';
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final actor = actorOf(s)!;
      final svc = ref.read(customerServiceProvider);
      final id = await svc.upsert(actor, id: widget.customerId, name: _name.text, msisdn: _phone.text);
      if (s.isManager) {
        await svc.setLimit(actor, id, limit: int.tryParse(_limit.text.replaceAll(RegExp(r'\D'), '')) ?? 0, isManager: true);
      }
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop(id);
    } on CustomerError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(sessionProvider).value?.isManager ?? false;
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: Text(widget.customerId == null ? 'Nouveau client' : 'Modifier le client')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        TextField(controller: _name, autofocus: widget.customerId == null, decoration: const InputDecoration(labelText: 'Nom du client'), textCapitalization: TextCapitalization.words),
        const SizedBox(height: 14),
        TextField(
          controller: _phone,
          decoration: const InputDecoration(labelText: 'Téléphone (facultatif)', prefixText: '+237 ', helperText: 'Pour le ticket et les relances WhatsApp'),
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _limit,
          enabled: manager,
          decoration: InputDecoration(
            labelText: 'Plafond de crédit',
            suffixText: 'F',
            helperText: manager ? '0 : pas de vente à crédit. Chaque changement est tracé.' : 'Fixé par le gérant ou le propriétaire.',
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        ErrorNote(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Enregistrer', busy: _busy, onPressed: _save),
      ]),
    );
  }
}

/// Barre « encours / plafond » des fiches et de la liste à relancer.
class CreditBar extends StatelessWidget {
  const CreditBar({super.key, required this.balance, required this.limit});
  final int balance;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final ratio = limit <= 0 ? (balance > 0 ? 1.0 : 0.0) : (balance / limit).clamp(0.0, 1.0);
    final over = limit > 0 ? balance > limit : balance > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: ratio, minHeight: 8, color: over || ratio >= 0.9 ? Colors.red.shade700 : null),
      ),
      const SizedBox(height: 4),
      Text('${Fcfa.format(balance)} sur ${Fcfa.format(limit)} de plafond', style: const TextStyle(fontSize: 12)),
    ]);
  }
}
