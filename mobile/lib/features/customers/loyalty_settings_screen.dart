import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/money/fcfa.dart';
import 'loyalty_service.dart';

/// Barème de fidélité du commerce (T124), gérant ou propriétaire.
class LoyaltySettingsScreen extends ConsumerStatefulWidget {
  const LoyaltySettingsScreen({super.key});
  @override
  ConsumerState<LoyaltySettingsScreen> createState() => _LoyaltySettingsScreenState();
}

class _LoyaltySettingsScreenState extends ConsumerState<LoyaltySettingsScreen> {
  final _per = TextEditingController();
  final _points = TextEditingController();
  final _value = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_per, _points, _value]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final s = await ref.read(sessionProvider.future);
    final l = await ref.read(loyaltyServiceProvider).settings(s.shopId!);
    if (!mounted) return;
    setState(() {
      _per.text = '${l.fcfaPerPoint}';
      _points.text = '${l.redeemPoints}';
      _value.text = '${l.redeemValue}';
      _loaded = true;
    });
  }

  int _int(TextEditingController c) => int.tryParse(c.text) ?? 0;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      await ref.read(loyaltyServiceProvider).saveSettings(actorOf(s)!,
          LoyaltySettings(fcfaPerPoint: _int(_per), redeemPoints: _int(_points), redeemValue: _int(_value)));
      ref.read(dataVersionProvider.notifier).bump();
      if (mounted) context.pop();
    } on LoyaltyError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Scaffold(
      appBar: AppBar(title: const Text('Fidélité')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(20), children: [
              TextField(controller: _per, decoration: const InputDecoration(labelText: '1 point pour', suffixText: 'F payés'), keyboardType: TextInputType.number, inputFormatters: digits, onChanged: (_) => setState(() {})),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: TextField(controller: _points, decoration: const InputDecoration(labelText: 'Points à convertir'), keyboardType: TextInputType.number, inputFormatters: digits, onChanged: (_) => setState(() {}))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: _value, decoration: const InputDecoration(labelText: 'Remise obtenue', suffixText: 'F'), keyboardType: TextInputType.number, inputFormatters: digits, onChanged: (_) => setState(() {}))),
              ]),
              const SizedBox(height: 12),
              Text(
                'Exemple : un achat de ${Fcfa.format(4000)} rapporte ${LoyaltySettings(fcfaPerPoint: _int(_per)).pointsFor(4000)} points ; '
                '${_int(_points)} points donnent une remise de ${Fcfa.format(_int(_value))}. Pas de points pour le client divers.',
                style: const TextStyle(color: KoloColors.muted),
              ),
              ErrorNote(_error),
              const SizedBox(height: 20),
              BusyButton(label: 'Enregistrer', busy: _busy, onPressed: _save),
            ]),
    );
  }
}
