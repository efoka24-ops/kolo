# Tasks: Abonnements — essai, tarif selon la taille, accès suspendu jusqu'au paiement

**Entrées** : [spec.md](./spec.md), [plan.md](./plan.md). Tests : `php vendor/bin/phpunit` dans `server/`, `flutter test` dans `mobile/`.

## Phase 1 — Serveur : modèle et calcul (US1, US2, US4)

- [X] S001 [US1] Ajouter au schéma `shops.trial_ends_at`, `shops.access_until`, `shops.monthly_fee_fcfa`, les tables `subscription_entries` et `subscription_reminders`, la règle `trial_days` (90) dans `server/src/Db/KoloSchema.php` et `server/src/Support/Rules.php`
- [X] S002 [US2] Remplacer les paliers par les tailles `petite` 3 000, `moyenne` 5 000, `grande` 10 000 (limites nulles), désactiver `basique|standard|premium` et rattacher leurs commerces à `petite` dans `server/src/Db/PlanSeeder.php` ; retirer la limite de commerces de `ShopController` (le contrôle de caissiers de `MembershipProjector` reste, inactif car les tailles n'ont pas de limite)
- [X] S003 [US1] Créer `server/src/Billing/SubscriptionService.php` : essai à la création, initialisation des commerces existants (essai à partir de la mise en service), `recompute`, `state`, `setSize`, `recordPayment`, `extend`, `cancel`, avec écriture dans `change_log` pour redescendre la ligne `shop`
- [X] S004 [US1] Appeler l'essai dans `ShopController` et l'initialisation dans `/deploy/migrate`
- [X] S005 [US4] Exposer `subscription` dans la session (`server/src/Account/Sessions.php`) et `GET /api/v1/subscription` (`server/src/Controller/Api/SubscriptionController.php`), mettre à jour le contrat OpenAPI
- [X] S006 [US5] Rappels J-7, J-1, J0 une seule fois et reçu après paiement : `server/src/Billing/SubscriptionReminders.php`, gabarits `templates/emails/subscription_reminder.*` et `subscription_receipt.*`, appel depuis `sync/pull` et la page « Abonnements »
- [X] S007 Tests `server/tests/Billing/SubscriptionTest.php` : essai de 90 jours, paiement d'avance qui s'ajoute, paiement après échéance qui part du jour, annulation qui recalcule, prolongation, rappels uniques, état dans la session et `GET /subscription`, droits (Support refusé)

## Phase 2 — Back-office (US2, US4, US6)

- [X] S008 [US2] Fiche commerçant : bloc « Abonnement » (état, fin d'essai, échéance, taille, montant, aides à la décision : produits, équipe, appareils, CA 30 jours), formulaires « Taille et montant », « Enregistrer un paiement », « Prolonger », historique avec « Annuler » (Super admin) dans `templates/admin/merchant.html.twig` et `AdminOpsController`
- [X] S009 [US6] Page « Abonnements » : compteurs en essai, en règle, sous 7 jours, impayés, revenu attendu, encaissé ce mois, liste « À traiter », derniers paiements dans `templates/admin/subscriptions.html.twig`
- [X] S010 [US2] « Plans et tarifs » sur les tailles (tarif de référence, nombre de commerces qui suivent le tarif de référence) ; statut « Impayé » dans la liste des commerçants ; page d'accueil du site « 3 mois gratuits, puis selon la taille »
- [X] S011 Tests back-office dans `server/tests/Admin/AdminSubscriptionTest.php`

## Phase 3 — Application (US3, US4, US5)

- [X] S012 [US3] Base locale v5 (`shops.access_until`, `shops.monthly_fee_fcfa`), `ChangeApplier`, horloge protégée `SubscriptionClock` dans `mobile/lib/core/subscription/subscription_status.dart`, `subscriptionStatusProvider`
- [X] S013 [US3] Redirection du routeur quand l'accès est suspendu (pages sûres seulement) dans `mobile/lib/app/router.dart`
- [X] S014 [US4] Écran `/abonnement` (`mobile/lib/features/subscription/subscription_screen.dart`) : bloquant ou informatif, « J'ai payé, vérifier », entrée « Mon abonnement » dans Réglages
- [X] S015 [US5] Bandeau « Plus que N jours » sur « Jour »
- [X] S016 Tests : `redirectFor` bloqué/débloqué, horloge reculée, état calculé, écran (propriétaire et caissier)

## Phase 4 — Finitions

- [X] S017 Amender la constitution (section Paliers) et marquer US21/T141–T144/T149 comme remplacées dans la 001
- [X] S020 Délai de grâce réglable (`shops.blocked_after`, règle `grace_days`, état « En retard », rappels avant blocage) côté serveur, back-office et mobile, avec tests (FR-016)
- [X] S021 Contrôle des tailles dans le back-office : renommer, changer le montant, créer, masquer une taille inutilisée, avec tests (FR-017)
- [X] S019 [US3] Signaler dans les alertes du back-office les ventes datées d'après l'échéance d'un commerce impayé (FR-009, partie « signalées ») (alerte `sale_after_due`, une par jour, dans `SaleProjector`)
- [X] S018 Déployer, vérifier la migration (commerces existants en essai), publier un APK
