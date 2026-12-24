import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/permissions.dart';
import '../onboarding/onboarding_api.dart';
import 'team_service.dart';

/// « Exporter toutes mes données » (FR-051) : le serveur prépare un ZIP et envoie le lien au propriétaire.
Future<void> exportAllData(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Exporter toutes mes données'),
      content: const Text('Ventes, stock, clients, caisses et journal complet, dans un fichier ZIP. Le lien arrive sur ton adresse e-mail et reste valable 7 jours. Il faut le réseau.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Exporter')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    final r = await ref.read(apiClientProvider).post('/exports', const <String, Object?>{});
    messenger.showSnackBar(SnackBar(content: Text(r['message'] as String? ?? 'Le lien vient d’être envoyé à ton e-mail.')));
  } on ApiError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.isNetwork ? 'Pas de réseau : réessaie quand le téléphone est connecté.' : e.message)));
  }
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    if (s == null) return const Scaffold();
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Column(children: [
            ListTile(leading: const Icon(Icons.storefront_outlined), title: Text(s.shopName ?? ''), subtitle: Text(s.userName ?? '')),
            if (Permissions(s.role).manageTeam)
              ListTile(leading: const Icon(Icons.group_outlined), title: const Text('Équipe'), subtitle: const Text('Gérants et caissiers'), onTap: () => context.push('/equipe')),
            if (Permissions(s.role).editCatalog)
              ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Catégories'), subtitle: const Text('Noms et couleurs en caisse'), onTap: () => context.push('/categories')),
            if (Permissions(s.role).editDiscounts)
              ListTile(leading: const Icon(Icons.sell_outlined), title: const Text('Remises'), subtitle: const Text('Montants que les caissiers peuvent appliquer'), onTap: () => context.push('/remises')),
            if (Permissions(s.role).isManager)
              ListTile(leading: const Icon(Icons.loyalty_outlined), title: const Text('Fidélité'), subtitle: const Text('Points gagnés et remise obtenue'), onTap: () => context.push('/reglages/fidelite')),
            if (Permissions(s.role).seeDevices)
              ListTile(leading: const Icon(Icons.smartphone_outlined), title: const Text('Appareils'), subtitle: const Text('Téléphones, séries de tickets, dernière synchro'), onTap: () => context.push('/appareils')),
            if (Permissions(s.role).isOwner)
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Exporter toutes mes données'),
                subtitle: const Text('Lien de téléchargement envoyé à ton e-mail'),
                onTap: () => exportAllData(context, ref),
              ),
            ListTile(leading: const Icon(Icons.support_agent_outlined), title: const Text('Aide et support'), subtitle: const Text('Écrire à l’équipe Kolo'), onTap: () => context.push('/reglages/support')),
            ListTile(leading: const Icon(Icons.print_outlined), title: const Text('Imprimante'), subtitle: const Text('Ticket thermique Bluetooth 58 mm'), onTap: () => context.push('/reglages/imprimante')),
            ListTile(leading: const Icon(Icons.workspace_premium_outlined), title: const Text('Mon abonnement'), subtitle: const Text('Échéance, montant, paiement'), onTap: () => context.push('/abonnement')),
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: Text(s.hasPin ? 'Changer mon PIN' : 'Protéger la caisse par un PIN'),
              onTap: () => context.push('/pin'),
            ),
            if (s.hasPin)
              ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Verrouiller ou changer de personne'), onTap: () => ref.read(appLockProvider.notifier).lock()),
          ]),
        ),
      ]),
    );
  }
}

final teamServiceProvider = Provider<TeamService?>((ref) {
  final engine = ref.watch(syncEngineProvider);
  return engine == null ? null : TeamService(ref.watch(databaseProvider), ref.watch(eventStoreProvider), engine, ref.watch(apiClientProvider));
});

final membersProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  ref.watch(dataVersionProvider);
  final s = await ref.watch(sessionProvider.future);
  return await ref.watch(teamServiceProvider)?.members(s.shopId!) ?? const [];
});

/// Équipe : réservé au propriétaire.
class TeamScreen extends ConsumerStatefulWidget {
  const TeamScreen({super.key});
  @override
  ConsumerState<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends ConsumerState<TeamScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function(TeamService) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(teamServiceProvider)!);
    } catch (e) {
      if (mounted) setState(() => _error = e is TeamError ? e.message : errorText(e));
    } finally {
      if (mounted) {
        ref.read(dataVersionProvider.notifier).bump();
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _showCode(TeamService team, String membershipId, String name) async {
    final code = await team.activationCode(membershipId);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Code pour $name'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          FittedBox(child: Text(code, style: KoloTheme.amount(44, color: KoloColors.forest).copyWith(letterSpacing: 8))),
          const SizedBox(height: 12),
          const Text('Sur son téléphone : « J’ai un code d’activation ». Valable 15 minutes, une seule fois.', textAlign: TextAlign.center),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
      ),
    );
  }

  Future<void> _add() async {
    final m = await showModalBottomSheet<_NewMember>(context: context, isScrollControlled: true, builder: (_) => const _MemberForm());
    if (m == null || !mounted) return;
    await _run((team) async {
      final actor = actorOf(ref.read(sessionProvider).requireValue)!;
      final id = await team.add(actor, name: m.name, msisdn: m.msisdn, role: m.role, email: m.email, canCancel: m.canCancel);
      await _showCode(team, id, m.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(membersProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Équipe')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: KoloColors.forest, foregroundColor: Colors.white,
        onPressed: _busy ? null : _add, icon: const Icon(Icons.person_add_alt), label: const Text('Ajouter'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (_busy) const LinearProgressIndicator(),
        ErrorNote(_error),
        const SizedBox(height: 8),
        if (members.isEmpty) const Text('Ajoute un caissier ou un gérant. Chacun aura son propre PIN.', style: TextStyle(color: KoloColors.muted)),
        for (final m in members)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(m['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${m['role'] == 'manager' ? 'Gérant' : 'Caissier'}${m['status'] == 'active' ? '' : ' · désactivé'}'),
              trailing: PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (v) => _run((team) async {
                  final id = m['membership_id'] as String;
                  if (v == 'code') return _showCode(team, id, m['name'] as String);
                  await team.setActive(actorOf(ref.read(sessionProvider).requireValue)!, id, v == 'on');
                }),
                itemBuilder: (_) => m['status'] == 'active'
                    ? const [PopupMenuItem(value: 'code', child: Text('Nouveau code d’activation')), PopupMenuItem(value: 'off', child: Text('Désactiver'))]
                    : const [PopupMenuItem(value: 'on', child: Text('Réactiver'))],
              ),
            ),
          ),
      ]),
    );
  }
}

class _NewMember {
  const _NewMember(this.name, this.msisdn, this.role, this.email, this.canCancel);
  final String name;
  final String msisdn;
  final String role;
  final String? email;
  final bool canCancel;
}

class _MemberForm extends StatefulWidget {
  const _MemberForm();
  @override
  State<_MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends State<_MemberForm> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  String _role = 'cashier';
  bool _canCancel = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    final msisdn = normalizeMsisdn(_phone.text);
    final email = _email.text.trim().toLowerCase();
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Indique son nom.');
    if (msisdn == null) return setState(() => _error = 'Numéro camerounais à 9 chiffres.');
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return setState(() => _error = 'Adresse e-mail invalide.');
    Navigator.pop(context, _NewMember(_name.text.trim(), msisdn, _role, email.isEmpty ? null : email, _role == 'manager' || _canCancel));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Nouveau membre', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Son nom'), textCapitalization: TextCapitalization.words),
            const SizedBox(height: 12),
            TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Son numéro', prefixText: '+237 '), keyboardType: TextInputType.phone),
            const SizedBox(height: 12),
            TextField(controller: _email, decoration: const InputDecoration(labelText: 'Son e-mail (facultatif)'), keyboardType: TextInputType.emailAddress),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'cashier', label: Text('Caissier')), ButtonSegment(value: 'manager', label: Text('Gérant'))],
              selected: {_role},
              onSelectionChanged: (v) => setState(() => _role = v.first),
            ),
            if (_role == 'cashier')
              SwitchListTile(contentPadding: EdgeInsets.zero, value: _canCancel, onChanged: (v) => setState(() => _canCancel = v), title: const Text('Peut annuler une vente')),
            ErrorNote(_error),
            const SizedBox(height: 12),
            FilledButton(onPressed: _submit, child: const Text('Ajouter et afficher le code')),
          ]),
        ),
      );
}
