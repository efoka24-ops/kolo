# Contrat du back-office Super admin TRU GROUP

Application web servie par Laravel sous `https://kolo.trugroup.cm/admin`. Références visuelles : maquettes « Super admin TRU GROUP », « Super admin · configuration », « Super admin · opérations », et la colonne droite de la « Carte des fonctionnalités ».

## Rôles

| Rôle | Peut |
| --- | --- |
| Super admin | Tout, y compris plans, règles et équipe |
| Support | Commerçants (lecture, suspension, transfert de propriété), tickets d'aide, communication |
| Finance | Abonnements, paiements, prolongations, remboursements |
| Lecture seule | Consulter les tableaux, sans action |

Toute action d'un agent est consignée dans `AdminAuditEntry`. Aucun rôle ne peut modifier ni supprimer une vente, un ticket ou une clôture, ni voir un PIN, ni lire les fiches clients des commerçants.

## Écrans

| Écran | Contenu | Données | Rôles |
| --- | --- | --- | --- |
| Vue d'ensemble | Commerces actifs, nouveaux, abonnés payants, revenu mensuel, montant encaissé, taux d'annulation ; inscriptions par semaine ; entonnoir d'activation ; santé de la synchro ; répartition des paiements ; « À traiter aujourd'hui » | Agrégats quotidiens pré-calculés | tous |
| Commerçants | Liste, recherche, filtres (payants, à risque, configuration incomplète) | `shops`, `devices`, agrégats | tous |
| Fiche commerçant | Infos légales, utilisateurs (e-mail et MSISDN marqués « non vérifié »), appareils, plan, activité ; suspendre, réactiver, transférer la propriété (litige sur une adresse ou un numéro), prolonger, export pour litige fiscal | idem + `subscriptions` | Support, Finance, Super admin |
| Abonnements | Répartition des plans, conversions, résiliations, paiements échoués et relances par e-mail | `subscriptions`, paiements | Finance, Super admin |
| Alertes et audit | Annulations > 10 %, écarts de caisse répétés, survente, PIN bloqués, commerces sans synchro > 24 h ; journal d'audit consultable par commerce (lecture seule) | `alerts`, `audit_entries` (sans données client) | tous |
| Configuration · Plans et tarifs | Prix, limites de produits, commerces, caissiers | `plans` | Super admin |
| Configuration · Règles et seuils | Seuil d'annulation, seuil d'écart de caisse, délai de synchro, règles de PIN | `settings` | Super admin |
| Configuration · Équipe et droits | Agents et rôles | `admin_users` | Super admin |
| Opérations · Paiements | Transactions mobile money, remboursements suite aux annulations | `payments` (sans MSISDN client complet) | Finance, Super admin |
| Opérations · Support | Messages reçus du formulaire de contact du site et de l'aide de l'application, avec statut (nouveau, en cours, clos) et agent assigné ; une copie de chaque message arrive aussi à tru.partners@trugroup.cm | `support_tickets` | Support, Super admin |
| Opérations · Communication | Messages aux commerçants par e-mail, par segment | `campaigns` | Support, Super admin |
| Opérations · Supervision technique | Versions installées, appareils actifs, erreurs de synchro, file d'attente | `devices`, `events` (statuts), `jobs` | Super admin |
