import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import '../cash_session/cash_session_screens.dart';
import '../sale/receipt.dart';
import 'customer_form_screen.dart';
import 'customer_service.dart';
import 'repayment_service.dart';

final customersProvider = FutureProvider.family<List<Map<String, Object?>>, String>((ref, search) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ref.watch(customerServiceProvider).list(s.shopId!, search: search);
});

final customerProvider = FutureProvider.family<Map<String, Object?>?, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  return ref.watch(customerServiceProvider).get(id);
});

final customerHistoryProvider = FutureProvider.family<List<Map<String, Object?>>, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  return ref.watch(customerServiceProvider).history(id);
});

/// Onglet « Clients » : recherche, fiches, accès à la liste des clients à relancer.
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});
  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(customersProvider(_search));
    return Scaffold(
      appBar: AppBar(title: const Text('Clients'), actions: [
        TextButton.icon(onPressed: () => context.push('/clients/relances'), icon: const Icon(Icons.notifications_active_outlined), label: const Text('À relancer')),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'ajout-client',
        backgroundColor: KoloColors.forest,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/clients/nouveau'),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Client'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Nom ou téléphone'),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Expanded(
          child: list.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (rows) => rows.isEmpty
                ? const Center(child: Text('Aucun client. Ajoute ceux qui achètent souvent ou à crédit.', textAlign: TextAlign.center, style: TextStyle(color: KoloColors.muted)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _CustomerTile(customer: rows[i]),
                  ),
          ),
        ),
      ]),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer});
  final Map<String, Object?> customer;

  @override
  Widget build(BuildContext context) {
    final balance = customer['balance'] as int;
    final points = customer['points'] as int;
    return Card(
      child: ListTile(
        onTap: () => context.push('/clients/${customer['id']}'),
        leading: CircleAvatar(child: Text((customer['name'] as String).characters.first.toUpperCase())),
        title: Text(customer['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text([customer['msisdn'] ?? 'Sans téléphone', if (points != 0) '$points points'].join(' · ')),
        trailing: balance > 0
            ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(Fcfa.format(balance), style: KoloTheme.amount(15, color: KoloColors.danger)),
                const Text('à régler', style: TextStyle(fontSize: 12, color: KoloColors.muted)),
              ])
            : null,
      ),
    );
  }
}

/// Ouvre WhatsApp avec un texte ; l'envoi reste manuel.
Future<void> openWhatsapp(BuildContext context, String msisdn, String text) async {
  final number = whatsappNumber(msisdn);
  var opened = false;
  if (number != null) {
    try {
      opened = await launchUrl(whatsappUri(number, text), mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp ne s’est pas ouvert.')));
  }
}

/// Relance pré-remplie (US14) : désactivée sans numéro.
Future<void> remind(BuildContext context, WidgetRef ref, Map<String, Object?> c) async {
  final s = await ref.read(sessionProvider.future);
  if (!context.mounted) return;
  await openWhatsapp(context, c['msisdn'] as String, RepaymentService.reminder(c['name'] as String, c['balance'] as int, s.shopName ?? 'notre boutique'));
}

/// Encaisser un remboursement (T121) : montant ≤ encours, caisse ouverte, reçu par WhatsApp.
Future<void> collectRepayment(BuildContext context, WidgetRef ref, Map<String, Object?> c) async {
  final ok = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (_) => RepaymentSheet(customer: c));
  if (ok == null || !context.mounted) return;
  ref.read(dataVersionProvider.notifier).bump();
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(
    content: const Text('Remboursement enregistré.'),
    action: c['msisdn'] == null
        ? null
        : SnackBarAction(
            label: 'Envoyer le reçu',
            onPressed: () async {
              final s = await ref.read(sessionProvider.future);
              final text = await ref.read(repaymentServiceProvider).receipt(ok, shopName: s.shopName ?? 'Ma boutique');
              if (context.mounted) await openWhatsapp(context, c['msisdn'] as String, text);
            }),
  ));
}

class RepaymentSheet extends ConsumerStatefulWidget {
  const RepaymentSheet({super.key, required this.customer});
  final Map<String, Object?> customer;
  @override
  ConsumerState<RepaymentSheet> createState() => _RepaymentSheetState();
}

class _RepaymentSheetState extends ConsumerState<RepaymentSheet> {
  late final _amount = TextEditingController(text: '${widget.customer['balance']}');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final open = await ref.read(openSessionProvider.future);
      final id = await ref.read(repaymentServiceProvider).repay(actorOf(s, sessionId: open?['id'] as String?)!, widget.customer['id'] as String,
          amount: parseAmount(_amount.text));
      if (mounted) Navigator.pop(context, id);
    } on CustomerError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Remboursement de ${widget.customer['name']}', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Encours : ${Fcfa.format(widget.customer['balance'] as int)} · en espèces, entre dans la caisse', style: const TextStyle(color: KoloColors.muted)),
          const SizedBox(height: 14),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: KoloTheme.amount(24),
            decoration: const InputDecoration(labelText: 'Montant reçu', suffixText: 'F'),
          ),
          ErrorNote(_error),
          const SizedBox(height: 16),
          BusyButton(label: 'Encaisser', busy: _busy, onPressed: _save),
        ]),
      );
}

/// Fiche d'un client : encours, plafond, points, remboursement, relance, historique.
class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(customerProvider(customerId)).value;
    final history = ref.watch(customerHistoryProvider(customerId)).value ?? const [];
    if (c == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final balance = c['balance'] as int;
    final isDefault = c['is_default'] == 1;
    return Scaffold(
      appBar: AppBar(title: Text(c['name'] as String), actions: [
        if (!isDefault) IconButton(tooltip: 'Modifier', icon: const Icon(Icons.edit_outlined), onPressed: () => context.push('/clients/nouveau?id=$customerId')),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(c['msisdn'] as String? ?? 'Sans téléphone', style: const TextStyle(color: KoloColors.muted)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _Figure(label: 'Encours', value: Fcfa.format(balance), danger: balance > 0)),
          const SizedBox(width: 12),
          Expanded(child: _Figure(label: 'Points', value: '${c['points']}')),
        ]),
        const SizedBox(height: 12),
        CreditBar(balance: balance, limit: c['credit_limit'] as int),
        const SizedBox(height: 16),
        if (balance > 0) FilledButton.icon(onPressed: () => collectRepayment(context, ref, c), icon: const Icon(Icons.payments_outlined), label: const Text('Encaisser un remboursement')),
        if (balance > 0)
          OutlinedButton.icon(
            onPressed: c['msisdn'] == null ? null : () => remind(context, ref, c),
            icon: const Icon(Icons.chat_outlined),
            label: Text(c['msisdn'] == null ? 'Relancer : ajoute un numéro' : 'Relancer sur WhatsApp'),
          ),
        const SizedBox(height: 20),
        const Text('Historique', style: TextStyle(fontWeight: FontWeight.w700)),
        if (history.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Rien pour le moment.', style: TextStyle(color: KoloColors.muted))),
        for (final h in history) _HistoryTile(entry: h),
      ]),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.danger = false});
  final String label;
  final String value;
  final bool danger;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: KoloColors.muted)),
            Text(value, style: KoloTheme.amount(22, color: danger ? KoloColors.danger : KoloColors.ink)),
          ]),
        ),
      );
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry});
  final Map<String, Object?> entry;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.parse(entry['occurred_at'] as String).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final when = '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
    final (IconData icon, String title, String amount) = switch (entry['kind']) {
      'sale' => (Icons.receipt_long_outlined, 'Achat ${entry['ref']}${(entry['credit'] as int) != 0 ? ' · à crédit' : ''}', Fcfa.format(entry['amount'] as int)),
      'repayment' => (Icons.payments_outlined, 'Remboursement', Fcfa.format(-(entry['amount'] as int))),
      _ => (Icons.tune, 'Plafond ${Fcfa.format(int.parse('${entry['ref']}'))} → ${Fcfa.format(entry['amount'] as int)}', ''),
    };
    return ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(title), subtitle: Text(when), trailing: Text(amount));
  }
}
