# Kolo Constitution

**Kolo · caisse mobile** (nom retenu le 2026-12-10 ; « DigiCaisse » dans le cahier des charges) est une application mobile de point de vente (POS) pour les TPE et commerces individuels (SOHO) du Cameroun, opérée par TRU GROUP en SaaS. Cette constitution fixe les règles qui s'imposent à toutes les spécifications, tous les plans et toutes les tâches.

Source : *DIGICAISSE — Cahier de charges fonctionnel v1.2* (ci-après « CDC »).

## Core Principles

### I. Offline-first : la caisse ne s'arrête jamais (NON-NEGOTIABLE)

Une coupure réseau ne doit jamais empêcher d'ouvrir une caisse, de vendre en espèces ou à crédit, d'émettre un ticket, d'enregistrer un mouvement ni de clôturer une session.

- Toute écriture métier est d'abord enregistrée localement sur le téléphone, puis synchronisée en arrière-plan, sans action de l'utilisateur.
- Seules les fonctions qui exigent le réseau par nature (paiement mobile money, OTP d'inscription, relance d'un client) peuvent être indisponibles hors ligne, avec un message clair et une solution de repli (espèces, crédit).
- Aucune donnée saisie n'est perdue : un événement non synchronisé reste sur le téléphone jusqu'à l'accusé de réception du serveur.

### II. Journal immuable et numérotation sans trou (NON-NEGOTIABLE)

C'est l'argument de confiance du produit et l'exigence de conformité du CDC §1.3.

- Une vente, un paiement, un mouvement de caisse ou un mouvement de stock validé n'est jamais modifié ni supprimé. Toute correction passe par une écriture inverse (annulation, avoir, ajustement), elle-même tracée.
- Chaque écriture porte l'auteur, le téléphone, la session de caisse et l'horodatage local et serveur.
- Les tickets sont numérotés séquentiellement sans trou, y compris lorsque plusieurs téléphones vendent hors ligne en même temps.
- Le journal d'audit est chaîné (chaque entrée référence l'empreinte de la précédente) afin qu'une altération soit détectable.

### III. Rapide sur un téléphone d'entrée de gamme

La cible a un téléphone Android d'entrée de gamme et un réseau instable.

- Encaissement complet en moins de 60 s par client ; mise à jour du panier en moins de 200 ms après un appui.
- Accès caissier en 2 à 3 s (PIN ou biométrie).
- Aucune fonction de caisse ne dépend d'un appel réseau bloquant.
- Interface utilisable sans formation : libellés simples, FR et EN, gros boutons, peu d'écrans entre l'ouverture et l'encaissement.

### IV. Le commerçant reste propriétaire de ses données

- Données isolées par commerce : aucun utilisateur ne voit les données d'un autre commerce.
- Export complet (ventes, stock, clients, caisse, journal) disponible à tout moment, y compris en cas de litige fiscal ou de départ du service.
- Les données personnelles des clients du commerçant (nom, MSISDN, encours) ne sont jamais réutilisées par TRU GROUP sans consentement explicite.
- Aucune donnée personnelle dans les journaux techniques ni dans les requêtes vers des services tiers au-delà du strict nécessaire.

### V. Moindre privilège et traçabilité des actions sensibles

- Trois rôles : Propriétaire, Gérant, Caissier. Chaque écran et chaque action vérifie le rôle, côté téléphone et côté serveur.
- Les actions sensibles (annulation, ajustement de stock, mouvement de caisse, modification de plafond de crédit, clôture avec écart) exigent un motif et sont consignées.
- Le PIN est lié au téléphone, jamais transmis en clair, avec verrouillage progressif après échecs.
- La détection de fraude produit des alertes, jamais des accusations : le système constate un écart, le gérant décide.

### VI. Le paiement est porté par l'opérateur de paiement

Kolo n'est qu'un intermédiaire technique pour le mobile money (KYC, KYA marchand et AML/CFT relèvent de l'opérateur). Kolo ne stocke jamais de PIN ni de donnée d'authentification de paiement. Un paiement n'est considéré comme encaissé qu'après confirmation de l'opérateur.

### VII. Livraison par tranches testables

Chaque phase livre un ensemble de user stories testables indépendamment, accompagné de ses cas de test de qualification (cas nominaux et contre-cas) dans le cahier de test. Une phase n'est pas close tant que son cahier de test n'est pas à 100 % OK sur les cas nominaux et les contre-cas.

## Contraintes de produit

- Android d'abord ; iOS à T+45 jours après la mise en service Android, avec parité fonctionnelle.
- Montants en FCFA, entiers, sans centimes ; séparateur de milliers par espace.
- Langues : français et anglais, choisies par commerce et modifiables par utilisateur.
- Abonnement (spec 002, amendement 1.1.0) : 3 mois d'essai gratuit, puis un montant mensuel selon la taille de la boutique, sans limite fonctionnelle. À l'échéance non payée, un délai de grâce réglable (3 mois par défaut) laisse la caisse vendre avec un avertissement ; ensuite le téléphone (même hors ligne) suspend les nouvelles ventes jusqu'au paiement ; une vente en cours se termine toujours, une session ouverte peut être clôturée, aucune donnée n'est perdue et le serveur accepte tous les événements. Un paiement enregistré rétablit l'accès immédiatement.

## Workflow de développement

- Toute fonctionnalité suit le cycle Spec Kit : `spec.md` → `/speckit-clarify` → `plan.md` → `tasks.md` → implémentation.
- Chaque user story est rattachée à son identifiant CDC (US-x.y) et à ses exigences (FR-xxx) ; chaque cas de test du cahier de qualification référence l'un et l'autre.
- Les écarts et les ambiguïtés du CDC sont consignés dans `cdc-analysis.md` et arbitrés par le métier avant le plan.

## Governance

Cette constitution prévaut sur toute autre pratique. Un amendement exige : une justification écrite, la mise à jour des spécifications concernées et l'accord du responsable produit TRU GROUP. Les revues de spécification et de code vérifient la conformité aux principes I à VII.

**Version**: 1.1.1 | **Ratified**: 2026-12-10 | **Last Amended**: 2026-12-24
