# Implementation Plan: Abonnements — essai, tarif selon la taille, accès suspendu jusqu'au paiement

**Branch**: `main` | **Date**: 2026-12-24 | **Spec**: [spec.md](./spec.md)

## Summary

Chaque commerce a une **date d'accès** (`access_until`, date du Cameroun, incluse). Elle vaut la fin de l'essai (création + 90 jours), puis avance à chaque paiement ou prolongation. Le serveur la calcule en rejouant un petit registre (`subscription_entries`) et la redescend aux téléphones par la synchro habituelle (`shop` dans `change_log`). Le téléphone compare cette date à « aujourd'hui » (heure du Cameroun, protégée contre le recul de l'horloge) et, si elle est dépassée, le routeur ne laisse ouvertes que les pages sûres : finir l'encaissement en cours, clôturer la caisse, consulter les ventes, « Mon abonnement ». Les anciens paliers Basique, Standard et Premium deviennent des **tailles** (Petite, Moyenne, Grande) dans la table `plans`, sans limites.

## Technical Context

Identique à la 001 : Symfony 6.4 / PHP 8.1 / DBAL, MySQL 8 sur Camoo (SQLite en test), schéma additif `KoloSchema` appliqué par `/deploy/migrate` ; Flutter 3.38 / drift / riverpod 3 / go_router. Pas de tâche planifiée sur l'hébergement : les rappels sont envoyés « au passage » (à chaque `sync/pull` d'un téléphone du commerce et à l'ouverture de la page « Abonnements »), une seule fois par étape grâce à une contrainte d'unicité.

## Constitution Check

| Principe | Respect |
|---|---|
| I. Offline-first, la caisse ne s'arrête jamais | Le blocage est calculé sur le téléphone sans réseau. Une vente en cours se termine (la page d'encaissement reste ouverte), une session ouverte se clôture. **Note** : bloquer la *nouvelle* vente d'un commerce impayé est une décision commerciale explicite de l'utilisateur, pas une dépendance réseau ; elle ne contredit pas I. |
| II. Rien n'est effacé | Les paiements annulés restent visibles (`cancelled_at`), l'échéance est recalculée. Le serveur accepte tous les événements, même ceux d'après l'échéance. |
| Paliers (section « Paliers d'abonnement ») | **Amendement** : les paliers à limites sont remplacés par des tailles à tarif ; « dépasser une limite ne bloque jamais une vente en cours » reste vrai et s'étend à l'échéance. La constitution est mise à jour (version mineure). |
| Mobile money | Un paiement en ligne ne compte qu'après confirmation de l'opérateur (phase 5) ; en attendant, un agent Finance l'enregistre. |

## Data Model

**`shops` (colonnes ajoutées)** : `trial_ends_at` (date `YYYY-MM-DD`, nullable), `access_until` (date, nullable : nul = pas encore initialisé → accès ouvert), `monthly_fee_fcfa` (entier nullable : nul = tarif de la taille). `plan_code` contient désormais la taille (`petite|moyenne|grande`).

**`plans`** : nouvelles lignes `petite` (3 000), `moyenne` (5 000), `grande` (10 000), limites nulles, `report_level = full` ; `basique|standard|premium` passent `active = false` et les commerces qui les portent sont rattachés à `petite`.

**`subscription_entries`** : `id`, `shop_id`, `kind` (`payment|extension`), `months` (paiement : 1, 3, 6, 12), `days` (prolongation : 1 à 366), `amount_fcfa`, `method` (`trugroup_money|cash|transfer|other`), `reference` (64), `note` (255), `recorded_by` (id agent ou `operator`), `created_at`, `period_start`, `period_end`, `cancelled_at`, `cancelled_by`, `cancel_reason`.

**`subscription_reminders`** : `shop_id`, `due_date`, `step` (`d7|d1|d0`), `sent_at` ; clé primaire (`shop_id`, `due_date`, `step`).

**Règle** `trial_days` (90) dans `Rules`.

**Calcul** (`SubscriptionService::recompute`) : `access_until = trial_ends_at` ; pour chaque entrée non annulée par ordre de création : `base = max(access_until, veille de la date de l'entrée)` ; paiement → `base + months mois` ; prolongation → `base + days jours`. État : `trial` si aucun paiement actif et `aujourd'hui ≤ access_until`, `paid` si paiement actif et `aujourd'hui ≤ access_until`, `unpaid` sinon. La suspension manuelle (`status = suspended`) reste à part et prime.

## Interfaces

- `Session.memberships[].subscription` et `GET /api/v1/subscription` : `{state, access_until, trial_ends_at, size, size_name, monthly_fee_fcfa, server_date}` ; le propriétaire reçoit aussi `payments` (date, mois, montant, période) et `support_email`.
- `shop` dans `sync/pull` : la ligne complète, donc `access_until` et `monthly_fee_fcfa`.
- Back-office : `POST /admin/commercants/{id}/taille`, `/paiement`, `/paiement/{entry}/annuler`, `/prolonger` (réécrit) ; « Abonnements » refaite ; « Plans et tarifs » sur les tailles.
- E-mails : `subscription_receipt`, `subscription_reminder`.

## Mobile

- Base locale v5 : `shops.access_until`, `shops.monthly_fee_fcfa`, `sync_state.max_seen_time`.
- `SubscriptionClock` : « maintenant » = max(heure locale, dernière heure vue) ; la dernière heure vue est mémorisée à chaque ouverture et à chaque réponse du serveur.
- `subscriptionStatusProvider` : `locked` si `access_until` connue et `date Cameroun(maintenant) > access_until` ; `daysLeft` pour le bandeau.
- `redirectFor(..., subscriptionLocked)` : pages laissées ouvertes `/abonnement`, `/vendre/encaisser`, `/caisse/cloturer`, `/ventes`, `/ventes/…`, `/reglages` ; tout le reste → `/abonnement`.
- Écran `/abonnement` : bloquant (propriétaire : montant, moyens de paiement, historique ; autres : « Contactez le propriétaire ») et « J'ai payé, vérifier » (appel `GET /subscription`, mise à jour de la ligne `shops`).
- Bandeau J-7 sur « Jour ».

## Ce qui change dans la 001

US21 et T141 à T144 sont remplacées par cette fonctionnalité ; T149 (Abonnements) est couverte ici. La page d'accueil du site présente « 3 mois gratuits, puis selon la taille ».
