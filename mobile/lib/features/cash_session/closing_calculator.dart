/// Calcul de clôture (FR-033 à FR-035) : on constate l'écart, on n'accuse personne.
class ClosingFigures {
  const ClosingFigures({
    required this.openingFloat,
    required this.cashSales,
    required this.deposits,
    required this.expenses,
    required this.creditRepaidCash,
    required this.mobileMoneySales,
    required this.creditSales,
  });

  final int openingFloat;
  final int cashSales;
  final int deposits;
  final int expenses;
  final int creditRepaidCash;

  /// Pour information : ces ventes ne sont pas dans le tiroir.
  final int mobileMoneySales;
  final int creditSales;

  /// Ce qui devrait être dans le tiroir.
  int get theoretical => openingFloat + deposits - expenses + cashSales + creditRepaidCash;
}

class ClosingResult {
  const ClosingResult(this.theoretical, this.counted);
  final int theoretical;
  final int counted;

  int get gap => counted - theoretical;

  /// Écart en pourcentage du théorique (0 si théorique nul).
  double get gapPercent => theoretical == 0 ? 0 : gap * 100 / theoretical;

  /// Au-delà de 2 % (ou 2 000 F), la personne doit confirmer son comptage avant de clôturer.
  bool get needsConfirmation => gap != 0 && (gap.abs() >= 2000 || gapPercent.abs() >= 2);
}
