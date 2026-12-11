import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../theme.dart';

class KoloLogo extends StatelessWidget {
  const KoloLogo({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = size / 2 - 1;
    Widget sq(Color c, {bool round = false}) =>
        Container(width: s, height: s, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(round ? s / 2 : s / 4)));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: size,
        height: size,
        child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [sq(KoloColors.forest), sq(KoloColors.leaf)]),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [sq(KoloColors.green), sq(KoloColors.gold, round: true)]),
        ]),
      ),
      const SizedBox(width: 8),
      Text('kolo', style: KoloTheme.amount(size * 0.85, color: KoloColors.forest)),
    ]);
  }
}

/// Message d'erreur sans accusation, sous le formulaire.
class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: KoloColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
      child: Text(message!, style: const TextStyle(color: KoloColors.danger, fontWeight: FontWeight.w600)),
    );
  }
}

/// Bouton principal avec indicateur d'attente.
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(label),
      );
}

String errorText(Object e) => e is ApiError ? e.message : e.toString();

class StepHeader extends StatelessWidget {
  const StepHeader({super.key, required this.step, required this.total, required this.title, this.subtitle});
  final int step;
  final int total;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Étape $step sur $total', style: const TextStyle(color: KoloColors.green, fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: step / total, color: KoloColors.forest, backgroundColor: KoloColors.mint, minHeight: 5, borderRadius: BorderRadius.circular(3)),
        const SizedBox(height: 20),
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(subtitle!, style: const TextStyle(color: KoloColors.muted))),
        const SizedBox(height: 20),
      ]);
}
