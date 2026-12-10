# Plan d'implémentation : Kolo · caisse mobile

**Branche** : `001-kolo-pos-mvp` | **Date** : 2026-12-10 | **Spec** : [spec.md](./spec.md) | **Phases** : [phases.md](./phases.md)

**Entrées** : spécification `specs/001-kolo-pos-mvp/spec.md`, constitution v1.0.0, maquettes Kolo (10 écrans caisse, 3 écrans Super admin TRU GROUP, identité, carte des fonctionnalités), contrainte d'hébergement Camoo.

## Résumé

Kolo est une caisse mobile offline-first pour les TPE camerounaises. Le plan retient :

- **Application caisse** : une seule base de code **Flutter** pour Android (phases 1 à 7) puis iOS (phase 8). Toute écriture métier va d'abord dans une base **SQLite** locale sous forme d'**événements**, puis part en arrière-plan vers le serveur.
- **Serveur** : **PHP 8.2+ / Laravel 11** sur l'hébergement mutualisé **Camoo** (`kolo.trugroup.cm`), base **MySQL 8.0**. Il expose l'API de synchronisation (réception idempotente par lots, envoi des changements par curseur) et sert le **back-office Super admin TRU GROUP** (rendu serveur Blade, sans Node sur le serveur).
- **Site web public** (vitrine Kolo) : servi par le même projet Laravel à la racine de `kolo.trugroup.cm` (accueil, fonctions, sans Internet, tarifs, questions fréquentes, aide, conditions, confidentialité, contact). Les tarifs sont lus dans la table `plans`, donc toujours identiques à ceux de l'application et du back-office.
- **Livraison** : GitHub Actions construit l'application PHP (dépendances Composer et CSS/JS compilés) puis la dépose par **FTP** ; les secrets restent dans les *GitHub Secrets* et dans un `.env` jamais versionné.

Les choix sont justifiés dans [research.md](./research.md) ; le modèle de données est dans [data-model.md](./data-model.md) ; les contrats d'API sont dans [contracts/](./contracts/) ; la validation de bout en bout est dans [quickstart.md](./quickstart.md).

## Contexte technique

| Rubrique | Choix |
| --- | --- |
| **Langages / versions** | Dart 3.x / Flutter 3.x stable (mobile) ; PHP ≥ 8.2 (serveur, version exacte disponible chez Camoo **à vérifier** au premier dépôt, voir quickstart §1) |
| **Dépendances principales (mobile)** | `drift` (SQLite typé), `riverpod` (état), `go_router`, `dio` (HTTP), `workmanager` (synchro en arrière-plan), `flutter_secure_storage` (jetons, sel du PIN), `local_auth` (biométrie), `mobile_scanner` (code-barres), `pdf` + `share_plus` (exports), `url_launcher` (wa.me), `flutter_local_notifications` (alertes locales hors ligne), `intl` / ARB (FR/EN), `uuid` |
| **Dépendances principales (serveur)** | Laravel 11, Laravel Sanctum (jetons par appareil), Blade + Alpine.js (back-office), Vite (compilation en CI uniquement), file d'attente `database` + planificateur déclenché par cron, Laravel Mail (SMTP `noreply@trugroup.cm`, envoi en file d'attente) pour les e-mails et notifications, client HTTP Laravel pour le mobile money |
| **Stockage** | SQLite sur le téléphone (source de vérité locale) ; MySQL 8.0 InnoDB `utf8mb4` sur Camoo (base `trugro9159_kolo`, hôte `localhost`) ; photos produits dans `storage/app/public` |
| **Tests** | Mobile : `flutter_test` (unitaires, widgets), `integration_test` (parcours jour 1, mode avion). Serveur : PHPUnit/Pest (unitaires, fonctionnels, contrats OpenAPI). Qualification : `docs/qualif/Cahier de test qualif Kolo.xlsx`, une feuille par phase |
| **Plateformes cibles** | Android 10+ (API 29), téléphone de référence 2 Go de RAM ; iOS 15+ en phase 8 ; navigateur de bureau récent pour le back-office |
| **Type de projet** | Mobile + API + back-office web + site vitrine public |
| **Objectifs de performance** | Panier < 200 ms ; encaissement < 60 s ; accès PIN < 3 s ; démarrage à froid < 4 s sur le téléphone de référence ; lot de synchro de 200 événements traité en < 2 s côté serveur |
| **Contraintes** | Offline-first (constitution I) ; hébergement mutualisé : pas de Node, pas de Docker, pas de processus permanent, pas de WebSocket, a priori pas de SSH ; donc tâches de fond par cron et migrations déclenchées par une route protégée ; montants en FCFA entiers ; FR/EN ; aucun mot de passe dans le dépôt |
| **Volume visé** | Lancement : ~1 000 à 2 000 commerces, ~5 000 téléphones ; ~50 écrans mobiles et ~15 écrans back-office ; seuil de bascule vers un VPS défini dans research.md §R9 |

## Vérification de la constitution

*Porte d'entrée : à passer avant la phase 0 de recherche, et à revérifier après la conception.*

| Principe | Comment le plan le respecte | Statut |
| --- | --- | --- |
| **I. Offline-first** | Écriture locale d'abord (SQLite + table `outbox`) ; synchro `workmanager` sans action utilisateur ; aucune fonction de caisse n'appelle le réseau ; mobile money et création de compte seuls dépendants du réseau, avec repli espèces/crédit | ✅ |
| **II. Journal immuable, numérotation sans trou** | Événements en ajout seul, corrections par écriture inverse ; chaîne SHA-256 par appareil (téléphone) et par commerce (serveur) ; numérotation par série d'appareil `C01-000123`, sans trou dans chaque série | ⚠️ conforme sous l'hypothèse A3 (série par téléphone) à valider fiscalement |
| **III. Rapide sur entrée de gamme** | Flutter compilé AOT, requêtes locales indexées, tableau de bord calculé en local, synchro en tâche de fond | ✅ |
| **IV. Données du commerçant** | Colonne `shop_id` sur toutes les tables, filtrée par une portée globale côté serveur ; export complet ZIP (CSV + JSON du journal) ; le back-office ne voit que des agrégats, jamais les fiches clients | ✅ |
| **V. Moindre privilège** | Matrice des droits (spec annexe A) appliquée dans l'application et dans des *policies* Laravel ; PIN haché sur le téléphone, jamais transmis ; rôles back-office distincts (Super admin, Support, Finance, Lecture seule) | ✅ |
| **VI. Paiement porté par l'opérateur** | Kolo n'enregistre qu'une référence de transaction ; vente validée sur rappel confirmé de l'opérateur ; aucun PIN ni secret de paiement stocké | ✅ |
| **VII. Tranches testables** | Découpage repris de phases.md ; chaque phase a sa feuille de qualification et ses scénarios dans quickstart.md | ✅ |
| **Workflow : arbitrage avant le plan** | `/speckit-clarify` n'a pas été exécuté ; les 4 points bloquants de cdc-analysis.md sont traités ici en **hypothèses de travail** (research.md §R10) | ⚠️ écart justifié ci-dessous |

**Résultat de la porte** : passée avec deux réserves suivies dans « Suivi de complexité ». Aucune réserve ne bloque les phases 0 à 4 ; A2 bloque la phase 5, A1 et A4 la phase 7.

**Revérification après conception** : le modèle de données et les contrats ne contiennent ni modification ni suppression d'écriture validée, ni PIN transmis, ni accès du back-office aux données nominatives (voir data-model.md §Règles transverses). La porte reste passée avec les mêmes réserves.

## Structure du projet

### Documentation (cette fonctionnalité)

```text
specs/001-kolo-pos-mvp/
├── spec.md
├── phases.md
├── cdc-analysis.md
├── plan.md              # ce fichier
├── research.md          # décisions techniques
├── data-model.md        # entités, événements, règles
├── quickstart.md        # validation de bout en bout
├── contracts/
│   ├── api-mobile.openapi.yaml   # auth, synchro, paiements
│   ├── evenements-synchro.md     # catalogue des événements métier
│   ├── back-office.md            # écrans et droits du Super admin
│   └── site-web.md               # pages et règles du site vitrine
└── tasks.md             # produit par /speckit-tasks
```

**Mises à jour du 2026-12-10** (décisions métier) : les codes de confirmation et d'activation s'affichent directement à l'écran, sans envoi ; seul le mot de passe oublié passe par un lien envoyé par e-mail. Les e-mails (bienvenue, alertes, abonnement) partent de `noreply@trugroup.cm`, sans notification push ; le SMS viendra plus tard. Les messages du site arrivent à `tru.partners@trugroup.cm` et dans le back-office. Voir research.md §R7, §R8, §R13 ; spec FR-001, FR-055, FR-056.

### Code source (racine du dépôt)

```text
mobile/                       # application Flutter (Android puis iOS)
├── lib/
│   ├── app/                  # thème Kolo, routes, i18n
│   ├── core/
│   │   ├── db/               # schéma drift, migrations locales
│   │   ├── events/           # journal local, chaîne d'empreintes, outbox
│   │   ├── sync/             # moteur de synchro, workmanager
│   │   ├── auth/             # session, PIN, biométrie
│   │   └── money/            # FCFA, rendu monnaie
│   └── features/             # un dossier par domaine
│       ├── onboarding/       # écrans 1 et 9 (connexion, inscription et commerce)
│       ├── dashboard/        # écran 2 (tableau du jour)
│       ├── sale/             # écran 3 (vente et encaissement), ticket
│       ├── cash_session/     # écran 4 (clôture de caisse)
│       ├── catalog/          # écran 5 (produits et stock)
│       ├── customers/        # écran 6 (clients et crédit)
│       ├── reports/          # écran 7 (rapports)
│       ├── subscription/     # écran 8 (abonnement)
│       └── settings/         # écran 10 (paramètres)
├── test/
└── integration_test/

server/                       # Laravel 11 (API + back-office)
├── app/
│   ├── Domain/               # Shop, Catalog, Sales, Cash, Customers, Audit, Billing
│   ├── Sync/                 # réception des lots, projections, curseur
│   ├── Http/Api/             # contrôleurs de l'API mobile
│   ├── Http/Admin/           # contrôleurs du back-office
│   ├── Http/Site/            # site vitrine public (accueil, tarifs, pages légales, contact)
│   ├── Mail/                 # e-mails bienvenue, mot de passe oublié, alertes, abonnement, copie support (FR/EN)
│   └── Integrations/         # MobileMoney (interface + adaptateurs)
├── database/migrations/
├── resources/views/admin/    # écrans Super admin (Blade)
├── resources/views/site/     # site vitrine (Blade, FR/EN)
├── resources/lang/{fr,en}/
├── public/                   # seul dossier exposé au web
├── tests/{Unit,Feature,Contract}/
└── .env.example              # gabarit sans aucun secret

deploy/
├── htaccess-racine           # redirige kolo.trugroup.cm vers server/public
└── README.md                 # procédure FTP et variables à saisir dans GitHub Secrets

.github/workflows/
├── server-ci.yml             # tests PHP, compilation, dépôt FTP (branche main)
└── mobile-ci.yml             # tests Flutter, APK de recette
```

**Choix de structure** : « mobile + API ». Le back-office et le site vitrine vivent dans le même projet Laravel que l'API (routes `/` pour le site, `/api/v1` pour l'application, `/admin` pour le back-office), car il lit les mêmes tables, partage les règles d'isolation et se déploie par le même FTP. Sur Camoo, le dossier du sous-domaine `/home/trugro9159/kolo` reçoit le contenu de `server/` ; un `.htaccess` à la racine renvoie toutes les requêtes vers `public/` et interdit l'accès au reste (research.md §R6).

## Suivi de complexité

| Écart | Pourquoi | Alternative plus simple écartée parce que |
| --- | --- | --- |
| Plan rédigé sans `/speckit-clarify` | Le choix de la pile et le socle (phase 0) ne dépendent d'aucun des 4 arbitrages ouverts ; attendre bloquerait tout le projet | Attendre l'arbitrage : aucune donnée nouvelle n'en sortirait pour les phases 0 à 4. Les hypothèses sont isolées (interface `MobileMoneyGateway`, table `plans` paramétrable, préfixe de série par appareil) pour être changées sans refonte |
| Numérotation par série d'appareil (A3) | Seule façon de garantir l'absence de trou hors ligne sur plusieurs téléphones (constitution II) | Série unique par commerce : impossible hors ligne sans réservation de plages, qui crée des trous quand un téléphone est perdu |
| Migrations déclenchées par une route HTTP protégée | Pas de SSH supposé sur le mutualisé Camoo | Import manuel par phpMyAdmin : source d'erreurs et non traçable. La route exige un jeton de déploiement (GitHub Secret), n'accepte que `POST` depuis la CI et ne fait que `migrate --force` |
