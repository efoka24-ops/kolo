import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/session.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import 'onboarding_api.dart';

final onboardingApiProvider = Provider((ref) => OnboardingApi(ref.watch(apiClientProvider)));

/// Données transmises à l'écran de confirmation.
class PendingAuth {
  const PendingAuth({required this.purpose, required this.challengeId, required this.code, required this.email, required this.password, this.name, this.msisdn});
  final String purpose; // signup | new_device
  final String challengeId;
  final String code;
  final String email;
  final String password;
  final String? name;
  final String? msisdn;
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 24),
              const KoloLogo(size: 34),
              const Spacer(),
              Text('La caisse de ta boutique,', style: KoloTheme.amount(32)),
              Text('dans ton téléphone.', style: KoloTheme.amount(32, color: KoloColors.green)),
              const SizedBox(height: 12),
              const Text('Vends, rends la monnaie, suis ton stock. Même sans réseau.', style: TextStyle(color: KoloColors.muted, fontSize: 16)),
              const Spacer(),
              FilledButton(onPressed: () => context.push('/inscription'), child: const Text('Créer mon compte')),
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () => context.push('/connexion'),
                child: const Text('Me connecter'),
              ),
              TextButton(onPressed: () => context.push('/activation'), child: const Text('J’ai un code d’activation')),
            ]),
          ),
        ),
      );
}

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});
  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await ref.read(sessionProvider.future);
      final email = _email.text.trim().toLowerCase();
      final msisdn = normalizeMsisdn(_phone.text)!;
      final r = await ref.read(onboardingApiProvider).requestCode(email: email, msisdn: msisdn, purpose: 'signup', deviceId: session.deviceId);
      if (!mounted) return;
      unawaited(context.push('/confirmation', extra: PendingAuth(
        purpose: 'signup', challengeId: r['challenge_id'] as String, code: r['code'] as String,
        email: email, password: _password.text, name: _name.text.trim(), msisdn: msisdn,
      )));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              const StepHeader(step: 1, total: 4, title: 'Crée ton compte', subtitle: 'RCCM et NIU peuvent attendre.'),
              TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Ton nom'), textCapitalization: TextCapitalization.words,
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Indique ton nom.' : null),
              const SizedBox(height: 14),
              TextFormField(controller: _email, decoration: const InputDecoration(labelText: 'Ton e-mail'), keyboardType: TextInputType.emailAddress,
                  validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Adresse e-mail invalide.'),
              const SizedBox(height: 14),
              TextFormField(controller: _phone, decoration: const InputDecoration(labelText: 'Ton numéro', prefixText: '+237 '), keyboardType: TextInputType.phone,
                  validator: (v) => normalizeMsisdn(v ?? '') == null ? 'Numéro camerounais à 9 chiffres.' : null),
              const SizedBox(height: 14),
              TextFormField(controller: _password, decoration: const InputDecoration(labelText: 'Mot de passe (8 caractères au moins)'), obscureText: true,
                  validator: (v) => (v ?? '').length < 8 ? '8 caractères au moins.' : null),
              ErrorNote(_error),
              const SizedBox(height: 20),
              BusyButton(label: 'Continuer', busy: _busy, onPressed: _submit),
            ]),
          ),
        ),
      );
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final email = _email.text.trim().toLowerCase();
    if (email.isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Saisis ton e-mail et ton mot de passe.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await ref.read(sessionProvider.future);
      final r = await ref.read(onboardingApiProvider).requestCode(email: email, purpose: 'new_device', deviceId: session.deviceId);
      if (!mounted) return;
      unawaited(context.push('/confirmation', extra: PendingAuth(
          purpose: 'new_device', challengeId: r['challenge_id'] as String, code: r['code'] as String, email: email, password: _password.text)));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Me connecter')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          TextField(controller: _email, decoration: const InputDecoration(labelText: 'E-mail'), keyboardType: TextInputType.emailAddress),
          const SizedBox(height: 14),
          TextField(controller: _password, decoration: const InputDecoration(labelText: 'Mot de passe'), obscureText: true),
          ErrorNote(_error),
          const SizedBox(height: 20),
          BusyButton(label: 'Continuer', busy: _busy, onPressed: _submit),
          TextButton(onPressed: () => context.push('/mot-de-passe'), child: const Text('Mot de passe oublié ?')),
        ]),
      );
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  bool _busy = false;
  String? _done;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(onboardingApiProvider).passwordReset(_email.text.trim().toLowerCase());
      setState(() => _done = r['message'] as String?);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Mot de passe oublié')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Un lien valable 30 minutes part vers l’e-mail de ton compte.', style: TextStyle(color: KoloColors.muted)),
          const SizedBox(height: 16),
          TextField(controller: _email, decoration: const InputDecoration(labelText: 'E-mail'), keyboardType: TextInputType.emailAddress),
          ErrorNote(_error),
          if (_done != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: KoloColors.mint, borderRadius: BorderRadius.circular(12)),
              child: Text(_done!, style: const TextStyle(color: KoloColors.forest, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 20),
          BusyButton(label: 'Envoyer le lien', busy: _busy, onPressed: _done == null ? _submit : null),
        ]),
      );
}

/// Décision du 2026-12-10 : le code est affiché déjà rempli, la personne appuie sur « Continuer ».
class ConfirmCodeScreen extends ConsumerStatefulWidget {
  const ConfirmCodeScreen({super.key, required this.pending});
  final PendingAuth pending;
  @override
  ConsumerState<ConfirmCodeScreen> createState() => _ConfirmCodeScreenState();
}

class _ConfirmCodeScreenState extends ConsumerState<ConfirmCodeScreen> {
  late final _code = TextEditingController(text: widget.pending.code);
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final p = widget.pending;
    try {
      final session = await ref.read(sessionProvider.future);
      final api = ref.read(onboardingApiProvider);
      final r = p.purpose == 'signup'
          ? await api.signup(challengeId: p.challengeId, code: _code.text.trim(), name: p.name!, email: p.email, msisdn: p.msisdn!, password: p.password, deviceId: session.deviceId)
          : await api.login(email: p.email, password: p.password, challengeId: p.challengeId, code: _code.text.trim(), deviceId: session.deviceId);
      final userId = (r['user'] as Map)['id'] as String;
      final hasPin = await ref.read(pinServiceProvider).hasPin(userId);
      await ref.read(sessionProvider.notifier).save((s) => applySessionResponse(s, r).copyWith(hasPin: hasPin));
      ref.read(appLockProvider.notifier).unlock();
      if (!mounted) return;
      context.go(ref.read(sessionProvider).requireValue.ready ? '/jour' : '/commerce');
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const StepHeader(step: 2, total: 4, title: 'Ton code de confirmation', subtitle: 'Il est déjà rempli. Appuie sur « Continuer ».'),
          TextField(
            controller: _code,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: KoloTheme.amount(34).copyWith(letterSpacing: 10),
            decoration: const InputDecoration(counterText: ''),
          ),
          const Text('Valable 5 minutes.', textAlign: TextAlign.center, style: TextStyle(color: KoloColors.muted)),
          ErrorNote(_error),
          const SizedBox(height: 20),
          BusyButton(label: 'Continuer', busy: _busy, onPressed: _submit),
        ]),
      );
}

/// Applique la réponse « Session » du serveur à l'état local.
SessionData applySessionResponse(SessionData s, Map<String, dynamic> r) {
  final user = (r['user'] as Map).cast<String, dynamic>();
  final memberships = (r['memberships'] as List? ?? const []).cast<Map<String, dynamic>>();
  final device = (r['device'] as Map? ?? const {}).cast<String, dynamic>();
  final m = memberships.isEmpty ? null : memberships.first.cast<String, dynamic>();
  // Repart de zéro : rien de la personne précédente ne doit rester (rôle, client par défaut…).
  return SessionData(
    deviceId: s.deviceId,
    token: r['token'] as String?,
    userId: user['id'] as String,
    userName: user['name'] as String?,
    shopId: m?['shop_id'] as String?,
    shopName: m?['shop_name'] as String?,
    role: m?['role'] as String?,
    seriesPrefix: device['series_prefix'] as String?,
  );
}

class ShopFormScreen extends ConsumerStatefulWidget {
  const ShopFormScreen({super.key});
  @override
  ConsumerState<ShopFormScreen> createState() => _ShopFormScreenState();
}

class _ShopFormScreenState extends ConsumerState<ShopFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _rccm = TextEditingController();
  final _niu = TextEditingController();
  String _sector = 'alimentation';
  String? _taxRegime;
  bool _busy = false;
  String? _error;

  static const sectors = {
    'alimentation': 'Épicerie, alimentation',
    'boissons': 'Bar, boissons',
    'beaute': 'Salon, beauté',
    'mode': 'Vêtements, mode',
    'quincaillerie': 'Quincaillerie',
    'pharmacie': 'Pharmacie, santé',
    'autre': 'Autre commerce',
  };

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = ref.read(databaseProvider);
      final shopId = ref.read(eventStoreProvider).newId();
      String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final shop = <String, Object?>{
        'shop_id': shopId, 'name': _name.text.trim(), 'address': opt(_address), 'rccm': opt(_rccm), 'niu': opt(_niu),
        'sector': _sector, 'tax_regime': _taxRegime, 'locale': 'fr',
      }..removeWhere((k, v) => v == null);
      final r = await ref.read(onboardingApiProvider).createShop(shop);
      final now = DateTime.now().toUtc().toIso8601String();
      await db.upsertRow('shops', {
        'id': r['shop_id'], 'name': _name.text.trim(), 'address': opt(_address), 'rccm': opt(_rccm), 'niu': opt(_niu),
        'sector': _sector, 'tax_regime': _taxRegime, 'locale': 'fr', 'status': r['status'], 'updated_at': now,
      });
      await db.upsertRow('customers', {'id': r['default_customer_id'], 'shop_id': r['shop_id'], 'name': 'Client divers', 'is_default': 1, 'updated_at': now});
      await ref.read(sessionProvider.notifier).save((s) => s.copyWith(
            shopId: r['shop_id'] as String, shopName: _name.text.trim(), role: 'owner',
            seriesPrefix: r['series_prefix'] as String, defaultCustomerId: r['default_customer_id'] as String?));
      if (mounted) context.go('/jour');
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            const StepHeader(step: 3, total: 4, title: 'Ta boutique', subtitle: 'Seul le nom est obligatoire.'),
            TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Nom de la boutique'), textCapitalization: TextCapitalization.words,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Donne un nom à ta boutique.' : null),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _sector,
              decoration: const InputDecoration(labelText: 'Activité'),
              items: [for (final e in sectors.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _sector = v ?? 'autre'),
            ),
            const SizedBox(height: 14),
            TextFormField(controller: _address, decoration: const InputDecoration(labelText: 'Adresse (quartier, ville)')),
            const SizedBox(height: 14),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('RCCM, NIU, régime fiscal (facultatif)'),
              children: [
                TextFormField(controller: _rccm, decoration: const InputDecoration(labelText: 'RCCM')),
                const SizedBox(height: 12),
                TextFormField(controller: _niu, decoration: const InputDecoration(labelText: 'NIU')),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _taxRegime,
                  decoration: const InputDecoration(labelText: 'Régime fiscal'),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Je ne sais pas encore')),
                    DropdownMenuItem(value: 'liberatoire', child: Text('Impôt libératoire')),
                    DropdownMenuItem(value: 'simplifie', child: Text('Régime simplifié')),
                    DropdownMenuItem(value: 'reel', child: Text('Régime du réel')),
                  ],
                  onChanged: (v) => setState(() => _taxRegime = v),
                ),
                const SizedBox(height: 12),
              ],
            ),
            ErrorNote(_error),
            const SizedBox(height: 20),
            BusyButton(label: 'Créer ma boutique', busy: _busy, onPressed: _submit),
          ]),
        ),
      );
}
