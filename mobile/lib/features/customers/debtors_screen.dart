import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money/fcfa.dart';
import 'customer_form_screen.dart';
import 'customers_screen.dart';

final debtorsProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ref.watch(customerServiceProvider).debtors(s.shopId!);
});

/// « Clients à relancer » (maquette 6, T122) : encours total, tri par encours décroissant.
class DebtorsScreen extends ConsumerWidget {
  const DebtorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clients à relancer')),
      body: ref.watch(debtorsProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (rows) {
              if (rows.isEmpty) return const Center(child: Text('Aucun crédit en cours.', style: TextStyle(color: KoloColors.muted)));
              final total = rows.fold<int>(0, (s, c) => s + (c['balance'] as int));
              return ListView(padding: const EdgeInsets.all(16), children: [
                Card(
                  color: KoloColors.mint,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Encours total'),
                      Text(Fcfa.format(total), style: KoloTheme.amount(30)),
                      Text('${rows.length} client${rows.length > 1 ? 's' : ''}', style: const TextStyle(color: KoloColors.muted)),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                for (final c in rows)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        InkWell(
                          onTap: () => context.push('/clients/${c['id']}'),
                          child: Row(children: [
                            Expanded(child: Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                            Text(Fcfa.format(c['balance'] as int), style: KoloTheme.amount(17, color: KoloColors.danger)),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        CreditBar(balance: c['balance'] as int, limit: c['credit_limit'] as int),
                        Text('${c['points']} points', style: const TextStyle(fontSize: 12, color: KoloColors.muted)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: c['msisdn'] == null ? null : () => remind(context, ref, c),
                              icon: const Icon(Icons.chat_outlined, size: 18),
                              label: Text(c['msisdn'] == null ? 'Sans numéro' : 'Relancer sur WhatsApp'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                            onPressed: () => collectRepayment(context, ref, c),
                            child: const Text('Encaisser'),
                          ),
                        ]),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
    );
  }
}
