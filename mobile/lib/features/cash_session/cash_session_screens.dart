import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'cash_session_service.dart';
import 'closing_calculator.dart';
import 'closing_report_pdf.dart';

final openSessionProvider = FutureProvider<Map<String, Object?>?>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return ref.watch(cashSessionServiceProvider).openSession(s.shopId!, s.userId!);
});

int parseAmount(String v) => int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0;

class OpenSessionScreen extends ConsumerStatefulWidget {
  const OpenSessionScreen({super.key});
  @override
  ConsumerState<OpenSessionScreen> createState() => _OpenSessionScreenState();
}

class _OpenSessionScreenState extends ConsumerState<OpenSessionScreen> {
  final _float = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      await ref.read(cashSessionServiceProvider).open(actorOf(s)!, parseAmount(_float.text));
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop();
    } on CashSessionError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ouvrir la caisse')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Compte l’argent dans le tiroir avant la première vente.', style: TextStyle(color: KoloColors.muted)),
          const SizedBox(height: 16),
          TextField(
            controller: _float,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: KoloTheme.amount(28),
            decoration: const InputDecoration(labelText: 'Fond de caisse', suffixText: 'F'),
          ),
          ErrorNote(_error),
          const SizedBox(height: 20),
          BusyButton(label: 'Ouvrir la caisse', busy: _busy, onPressed: _open),
        ]),
      );
}

/// « Clôture de caisse » (maquette 4) : le théorique, le compté, l'écart. Personne n'est accusé.
class ClosingScreen extends ConsumerStatefulWidget {
  const ClosingScreen({super.key});
  @override
  ConsumerState<ClosingScreen> createState() => _ClosingScreenState();
}

class _ClosingScreenState extends ConsumerState<ClosingScreen> {
  final _counted = TextEditingController();
  bool _confirm = false;
  bool _busy = false;
  String? _error;
  ClosingResult? _done;
  String? _closedId;

  Future<void> _close(String sessionId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final r = await ref.read(cashSessionServiceProvider).close(actorOf(s, sessionId: sessionId)!, sessionId, counted: parseAmount(_counted.text), confirmedGap: _confirm);
      ref.read(dataVersionProvider.notifier).bump();
      setState(() {
        _closedId = sessionId;
        _done = r;
      });
    } on CashSessionError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(openSessionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Clôture de caisse')),
      body: _done != null
          ? _ClosedSummary(sessionId: _closedId!, result: _done!)
          : open.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (session) {
                if (session == null) return const Center(child: Text('Aucune caisse ouverte.'));
                final id = session['id'] as String;
                return FutureBuilder<ClosingFigures>(
                  future: ref.read(cashSessionServiceProvider).figures(id),
                  builder: (context, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    final f = snap.data!;
                    final counted = parseAmount(_counted.text);
                    final preview = _counted.text.isEmpty ? null : ClosingResult(f.theoretical, counted);
                    Widget line(String label, int v, {bool strong = false}) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(children: [
                            Expanded(child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w700 : FontWeight.w400))),
                            Text(Fcfa.format(v), style: KoloTheme.amount(strong ? 18 : 15)),
                          ]),
                        );
                    return ListView(padding: const EdgeInsets.all(20), children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [
                            line('Fond de caisse', f.openingFloat),
                            line('Ventes en espèces', f.cashSales),
                            line('Apports', f.deposits),
                            if (f.creditRepaidCash != 0) line('Remboursements crédit', f.creditRepaidCash),
                            line('Dépenses', -f.expenses),
                            const Divider(),
                            line('Attendu dans le tiroir', f.theoretical, strong: true),
                            const SizedBox(height: 6),
                            Text('Hors tiroir : mobile money ${Fcfa.format(f.mobileMoneySales)} · crédit ${Fcfa.format(f.creditSales)}',
                                style: const TextStyle(color: KoloColors.muted, fontSize: 13)),
                          ]),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => context.push('/caisse/mouvement'),
                        icon: const Icon(Icons.add),
                        label: const Text('Dépense ou apport oublié'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _counted,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: KoloTheme.amount(26),
                        decoration: const InputDecoration(labelText: 'Montant compté', suffixText: 'F'),
                        onChanged: (_) => setState(() => _confirm = false),
                      ),
                      if (preview != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: preview.gap == 0 ? KoloColors.mint : const Color(0xFFFCEFD9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            preview.gap == 0
                                ? 'La caisse tombe juste.'
                                : 'Écart : ${preview.gap > 0 ? '+' : ''}${Fcfa.format(preview.gap)} (${preview.gapPercent.toStringAsFixed(1).replaceAll('.', ',')} %).',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (preview.needsConfirmation)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _confirm,
                            onChanged: (v) => setState(() => _confirm = v ?? false),
                            title: const Text("J'ai recompté, le montant est juste."),
                          ),
                      ],
                      ErrorNote(_error),
                      const SizedBox(height: 20),
                      BusyButton(label: 'Clôturer', busy: _busy, onPressed: _counted.text.isEmpty ? null : () => _close(id)),
                    ]);
                  },
                );
              },
            ),
    );
  }
}

class _ClosedSummary extends ConsumerWidget {
  const _ClosedSummary({required this.sessionId, required this.result});
  final String sessionId;
  final ClosingResult result;

  Future<void> _sharePdf(WidgetRef ref) async {
    final s = await ref.read(sessionProvider.future);
    await shareClosingPdf(ref.read(databaseProvider), ref.read(cashSessionServiceProvider), sessionId,
        shopName: s.shopName ?? 'Ma boutique', cashier: s.userName ?? '');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.check_circle, size: 64, color: KoloColors.green),
          const SizedBox(height: 12),
          Text('Caisse clôturée', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('Attendu ${Fcfa.format(result.theoretical)} · compté ${Fcfa.format(result.counted)}', textAlign: TextAlign.center),
          Text(result.gap == 0 ? 'Écart : aucun.' : 'Écart : ${Fcfa.format(result.gap)}', style: KoloTheme.amount(18)),
          const SizedBox(height: 24),
          OutlinedButton.icon(onPressed: () => _sharePdf(ref), icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Partager le rapport PDF')),
          const SizedBox(height: 8),
          FilledButton(onPressed: () => context.go('/jour'), child: const Text('Retour au tableau du jour')),
        ]),
      );
}

/// Dépense ou apport hors vente, motif obligatoire (FR-033).
class CashMovementScreen extends ConsumerStatefulWidget {
  const CashMovementScreen({super.key});
  @override
  ConsumerState<CashMovementScreen> createState() => _CashMovementScreenState();
}

class _CashMovementScreenState extends ConsumerState<CashMovementScreen> {
  static const _labels = {'achat_fournisseur': 'Achat fournisseur', 'depense_courante': 'Dépense courante', 'apport': 'Apport', 'autre': 'Autre'};
  final _amount = TextEditingController();
  final _label = TextEditingController();
  String _type = 'out';
  String? _reason;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _label.dispose();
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
      if (open == null) throw CashSessionError('Ouvre d’abord la caisse.');
      final id = open['id'] as String;
      await ref.read(cashSessionServiceProvider).movement(actorOf(s, sessionId: id)!, id,
          type: _type, reason: _reason ?? '', label: _label.text, amount: parseAmount(_amount.text));
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop();
    } on CashSessionError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reasons = _type == 'out' ? CashSessionService.expenseReasons : CashSessionService.depositReasons;
    return Scaffold(
      appBar: AppBar(title: const Text('Dépense ou apport')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'out', label: Text('Dépense')), ButtonSegment(value: 'in', label: Text('Apport'))],
          selected: {_type},
          onSelectionChanged: (v) => setState(() {
            _type = v.first;
            _reason = null;
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _amount,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: KoloTheme.amount(26),
          decoration: const InputDecoration(labelText: 'Montant', suffixText: 'F'),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 8, children: [
          for (final r in reasons) ChoiceChip(label: Text(_labels[r]!), selected: _reason == r, onSelected: (_) => setState(() => _reason = r)),
        ]),
        const SizedBox(height: 16),
        TextField(controller: _label, decoration: InputDecoration(labelText: _reason == 'autre' ? 'Précise le motif' : 'Détail (facultatif)')),
        ErrorNote(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Enregistrer', busy: _busy, onPressed: _save),
      ]),
    );
  }
}
