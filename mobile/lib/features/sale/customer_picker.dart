import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money/fcfa.dart';
import '../customers/loyalty_service.dart';
import 'sale_screens.dart' show cartProvider;

/// Client du panier (nom, encours, points) et barème de fidélité, relus après chaque changement.
final cartCustomerProvider = FutureProvider<(Map<String, Object?>?, LoyaltySettings)>((ref) async {
  ref.watch(dataVersionProvider);
  final id = ref.watch(cartProvider.select((c) => c.customerId));
  final s = await ref.watch(sessionProvider.future);
  final settings = await ref.watch(loyaltyServiceProvider).settings(s.shopId!);
  return (id == null ? null : await ref.watch(customerServiceProvider).get(id), settings);
});

/// Ligne « Client » du panier : choix du client et conversion des points en remise (US15).
class CartCustomerRow extends ConsumerWidget {
  const CartCustomerRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final data = ref.watch(cartCustomerProvider).value;
    final c = data?.$1;
    final settings = data?.$2 ?? const LoyaltySettings();
    final named = c != null && c['is_default'] != 1;
    final points = named ? c['points'] as int : 0;
    final canRedeem = named && LoyaltyService.redeemable(points, settings) > 0 && cart.subtotal - cart.discount >= settings.redeemValue;
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
      TextButton.icon(
        onPressed: () async {
          final id = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (_) => const _CustomerSheet());
          if (id != null) ref.read(cartProvider.notifier).touch((c) => c.setCustomer(id));
        },
        icon: const Icon(Icons.person_outline, size: 18),
        label: Text(named ? '${c['name']}${points > 0 ? ' · $points pts' : ''}' : 'Choisir un client'),
      ),
      if (cart.redeemTimes > 0)
        InputChip(
          label: Text('Points : ${Fcfa.format(-cart.loyaltyDiscount)}'),
          onDeleted: () => ref.read(cartProvider.notifier).touch((c) => c.setRedeem(0, 0)),
        )
      else if (canRedeem)
        ActionChip(
          avatar: const Icon(Icons.loyalty_outlined, size: 18),
          label: Text('Utiliser ${settings.redeemPoints} pts (−${Fcfa.format(settings.redeemValue)})'),
          onPressed: () => ref.read(cartProvider.notifier).touch((c) => c.setRedeem(1, settings.redeemValue)),
        ),
    ]);
  }
}

class _CustomerSheet extends ConsumerStatefulWidget {
  const _CustomerSheet();
  @override
  ConsumerState<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends ConsumerState<_CustomerSheet> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final shopId = ref.watch(sessionProvider).value?.shopId;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(children: [
            TextField(autofocus: true, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Nom ou téléphone'), onChanged: (v) => setState(() => _search = v)),
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Text('Nouveau client'),
              onTap: () async {
                final id = await context.push<String>('/clients/nouveau');
                if (id != null && context.mounted) Navigator.pop(context, id);
              },
            ),
            Expanded(
              child: shopId == null
                  ? const SizedBox()
                  : FutureBuilder(
                      future: ref.read(customerServiceProvider).list(shopId, search: _search, withDefault: true),
                      builder: (_, snap) => ListView(children: [
                        for (final c in snap.data ?? const <Map<String, Object?>>[])
                          ListTile(
                            title: Text(c['name'] as String),
                            subtitle: c['is_default'] == 1
                                ? const Text('Sans crédit ni points')
                                : Text([
                                    if ((c['balance'] as int) > 0) 'encours ${Fcfa.format(c['balance'] as int)}',
                                    '${c['points']} points',
                                  ].join(' · ')),
                            trailing: (c['balance'] as int) > 0 ? const Icon(Icons.circle, size: 10, color: KoloColors.danger) : null,
                            onTap: () => Navigator.pop(context, c['id'] as String),
                          ),
                      ]),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
