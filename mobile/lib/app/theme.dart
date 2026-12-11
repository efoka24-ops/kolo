import 'package:flutter/material.dart';

/// Identité Kolo : forêt #0B5D3B, vert #14804F, feuille #3FAE7A, or #E8A33D, menthe #E8F4ED, encre #14201A.
/// Bricolage pour les montants et titres, Instrument pour l'interface.
class KoloColors {
  static const forest = Color(0xFF0B5D3B);
  static const green = Color(0xFF14804F);
  static const leaf = Color(0xFF3FAE7A);
  static const gold = Color(0xFFE8A33D);
  static const mint = Color(0xFFE8F4ED);
  static const ink = Color(0xFF14201A);
  static const soft = Color(0xFFF4F6F4);
  static const line = Color(0xFFE3E8E4);
  static const muted = Color(0xFF5B6B62);
  static const danger = Color(0xFFA3361A);
  static const dangerSoft = Color(0xFFFBE6DF);
}

class KoloTheme {
  static const display = 'Bricolage';
  static const ui = 'Instrument';

  static TextStyle amount(double size, {Color color = KoloColors.ink, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color, height: 1.1);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: KoloColors.forest,
      primary: KoloColors.forest,
      secondary: KoloColors.gold,
      surface: Colors.white,
      error: KoloColors.danger,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: ui, scaffoldBackgroundColor: KoloColors.soft);
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineMedium: const TextStyle(fontFamily: display, fontWeight: FontWeight.w700, color: KoloColors.ink),
        headlineSmall: const TextStyle(fontFamily: display, fontWeight: FontWeight.w700, color: KoloColors.ink),
        titleLarge: const TextStyle(fontFamily: display, fontWeight: FontWeight.w700, color: KoloColors.ink),
      ),
      appBarTheme: const AppBarTheme(backgroundColor: KoloColors.soft, foregroundColor: KoloColors.ink, elevation: 0, centerTitle: false),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: KoloColors.forest,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: ui, fontWeight: FontWeight.w600, fontSize: 16),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: KoloColors.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: KoloColors.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: KoloColors.leaf, width: 2)),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: KoloColors.line)),
      ),
      navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: KoloColors.mint),
    );
  }
}
