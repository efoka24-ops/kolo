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
import '../catalog/catalog_screens.dart';
import '../catalog/expiry_alerts.dart';
import '../customers/customer_service.dart';
import '../settings/discounts_screen.dart';
import 'cart.dart';
import 'customer_picker.dart';
import 'escpos_printer.dart';
import 'mobile_money.dart';
import 'mobile_money_screen.dart';
import 'payment_method_picker.dart';
import 'receipt.dart';
import 'sale_service.dart';

/// Panier partagé entre l'écran de vente et l'encaissement.
final cartProvider = NotifierProvider<CartNotifier, Cart>(CartNotifier.new);

class CartNotifier extends Notifier<Cart> {
  @override
  Cart build() {
    // Nouveau panier quand la personne qui tient la caisse change.
    ref.watch(sessionProvider.select((s) => s.value?.userId));
    return Cart();
  }
  void touch(void Function(Cart) f) {
    f(state);
    ref.notifyListeners();
  }
}

/// « Nouvelle vente » (maquette 3) : grille de produits, total en direct.
class NewSaleScreen extends ConsumerStatefulWidget {
  const NewSaleScreen({super.key});
  @override
  ConsumerState<NewSaleScreen> createState() => _NewSaleScreenState();
}

class _NewSaleScreenState extends ConsumerState<NewSaleScreen> {
  String _search = '';
  String? _categoryId;

  Future<void> _scan() async {
    final code = await context.push<String>('/scanner');
    if (code == null) return;
    final s = await ref.read(sessionProvider.future);
    final p = await ref.read(catalogServiceProvider).byBarcode(s.shopId!, code);
    if (!mounted) return;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Aucun produit avec le code $code.')));
      return;
    }
    _addToCart(p);
  }

  /// Ajoute au panier ; un produit périmé est signalé sans bloquer la vente (US12).
  void _addToCart(Map<String, Object?> p) {
    ref.read(cartProvider.notifier).touch((c) => c.add(
        productId: p['id'] as String, name: p['name'] as String, unitPrice: p['sale_price'] as int, unit: p['unit'] as String));
    final warning = ExpiryAlerts.cartWarning(p, ref.read(todayProvider)());
    if (warning != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(warning), backgroundColor: KoloColors.danger));
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(openSessionProvider);
    final cart = ref.watch(cartProvider);
    final products = ref.watch(productsProvider((_search, false)));
    final categories = ref.watch(categoriesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle vente')),
      body: open.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (session) {
          if (session == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Ouvre la caisse pour commencer à vendre.', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => context.push('/caisse/ouvrir'), child: const Text('Ouvrir la caisse')),
                ]),
              ),
            );
          }
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Rechercher un produit',
                  suffixIcon: IconButton(icon: const Icon(Icons.qr_code_scanner), tooltip: 'Scanner', onPressed: _scan),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            if (categories.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final c in <Map<String, Object?>?>[null, ...categories])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        avatar: c == null ? null : CircleAvatar(backgroundColor: colorOf(c['color'])),
                        showCheckmark: false,
                        label: Text(c == null ? 'Tout' : c['name'] as String),
                        selected: _categoryId == c?['id'],
                        onSelected: (_) => setState(() => _categoryId = c?['id'] as String?),
                      ),
                    ),
                ]),
              ),
            Expanded(
              child: products.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('$e')),
                data: (all) {
                  final list = _categoryId == null ? all : all.where((p) => p['category_id'] == _categoryId).toList();
                  return GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 180, childAspectRatio: 0.95, crossAxisSpacing: 10, mainAxisSpacing: 10),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i];
                    final inCart = cart.lines.where((l) => l.productId == p['id']).fold<int>(0, (s, l) => s + l.qtyMilli);
                    final low = (p['stock_milli'] as int) <= (p['alert_threshold'] as int);
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _addToCart(p),
                      child: Card(
                        child: Stack(children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Container(width: 26, height: 6, decoration: BoxDecoration(color: colorOf(p['category_color']), borderRadius: BorderRadius.circular(3))),
                              const SizedBox(height: 8),
                              Text(p['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                              const Spacer(),
                              Text(Fcfa.format(p['sale_price'] as int), style: KoloTheme.amount(16)),
                              Text('Stock ${Qty.display(p['stock_milli'] as int)}', style: TextStyle(fontSize: 12, color: low ? KoloColors.danger : KoloColors.muted)),
                            ]),
                          ),
                          if (inCart > 0)
                            Positioned(
                              right: 8,
                              top: 8,
                              child: CircleAvatar(radius: 13, backgroundColor: KoloColors.gold, child: Text(Qty.display(inCart), style: const TextStyle(fontSize: 12, color: KoloColors.ink, fontWeight: FontWeight.w700))),
                            ),
                        ]),
                      ),
                    );
                  },
                );
                },
              ),
            ),
            if (!cart.isEmpty) _CartBar(cart: cart),
          ]);
        },
      ),
    );
  }
}

class _CartBar extends ConsumerWidget {
  const _CartBar({required this.cart});
  final Cart cart;

  Future<void> _discount(BuildContext context, WidgetRef ref, List<Map<String, Object?>> list) async {
    final amount = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 12), children: [
          ListTile(title: Text('Remise', style: Theme.of(context).textTheme.titleLarge)),
          for (final d in list)
            ListTile(
              enabled: (d['amount'] as int) <= cart.subtotal,
              title: Text(d['label'] as String),
              subtitle: (d['amount'] as int) <= cart.subtotal ? null : const Text('Plus grande que le panier'),
              trailing: Text(Fcfa.format(d['amount'] as int), style: KoloTheme.amount(16)),
              onTap: () => Navigator.pop(context, d['amount'] as int),
            ),
          if (cart.discount > 0) ListTile(leading: const Icon(Icons.close), title: const Text('Retirer la remise'), onTap: () => Navigator.pop(context, 0)),
        ]),
      ),
    );
    if (amount != null) ref.read(cartProvider.notifier).touch((c) => c.applyDiscount(amount));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final discounts = ref.watch(discountsProvider).value ?? const [];
    return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: KoloColors.line))),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              // Un grand panier défile : la grille reste visible.
              constraints: const BoxConstraints(maxHeight: 160),
              child: ListView(shrinkWrap: true, children: [
            for (final l in cart.lines)
              Row(children: [
                Expanded(child: Text('${l.name} × ${Qty.display(l.qtyMilli)}', overflow: TextOverflow.ellipsis)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => ref.read(cartProvider.notifier).touch((c) => c.setQty(l.productId, l.qtyMilli - 1000)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => ref.read(cartProvider.notifier).touch((c) => c.setQty(l.productId, l.qtyMilli + 1000)),
                ),
                Text(Fcfa.format(l.total)),
              ]),
              ]),
            ),
            const Align(alignment: Alignment.centerLeft, child: CartCustomerRow()),
            if (discounts.isNotEmpty || cart.discount > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _discount(context, ref, discounts),
                  icon: const Icon(Icons.sell_outlined, size: 18),
                  label: Text(cart.discount > 0 ? 'Remise : ${Fcfa.format(-cart.discount)}' : 'Ajouter une remise'),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => context.push('/vendre/encaisser'),
              child: Text('Encaisser · ${cart.itemCount} article${cart.itemCount > 1 ? 's' : ''} · ${Fcfa.format(cart.total)}'),
            ),
          ]),
        ),
      );
  }
}

/// Encaissement espèces : le rendu s'affiche billet par billet.
class CashPaymentScreen extends ConsumerStatefulWidget {
  const CashPaymentScreen({super.key});
  @override
  ConsumerState<CashPaymentScreen> createState() => _CashPaymentScreenState();
}

class _CashPaymentScreenState extends ConsumerState<CashPaymentScreen> {
  final _received = TextEditingController();
  var _method = PayMethod.cash;
  bool _busy = false;
  String? _error;
  SaleReceipt? _receipt;
  late final String _saleId = ref.read(eventStoreProvider).newId();
  MobileMoneyStatus? _mmConfirmed;

  Future<void> _validate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final open = await ref.read(openSessionProvider.future);
      final cart = ref.read(cartProvider);
      cart.customerId ??= s.defaultCustomerId ??
          await ref.read(databaseProvider).scalar('SELECT id FROM customers WHERE shop_id = ? AND is_default = 1', [s.shopId]) as String?;
      final actor = actorOf(s, sessionId: open!['id'] as String)!;
      final sales = ref.read(saleServiceProvider);
      final mm = _mmConfirmed;
      final r = _method == PayMethod.mobileMoney && mm != null
          ? await sales.validate(actor, cart, seriesPrefix: s.seriesPrefix!, saleId: _saleId, payments: [
              PaymentInput('mobile_money', cart.total, id: mm.paymentId, operatorRef: mm.operatorRef, status: mm.status),
            ])
          : _method == PayMethod.credit
          ? await sales.validate(actor, cart, seriesPrefix: s.seriesPrefix!, payments: [PaymentInput('credit', cart.total)])
          : await sales.payCash(actor, cart, seriesPrefix: s.seriesPrefix!, received: parseAmount(_received.text));
      ref.read(cartProvider.notifier).touch((c) => c.clear());
      ref.read(dataVersionProvider.notifier).bump();
      setState(() => _receipt = r);
    } on SaleError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _receiptText(String saleId) async {
    final s = await ref.read(sessionProvider.future);
    return receiptText(ref.read(databaseProvider), saleId, shopName: s.shopName ?? 'Ma boutique', cashier: s.userName ?? '');
  }

  Future<void> _sendReceipt(String saleId) async {
    final number = await showDialog<String>(context: context, builder: (_) => const _WhatsappDialog());
    if (number == null) return;
    final s = await ref.read(sessionProvider.future);
    final text = await receiptText(ref.read(databaseProvider), saleId, shopName: s.shopName ?? 'Ma boutique', cashier: s.userName ?? '');
    var opened = false;
    try {
      opened = await launchUrl(whatsappUri(number, text), mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp ne s’est pas ouvert. La vente, elle, est bien enregistrée.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    if (_receipt != null) {
      final r = _receipt!;
      return Scaffold(
        appBar: AppBar(title: Text('Ticket ${r.ticketNo}')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.check_circle, size: 64, color: KoloColors.green),
            const SizedBox(height: 12),
            Text('Vente enregistrée', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            if (r.credit > 0) ...[
              const Text('Vente à crédit, à régler'),
              Text(Fcfa.format(r.credit), style: KoloTheme.amount(40, color: KoloColors.forest)),
            ] else ...[
              const Text('Rendu à donner'),
              Text(Fcfa.format(r.change), style: KoloTheme.amount(40, color: KoloColors.forest)),
            ],
            if (r.change > 0) Text(Fcfa.breakdownLabel(r.change), style: const TextStyle(color: KoloColors.muted)),
            const SizedBox(height: 24),
            OutlinedButton.icon(onPressed: () => _sendReceipt(r.saleId), icon: const Icon(Icons.send_outlined), label: const Text('Envoyer le ticket par WhatsApp')),
            const SizedBox(height: 8),
            PrintReceiptButton(saleId: r.saleId, text: () => _receiptText(r.saleId), onWhatsapp: () => _sendReceipt(r.saleId)),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => context.pop(), child: const Text('Nouvelle vente')),
          ]),
        ),
      );
    }
    final received = parseAmount(_received.text);
    final change = received - cart.total;
    final credit = _method == PayMethod.credit;
    final momo = _method == PayMethod.mobileMoney;
    final customer = ref.watch(cartCustomerProvider).value?.$1;
    final refusal = credit ? CustomerService.creditRefusal(customer, cart.total) : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Encaisser')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Total à payer', style: TextStyle(color: KoloColors.muted)),
        Text(Fcfa.format(cart.total), style: KoloTheme.amount(36)),
        const SizedBox(height: 16),
        PaymentMethodPicker(selected: _method, onChanged: (m) {
          if (_mmConfirmed == null) setState(() => _method = m);
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: cart.isEmpty || _mmConfirmed != null
                ? null
                : () async {
                    final r = await context.push<SaleReceipt>('/vendre/mixte');
                    if (r != null && mounted) setState(() => _receipt = r);
                  },
            icon: const Icon(Icons.call_split),
            label: const Text('Paiement mixte'),
          ),
        ),
        const SizedBox(height: 8),
        if (momo) ...[
          MobileMoneyPanel(
            amount: cart.total,
            saleId: _saleId,
            onConfirmed: (s) {
              setState(() => _mmConfirmed = s);
              _validate();
            },
            onCash: () => setState(() => _method = PayMethod.cash),
          ),
          ErrorNote(_error),
          if (_mmConfirmed != null && _error != null) BusyButton(label: 'Valider la vente', busy: _busy, onPressed: _validate),
        ] else ...[
        if (credit) ...[
          const CartCustomerRow(),
          if (customer != null && customer['is_default'] != 1)
            Text('Encours ${Fcfa.format(customer['balance'] as int)} · plafond ${Fcfa.format(customer['credit_limit'] as int)}',
                style: const TextStyle(color: KoloColors.muted)),
          if (refusal != null)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: KoloColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
              child: Text(refusal, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ] else
        TextField(
          controller: _received,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: KoloTheme.amount(26),
          decoration: const InputDecoration(labelText: 'Le client donne', suffixText: 'F'),
          onChanged: (_) => setState(() {}),
        ),
        if (!credit) const SizedBox(height: 10),
        if (!credit)
        Wrap(spacing: 8, children: [
          for (final v in {cart.total, ((cart.total + 999) ~/ 1000) * 1000, ((cart.total + 4999) ~/ 5000) * 5000, 10000}.where((v) => v >= cart.total))
            ActionChip(label: Text(Fcfa.format(v)), onPressed: () => setState(() => _received.text = '$v')),
        ]),
        const SizedBox(height: 16),
        if (!credit && _received.text.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: change >= 0 ? KoloColors.mint : KoloColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              change >= 0 ? 'Rendu : ${Fcfa.format(change)}${change > 0 ? ' (${Fcfa.breakdownLabel(change)})' : ''}' : 'Il manque ${Fcfa.format(-change)}.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ErrorNote(_error),
        const SizedBox(height: 20),
        BusyButton(
          label: credit ? 'Valider à crédit' : 'Valider la vente',
          busy: _busy,
          onPressed: cart.isEmpty || (credit ? refusal != null : change < 0) ? null : _validate,
        ),
        ],
      ]),
    );
  }
}

class _WhatsappDialog extends StatefulWidget {
  const _WhatsappDialog();
  @override
  State<_WhatsappDialog> createState() => _WhatsappDialogState();
}

class _WhatsappDialogState extends State<_WhatsappDialog> {
  final _number = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Numéro WhatsApp du client'),
        content: TextField(
          controller: _number,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(hintText: '6 XX XX XX XX', errorText: _error),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          TextButton(
            onPressed: () {
              final n = whatsappNumber(_number.text);
              n == null ? setState(() => _error = 'Vérifie le numéro.') : Navigator.pop(context, n);
            },
            child: const Text('Ouvrir WhatsApp'),
          ),
        ],
      );
}
