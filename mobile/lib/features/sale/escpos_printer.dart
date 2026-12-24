import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../app/providers.dart';
import '../../core/db/database.dart';

/// Ticket ESC/POS pour imprimante thermique 58 mm (US18, FR-025) : 32 caractères par ligne,
/// table de caractères CP858 (accents français, « F »), mention « DUPLICATA » à la réimpression.
class EscPos {
  static const width = 32;

  /// ESC t 19 : page de code 858 (CP850 + €) sur la plupart des imprimantes 58 mm.
  static const _codePage = 19;

  static const _cp858 = {
    'Ç': 0x80, 'ü': 0x81, 'é': 0x82, 'â': 0x83, 'ä': 0x84, 'à': 0x85, 'ç': 0x87, 'ê': 0x88, 'ë': 0x89, 'è': 0x8A,
    'ï': 0x8B, 'î': 0x8C, 'Ä': 0x8E, 'É': 0x90, 'ô': 0x93, 'ö': 0x94, 'û': 0x96, 'ù': 0x97, 'Ö': 0x99, 'Ü': 0x9A,
    '×': 0x9E, '«': 0xAE, '»': 0xAF, 'Â': 0xB6, 'À': 0xB7, 'Ê': 0xD2, 'Ë': 0xD3, 'È': 0xD4, '€': 0xD5, 'Î': 0xD7,
    'Ï': 0xD8, 'Ô': 0xE2, 'Û': 0xEA, 'Ù': 0xEB, '°': 0xF8, '·': 0xFA,
  };

  /// Remplacements avant encodage : espaces insécables, apostrophes et guillemets typographiques, ligatures.
  static const _plain = {'\u00A0': ' ', '\u202F': ' ', '\u2019': "'", '\u2018': "'", '\u201C': '"', '\u201D': '"', '\u2013': '-', '\u2014': '-', '\u2026': '...', 'œ': 'oe', 'Œ': 'OE'};

  static List<int> encode(String text) {
    final out = <int>[];
    for (final rune in text.runes) {
      var ch = String.fromCharCode(rune);
      ch = _plain[ch] ?? ch;
      for (final c in ch.runes) {
        final s = String.fromCharCode(c);
        out.add(c < 0x80 ? c : (_cp858[s] ?? 0x3F));
      }
    }
    return out;
  }

  /// Coupe une ligne en morceaux de [width] caractères, sur les espaces quand c'est possible.
  static List<String> wrap(String line) {
    final clean = line.replaceAll('\u00A0', ' ').replaceAll('\u202F', ' ');
    if (clean.length <= width) return [clean];
    final out = <String>[];
    var rest = clean;
    while (rest.length > width) {
      var cut = rest.lastIndexOf(' ', width);
      if (cut <= 0) cut = width;
      out.add(rest.substring(0, cut).trimRight());
      rest = rest.substring(cut).trimLeft();
    }
    if (rest.isNotEmpty) out.add(rest);
    return out;
  }

  /// Le ticket (même texte que WhatsApp) en octets prêts pour l'imprimante.
  static List<int> receipt(String text, {bool duplicate = false}) {
    const esc = 0x1B, gs = 0x1D, lf = 0x0A;
    final lines = text.split('\n');
    final b = <int>[esc, 0x40, esc, 0x74, _codePage];
    void center(bool on) => b.addAll([esc, 0x61, on ? 1 : 0]);
    void bold(bool on) => b.addAll([esc, 0x45, on ? 1 : 0]);
    if (duplicate) {
      center(true);
      bold(true);
      b..addAll(encode('*** DUPLICATA ***'))..add(lf);
      bold(false);
      center(false);
    }
    for (var i = 0; i < lines.length; i++) {
      final first = i == 0;
      if (first) {
        center(true);
        bold(true);
      }
      for (final part in wrap(lines[i])) {
        b..addAll(encode(part))..add(lf);
      }
      if (first) {
        bold(false);
        center(false);
      }
    }
    if (duplicate) {
      center(true);
      b..addAll(encode('DUPLICATA'))..add(lf);
      center(false);
    }
    b.addAll([lf, lf, lf, gs, 0x56, 0x42, 0x00]);
    return b;
  }
}

class PrinterDevice {
  const PrinterDevice(this.name, this.address);
  final String name;
  final String address;
}

/// Imprimante Bluetooth (remplaçable en test).
abstract class ReceiptPrinter {
  /// Imprimantes déjà appairées dans les réglages Bluetooth d'Android.
  Future<List<PrinterDevice>> paired();

  /// Envoie les octets ; faux si l'imprimante est éteinte, hors de portée ou refuse.
  Future<bool> send(String address, List<int> bytes);
}

class BluetoothReceiptPrinter implements ReceiptPrinter {
  @override
  Future<List<PrinterDevice>> paired() async {
    try {
      if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) return const [];
      return [for (final d in await PrintBluetoothThermal.pairedBluetooths) PrinterDevice(d.name, d.macAdress)];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<bool> send(String address, List<int> bytes) async {
    try {
      if (!await PrintBluetoothThermal.bluetoothEnabled) return false;
      if (!await PrintBluetoothThermal.connectionStatus && !await PrintBluetoothThermal.connect(macPrinterAddress: address)) return false;
      return await PrintBluetoothThermal.writeBytes(bytes);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

class PrintError implements Exception {
  PrintError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Impression d'un ticket : la première fois l'original, ensuite des duplicatas. Rien n'a besoin du réseau.
class PrintService {
  PrintService(this.db, this.printer);
  final KoloDatabase db;
  final ReceiptPrinter printer;

  static const _printerKey = 'printer.address';

  Future<String?> printerAddress() async => await db.scalar('SELECT value FROM sync_state WHERE key = ?', [_printerKey]) as String?;

  Future<void> choose(PrinterDevice d) => _set(_printerKey, d.address);

  Future<bool> wasPrinted(String saleId) async => await db.scalar('SELECT value FROM sync_state WHERE key = ?', ['printed.$saleId']) != null;

  /// Imprime ; renvoie vrai pour un duplicata. [PrintError] si l'imprimante ne répond pas : la vente, elle, reste validée.
  Future<bool> printSale(String saleId, String text) async {
    final address = await printerAddress();
    if (address == null) throw PrintError('Aucune imprimante choisie : Réglages > Imprimante.');
    final duplicate = await wasPrinted(saleId);
    final ok = await printer.send(address, EscPos.receipt(text, duplicate: duplicate));
    if (!ok) throw PrintError('L’imprimante ne répond pas (éteinte ou trop loin). Réessaie ou envoie le ticket par WhatsApp.');
    if (!duplicate) await _set('printed.$saleId', DateTime.now().toUtc().toIso8601String());
    return duplicate;
  }

  Future<void> _set(String key, String value) =>
      db.exec('INSERT INTO sync_state (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value', [key, value]);
}

final receiptPrinterProvider = Provider<ReceiptPrinter>((ref) => BluetoothReceiptPrinter());
final printServiceProvider = Provider((ref) => PrintService(ref.watch(databaseProvider), ref.watch(receiptPrinterProvider)));

/// Bouton « Imprimer » / « Réimprimer » ; en cas d'échec, propose de réessayer ou d'envoyer par WhatsApp.
class PrintReceiptButton extends ConsumerStatefulWidget {
  const PrintReceiptButton({super.key, required this.saleId, required this.text, this.onWhatsapp});
  final String saleId;
  final Future<String> Function() text;
  final VoidCallback? onWhatsapp;

  @override
  ConsumerState<PrintReceiptButton> createState() => _PrintReceiptButtonState();
}

class _PrintReceiptButtonState extends ConsumerState<PrintReceiptButton> {
  bool _busy = false;
  bool? _printed;

  @override
  void initState() {
    super.initState();
    ref.read(printServiceProvider).wasPrinted(widget.saleId).then((v) {
      if (mounted) setState(() => _printed = v);
    });
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dup = await ref.read(printServiceProvider).printSale(widget.saleId, await widget.text());
      if (mounted) setState(() => _printed = true);
      messenger.showSnackBar(SnackBar(content: Text(dup ? 'Duplicata imprimé.' : 'Ticket imprimé.')));
    } on PrintError catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Impression impossible'),
          content: Text('${e.message}\nLa vente, elle, est bien enregistrée.'),
          actions: [
            if (widget.onWhatsapp != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onWhatsapp!();
                },
                child: const Text('Envoyer par WhatsApp'),
              ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _print();
              },
              child: const Text('Réessayer'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: _busy ? null : _print,
        icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.print_outlined),
        label: Text(_printed ?? false ? 'Réimprimer (duplicata)' : 'Imprimer le ticket'),
      );
}

/// Réglages > Imprimante : choix parmi les imprimantes appairées et ticket d'essai.
class PrinterSettingsScreen extends ConsumerStatefulWidget {
  const PrinterSettingsScreen({super.key});
  @override
  ConsumerState<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends ConsumerState<PrinterSettingsScreen> {
  List<PrinterDevice>? _devices;
  String? _chosen;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final svc = ref.read(printServiceProvider);
    final devices = await ref.read(receiptPrinterProvider).paired();
    final chosen = await svc.printerAddress();
    if (mounted) {
      setState(() {
        _devices = devices;
        _chosen = chosen;
      });
    }
  }

  Future<void> _test() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(receiptPrinterProvider).send(_chosen!, EscPos.receipt('Kolo\nTicket d’essai\nÉpicerie à côté · 1 500 F\nAccents : é è à ç ô ù « »'));
    messenger.showSnackBar(SnackBar(content: Text(ok ? 'Ticket d’essai envoyé.' : 'L’imprimante ne répond pas : allume-la et rapproche-la.')));
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    return Scaffold(
      appBar: AppBar(title: const Text('Imprimante')),
      body: devices == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Text('Imprimante thermique Bluetooth 58 mm. Appaire-la d’abord dans les réglages Bluetooth du téléphone, puis choisis-la ici.'),
              const SizedBox(height: 12),
              if (devices.isEmpty) const ListTile(leading: Icon(Icons.bluetooth_disabled), title: Text('Aucune imprimante appairée.')),
              RadioGroup<String>(
                groupValue: _chosen,
                onChanged: (v) async {
                  final d = devices.firstWhere((d) => d.address == v);
                  await ref.read(printServiceProvider).choose(d);
                  setState(() => _chosen = v);
                },
                child: Column(children: [
                  for (final d in devices) RadioListTile<String>(value: d.address, title: Text(d.name), subtitle: Text(d.address)),
                ]),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Actualiser')),
              const SizedBox(height: 8),
              FilledButton.icon(onPressed: _chosen == null ? null : _test, icon: const Icon(Icons.print_outlined), label: const Text('Imprimer un essai')),
            ]),
    );
  }
}
