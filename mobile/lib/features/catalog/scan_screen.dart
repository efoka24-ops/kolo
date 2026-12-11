import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Vise un code-barres avec la caméra et rend sa valeur à l'écran précédent.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return; // la caméra signale plusieurs fois le même code
    for (final b in capture.barcodes) {
      final code = b.rawValue?.trim() ?? '';
      if (code.isNotEmpty) {
        _done = true;
        context.pop(code);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Vise le code-barres')),
        body: MobileScanner(
          onDetect: _onDetect,
          errorBuilder: (_, _) => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Caméra indisponible. Autorise la caméra dans les réglages du téléphone, ou tape le code à la main.', textAlign: TextAlign.center),
            ),
          ),
        ),
      );
}
