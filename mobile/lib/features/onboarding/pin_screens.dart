import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/session.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/auth/pin_service.dart';
import 'onboarding_api.dart';
import 'onboarding_screens.dart';

/// Gérant ou caissier : le propriétaire lui donne le code sur place (US7).
class ActivateMemberScreen extends ConsumerStatefulWidget {
  const ActivateMemberScreen({super.key});
  @override
  ConsumerState<ActivateMemberScreen> createState() => _ActivateMemberScreenState();
}

class _ActivateMemberScreenState extends ConsumerState<ActivateMemberScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msisdn = normalizeMsisdn(_phone.text);
    if (msisdn == null || _code.text.length != 6) {
      setState(() => _error = 'Saisis ton numéro et le code à 6 chiffres.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final r = await ref.read(onboardingApiProvider).activate(msisdn: msisdn, code: _code.text, deviceId: s.deviceId);
      // Nouvelle activation : l'ancien PIN de cette personne ne vaut plus.
      await ref.read(pinServiceProvider).clear((r['user'] as Map)['id'] as String);
      await ref.read(sessionProvider.notifier).save((s) => applySessionResponse(s, r));
      ref.read(appLockProvider.notifier).unlock();
      if (mounted) context.go('/pin');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Rejoindre une boutique')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Demande le code d’activation au propriétaire. Il s’affiche sur son téléphone.', style: TextStyle(color: KoloColors.muted)),
          const SizedBox(height: 16),
          TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Ton numéro', prefixText: '+237 '), keyboardType: TextInputType.phone),
          const SizedBox(height: 14),
          TextField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'Code d’activation', counterText: ''),
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: KoloTheme.amount(26),
          ),
          ErrorNote(_error),
          const SizedBox(height: 20),
          BusyButton(label: 'Continuer', busy: _busy, onPressed: _submit),
        ]),
      );
}

/// Définir ou changer son PIN.
class SetPinScreen extends ConsumerStatefulWidget {
  const SetPinScreen({super.key});
  @override
  ConsumerState<SetPinScreen> createState() => _SetPinScreenState();
}

class _SetPinScreenState extends ConsumerState<SetPinScreen> {
  final _old = TextEditingController();
  final _pin = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _bioAvailable = false;
  bool _bio = false;

  @override
  void initState() {
    super.initState();
    _loadBio();
  }

  Future<void> _loadBio() async {
    final s = await ref.read(sessionProvider.future);
    final pins = ref.read(pinServiceProvider);
    final available = await pins.biometricsAvailable();
    final on = available && await pins.biometricsEnabled(s.userId!);
    if (mounted) {
      setState(() {
        _bioAvailable = available;
        _bio = on;
      });
    }
  }

  @override
  void dispose() {
    _old.dispose();
    _pin.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final hasPin = ref.read(sessionProvider).value?.hasPin ?? false;
    // Avec un PIN déjà en place, on peut ne changer que le choix de l'empreinte.
    final onlyBio = hasPin && _pin.text.isEmpty && _again.text.isEmpty;
    if (_pin.text != _again.text) {
      setState(() => _error = 'Les deux codes sont différents.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(sessionProvider.future);
      final pins = ref.read(pinServiceProvider);
      if (s.hasPin) {
        final r = await pins.verify(actorOf(s)!, _old.text);
        if (!r.ok) throw PinError(pinMessage(r));
      }
      if (!onlyBio) await pins.setPin(s.userId!, _pin.text);
      if (_bioAvailable) await pins.setBiometrics(s.userId!, _bio);
      ref.read(appLockProvider.notifier).unlock();
      await ref.read(sessionProvider.notifier).save((s) => s.copyWith(hasPin: true));
      // Retour là où le PIN a été demandé (une annulation, par exemple), sinon au tableau du jour.
      if (mounted) context.canPop() ? context.pop() : context.go('/jour');
    } on PinError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          obscureText: true,
          maxLength: 6,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hasPin = ref.watch(sessionProvider).value?.hasPin ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(hasPin ? 'Changer mon PIN' : 'Choisis ton PIN')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('4 à 6 chiffres, pour toi seul. Il reste sur ce téléphone et sera demandé après 5 minutes sans activité.', style: TextStyle(color: KoloColors.muted)),
        const SizedBox(height: 16),
        if (hasPin) _field(_old, 'PIN actuel'),
        _field(_pin, 'Nouveau PIN'),
        _field(_again, 'Répète le nouveau PIN'),
        if (_bioAvailable)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _bio,
            onChanged: (v) => setState(() => _bio = v ?? false),
            title: const Text('Ouvrir ma session avec mon empreinte'),
            subtitle: const Text('Toute empreinte enregistrée dans ce téléphone ouvrira ta session : à cocher seulement si le téléphone est à toi.'),
          ),
        ErrorNote(_error),
        const SizedBox(height: 12),
        BusyButton(label: hasPin ? 'Enregistrer' : 'Enregistrer mon PIN', busy: _busy, onPressed: _save),
      ]),
    );
  }
}

String pinMessage(PinResult r) {
  final until = r.lockedUntil?.toLocal();
  if (until != null) {
    return 'Trop d’essais. Réessaie à ${until.hour.toString().padLeft(2, '0')}:${until.minute.toString().padLeft(2, '0')}.';
  }
  return 'PIN incorrect. Encore ${r.remaining} essai${r.remaining > 1 ? 's' : ''}.';
}

final phonePersonsProvider = FutureProvider.autoDispose<List<SessionData>>((ref) async {
  final s = await ref.watch(sessionProvider.future);
  final all = await ref.watch(sessionStoreProvider).persons(s.deviceId);
  return all.where((p) => p.hasPin).toList();
});

/// « Qui tient la caisse ? » (maquette 1).
class WhoIsCashierScreen extends ConsumerStatefulWidget {
  const WhoIsCashierScreen({super.key});
  @override
  ConsumerState<WhoIsCashierScreen> createState() => _WhoIsCashierScreenState();
}

class _WhoIsCashierScreenState extends ConsumerState<WhoIsCashierScreen> {
  String? _userId;
  String _pin = '';
  bool _busy = false;
  String? _error;

  /// Personnes de ce téléphone qui ont choisi l'empreinte.
  final Set<String> _bioUsers = {};

  @override
  void initState() {
    super.initState();
    _loadBio();
  }

  Future<void> _loadBio() async {
    final s = await ref.read(sessionProvider.future);
    final persons = await ref.read(sessionStoreProvider).persons(s.deviceId);
    final pins = ref.read(pinServiceProvider);
    final on = <String>{};
    for (final p in persons) {
      if (p.userId != null && await pins.biometricsEnabled(p.userId!)) on.add(p.userId!);
    }
    if (mounted) setState(() => _bioUsers.addAll(on));
  }

  Future<void> _fingerprint(SessionData person) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await ref.read(pinServiceProvider).verifyBiometrics(actorOf(person)!);
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _busy = false;
        _error = r.lockedUntil != null ? pinMessage(r) : 'Empreinte non reconnue. Tape ton PIN.';
      });
      return;
    }
    await _open(person);
  }

  Future<void> _open(SessionData person) async {
    if (person.userId != ref.read(sessionProvider).requireValue.userId) {
      await ref.read(sessionProvider.notifier).switchTo(person);
    }
    ref.read(dataVersionProvider.notifier).bump();
    ref.read(appLockProvider.notifier).unlock();
  }

  Future<void> _tap(String digit, SessionData person) async {
    if (_busy || _pin.length >= 6) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    final pins = ref.read(pinServiceProvider);
    if (_pin.length != await pins.length(person.userId!)) return;
    setState(() => _busy = true);
    final r = await pins.verify(actorOf(person)!, _pin);
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _busy = false;
        _pin = '';
        _error = pinMessage(r);
      });
      return;
    }
    await _open(person);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(sessionProvider).value;
    final persons = ref.watch(phonePersonsProvider).value ?? [?current];
    if (persons.isEmpty) return const Scaffold();
    final person = persons.firstWhere((p) => p.userId == (_userId ?? current?.userId), orElse: () => persons.first);
    Widget key(String label, VoidCallback onTap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Colors.white),
              onPressed: _busy ? null : onTap,
              child: Text(label, style: KoloTheme.amount(24)),
            ),
          ),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const Align(alignment: Alignment.centerLeft, child: KoloLogo()),
          const SizedBox(height: 20),
          Text('Qui tient la caisse ?', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final p in persons)
              ChoiceChip(
                label: Text(p.userName ?? '?'),
                selected: p.userId == person.userId,
                onSelected: _busy ? null : (_) => setState(() {
                  _userId = p.userId;
                  _pin = '';
                  _error = null;
                }),
              ),
          ]),
          const SizedBox(height: 24),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < (_pin.length > 4 ? _pin.length : 4); i++)
              Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? KoloColors.forest : Colors.white, border: Border.all(color: KoloColors.forest)),
              ),
          ]),
          SizedBox(height: 24, child: _busy ? const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : null),
          ErrorNote(_error),
          const SizedBox(height: 8),
          for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
            Row(children: [for (final d in row) key(d, () => _tap(d, person))]),
          Row(children: [
            if (_bioUsers.contains(person.userId))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: Colors.white),
                    onPressed: _busy ? null : () => _fingerprint(person),
                    child: const Icon(Icons.fingerprint, size: 30, color: KoloColors.forest, semanticLabel: 'Empreinte'),
                  ),
                ),
              )
            else
              const Expanded(child: SizedBox()),
            key('0', () => _tap('0', person)),
            key('⌫', () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1))),
          ]),
          const SizedBox(height: 12),
          const Text('PIN lié à ce téléphone · 5 essais, puis blocage 15 min', textAlign: TextAlign.center, style: TextStyle(color: KoloColors.muted, fontSize: 13)),
          TextButton(onPressed: () => context.push('/activation'), child: const Text('Ajouter une personne sur ce téléphone')),
          TextButton(onPressed: () => context.push('/connexion'), child: const Text('Propriétaire : me connecter avec mon mot de passe')),
        ]),
      ),
    );
  }
}
