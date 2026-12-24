import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/kolo_widgets.dart';
import '../../core/api/api_client.dart';

/// Adresse de l'équipe support TRU GROUP (copie de chaque message).
const supportEmail = 'tru.partners@trugroup.cm';

/// « Aide et support » (US22, T152) : le message devient un ticket dans le back-office, avec copie au support.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});
  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _message = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _sent;

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiClientProvider).post('/support', {'message': _message.text.trim()});
      setState(() {
        _sent = r['message'] as String? ?? 'Message envoyé.';
        _message.clear();
      });
    } on ApiError catch (e) {
      setState(() => _error = e.isNetwork ? 'Pas de réseau : le message n’est pas parti. Réessaie plus tard ou écris à $supportEmail.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Aide et support')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Un souci avec la caisse ? Décris-le : l’équipe Kolo de TRU GROUP te répond par téléphone ou par e-mail.'),
          const SizedBox(height: 16),
          TextField(
            controller: _message,
            minLines: 5,
            maxLines: 10,
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'Ton message', hintText: 'Exemple : le ticket ne s’imprime plus depuis ce matin.'),
            onChanged: (_) => setState(() {}),
          ),
          ErrorNote(_error),
          if (_sent != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: KoloColors.mint, borderRadius: BorderRadius.circular(12)),
              child: Text(_sent!, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          BusyButton(label: 'Envoyer', busy: _busy, onPressed: _message.text.trim().length < 10 ? null : _send),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () => launchUrl(Uri(scheme: 'mailto', path: supportEmail, queryParameters: {'subject': 'Kolo : aide'})),
            icon: const Icon(Icons.mail_outline),
            label: const Text(supportEmail),
          ),
        ]),
      );
}
