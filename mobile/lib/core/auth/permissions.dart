/// Droits par rôle côté téléphone (annexe A, FR-009). Le serveur applique la même matrice.
class Permissions {
  const Permissions(this.role);
  final String? role;

  bool get isOwner => role == 'owner';
  bool get isManager => isOwner || role == 'manager';

  bool get manageTeam => isOwner;
  bool get editCatalog => isManager;
  bool get editDiscounts => isManager;
  bool get seeReports => isManager;
  bool get seeDevices => isManager;

  /// Le caissier ne voit que ses propres ventes du jour.
  bool get seeAllSales => isManager;

  bool allowsPath(String path) {
    if (path.startsWith('/equipe')) return manageTeam;
    if (path.startsWith('/remises')) return editDiscounts;
    if (path.startsWith('/appareils')) return seeDevices;
    if (path.startsWith('/rapports')) return seeReports;
    if (path.startsWith('/reglages/fidelite')) return isManager;
    if (path.startsWith('/stock/nouveau') || path.startsWith('/stock/import') || path.startsWith('/categories')) return editCatalog;
    return true;
  }
}
