# Découpage en phases — Kolo · caisse mobile

**Spec** : [spec.md](./spec.md) · **Cahier de test** : `docs/qualif/Cahier de test qualif Kolo.xlsx` (une feuille par phase)

Règle de sortie commune (constitution VII) : une phase est close quand sa feuille du cahier de test est à 100 % OK sur les cas nominaux **et** les contre-cas, et que la non-régression des phases précédentes est OK.

L'horizon du CDC est de 6 à 8 mois pour le MVP Android. La proposition ci-dessous place le MVP commercialisable à la fin de la phase 5 ; les durées sont indicatives et seront recalées au `/speckit-plan` selon l'équipe.

| Phase | Contenu | Stories | Dépend de | Durée indicative |
| --- | --- | --- | --- | --- |
| 0 | Fondations | — | arbitrages de `cdc-analysis.md` | 3 à 4 semaines |
| 1 | MVP caisse « jour 1 » | US1 à US6 | 0 | 6 semaines |
| 2 | Équipe et sécurité | US7, US8, US9 | 1 | 4 semaines |
| 3 | Stock | US10, US11, US12 | 1 | 3 semaines |
| 4 | Clients, crédit, fidélité | US13, US14, US15 | 1 (2 pour l'annulation) | 4 semaines |
| 5 | Encaissement étendu | US16, US17, US18 | 1, contrat opérateur de paiement | 4 semaines |
| 6 | Rapports | US19, US20 | 1 | 2 semaines |
| 7 | Monétisation et supervision | US21, US22 | 5 (paiement), 2 (alertes) | 3 semaines |
| 8 | iOS | US23 | phases livrées | 45 jours après la mise en service Android |

Les phases 3, 4 et 6 sont indépendantes entre elles et peuvent être menées en parallèle si l'équipe le permet.

---

## Phase 0 — Fondations techniques

**Objectif** : rendre possibles les principes non négociables avant toute fonction visible.

- Base locale sur le téléphone, modèle d'événements, file d'envoi idempotente (identifiant unique par événement, compteur par appareil).
- API de synchronisation côté serveur (réception par lots, accusés, rejeu sans doublon).
- Journal d'audit chaîné (empreinte de l'entrée précédente) côté téléphone et serveur.
- Numérotation des tickets selon l'arbitrage de FR-034.
- Isolation des données par commerce, rôles et contrôle d'accès côté serveur.
- Codes de confirmation affichés à l'écran, envoi des e-mails (bienvenue, mot de passe oublié, alertes) par SMTP depuis noreply@trugroup.cm, i18n FR/EN, chaîne de build Android et APK de recette.

**Sortie** : un événement factice créé hors ligne sur deux téléphones arrive une seule fois au serveur, dans l'ordre, avec une chaîne d'audit valide.

## Phase 1 — MVP caisse « jour 1 » (P1)

**Objectif** : un commerçant seul, sans formation, fait le parcours CDC §4.1 en moins de 15 minutes, y compris hors ligne.

- US1 Inscription et commerce · US2 Catalogue minimal · US3 Vente espèces + ticket WhatsApp · US4 Session de caisse · US5 Offline et synchro · US6 Tableau de bord.
- Site public kolo.trugroup.cm (FR-056) : accueil, tarifs, aide, conditions, confidentialité (exigée par Google Play), contact.

**Sortie** : feuille « P1 MVP caisse » à 100 % ; SC-001, SC-003, SC-004, SC-010 mesurés.
**Démontrable** : oui, à un commerçant pilote (palier Basique de fait).

## Phase 2 — Équipe et sécurité (P1)

- US7 Gérants, caissiers, PIN · US8 Sessions simultanées et survente · US9 Annulation et remises.

**Sortie** : feuille « P2 Équipe & sécurité » à 100 % ; SC-005, SC-007, SC-009 mesurés sur 3 téléphones.

## Phase 3 — Stock (P2)

- US10 Import CSV · US11 Seuils et historique · US12 Péremptions.

## Phase 4 — Clients, crédit, fidélité (P2)

- US13 Fiches et vente à crédit · US14 Remboursement et relances · US15 Points de fidélité.

## Phase 5 — Encaissement étendu (P2)

- US16 Mobile money USSD push · US17 Paiement mixte · US18 Imprimante ESC/POS.

**Prérequis bloquant** : contrat et environnement de test de l'opérateur de paiement (FR-029). Sans eux, la phase 5 est décalée et le MVP sort sans mobile money (espèces + crédit).

**Sortie** : SC-006 mesuré. **Fin du MVP Android commercialisable.**

## Phase 6 — Rapports (P3)

- US19 Top produits et marge · US20 Exports PDF et filtres. **Sortie** : SC-011.

## Phase 7 — Monétisation et supervision (P3)

- US21 Paliers et paiement d'abonnement · US22 Back-office opérateur.

**Prérequis** : arbitrage du modèle économique (cdc-analysis.md, point A1).

## Phase 8 — iOS (P3)

- US23 Parité iOS : rejouer toutes les feuilles du cahier de test sur iPhone.

---

## Prochaines étapes Spec Kit

1. `/speckit-clarify` : trancher les 3 `[NEEDS CLARIFICATION]` et les points de `cdc-analysis.md`.
2. `/speckit-plan` : choix de stack (mobile, base locale, synchro, back-office), modèle de données, contrats d'API.
3. `/speckit-tasks` : tâches par phase, dans l'ordre ci-dessus.
4. `/speckit-analyze` : cohérence spec / plan / tâches avant implémentation.
