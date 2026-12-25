---
description: "Liste des tâches d'implémentation de Kolo · caisse mobile"
---

# Tâches : Kolo · caisse mobile

**Entrées** : `specs/001-kolo-pos-mvp/` — [plan.md](./plan.md), [spec.md](./spec.md), [phases.md](./phases.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/](./contracts/), [quickstart.md](./quickstart.md)

**Tests** : la spec ne demande pas de TDD. Seuls les tests exigés par la constitution sont inclus : idempotence de la synchro et chaîne d'audit (principe II, SC-007, SC-008, SC-009), calcul de clôture (SC-010), parcours « jour 1 » (SC-003), plus la mise à jour du cahier de qualification à chaque phase (principe VII).

**Organisation** : les tâches suivent le découpage de [phases.md](./phases.md). Chaque user story est une tranche testable seule. Le site public porte l'étiquette `[SITE]` (exigence FR-056, sans user story) et sort en phase 1.

## Note d'implémentation (2026-12-10) : Symfony 6.4 au lieu de Laravel 11

Le serveur Camoo fonctionne en PHP 8.1 (version non modifiable par `.htaccess`). Laravel 11 exige PHP 8.2, et Laravel 10 est bloqué par des avis de sécurité Composer. Le serveur utilise donc **Symfony 6.4 LTS** (correctifs de sécurité jusqu'en 11/2027) avec Doctrine DBAL. Les tâches gardent leur intention ; les chemins changent :

| Laravel (tâches) | Symfony (réel) |
| --- | --- |
| `server/database/migrations/` | `server/src/Db/KoloSchema.php` (schéma unique) appliqué en ajout seul par `SchemaUpdater` via `POST /deploy/migrate` |
| `server/app/Http/Api/…`, `routes/api.php` | `server/src/Controller/Api/` (routes en attributs) |
| `server/app/Sync/…` | `server/src/Sync/` et `server/src/Sync/Projector/` |
| Sanctum, `EnsureDeviceActive` | `server/src/Http/ApiAuth.php` (jeton d'appareil haché) |
| Blade `resources/views/` | Twig `server/templates/` |
| `php artisan test` | `php vendor/bin/phpunit` (SQLite) |
| GitHub Actions FTP | `deploy/deploy.sh` (archive + dépaquetage par jeton ; secrets dans `deploy/*.env` non versionnés) |

Particularités de l'hébergement : la racine web est la racine FTP (`/home/trugro9159/kolo`), le code est dans `app/` (interdit au web) ; `.htaccess` refuse `Options`, `DirectoryIndex` et `ExpiresActive` ; tout POST vers une URL contenant « contact » est bloqué par le pare-feu (le formulaire envoie vers `/nous-ecrire`) ; HTTPS pas encore actif sur `kolo.trugroup.cm`.

## Format : `[ID] [P?] [Story] Description`

- **[P]** : peut être faite en parallèle (fichiers différents, pas de dépendance sur une tâche non terminée).
- **[Story]** : user story concernée (US1 à US23) ou `[SITE]`.
- Chemins : `mobile/` (Flutter), `server/` (Laravel 11), `deploy/`, `.github/workflows/`, `docs/qualif/`.

## Règles permanentes

- **Aucun secret dans le dépôt** : mots de passe FTP, MySQL, SMTP, jeton de déploiement uniquement dans `server/.env` (ignoré par Git) et dans les *GitHub Secrets*. `server/.env.example` ne contient que des noms de variables vides.
- **Montants** en entiers FCFA, quantités en `DECIMAL(12,3)`, identifiants UUID créés par le téléphone, horodatages UTC.
- **Ajout seul** pour ventes, paiements, mouvements de caisse et de stock, remboursements, points, événements, audit : jamais d'`UPDATE` ni de `DELETE` applicatif sur ces tables.
- **Textes** FR et EN dans `mobile/lib/app/l10n/app_fr.arb`, `app_en.arb` et `server/lang/{fr,en}/`, ton Kolo : phrases courtes, chiffres d'abord, jamais d'accusation sur un écart.

---

## Mise en place (infrastructure partagée)

**But** : créer le dépôt, les deux projets et la chaîne de livraison.

- [X] T001 Créer l'arborescence du dépôt selon plan.md (`mobile/`, `server/`, `deploy/`, `.github/workflows/`) avec un `README.md` racine décrivant les trois parties et un `.gitignore` racine excluant `server/.env`, `server/vendor/`, `server/node_modules/`, `server/storage/*.key`, `mobile/build/`, `*.jks`, `*.keystore`, `key.properties`
- [X] T002 Initialiser le projet Laravel 11 dans `server/` (PHP ≥ 8.2) avec Sanctum, configurer `server/config/app.php` (fuseau `Africa/Douala`, langues `fr` par défaut et `en`) et `server/.env.example` avec les variables vides `APP_KEY`, `DB_*`, `MAIL_HOST=mx-dc03.ewodi.net`, `MAIL_PORT`, `MAIL_ENCRYPTION`, `MAIL_USERNAME=noreply@trugroup.cm`, `MAIL_PASSWORD=`, `MAIL_FROM_ADDRESS=noreply@trugroup.cm`, `SUPPORT_INBOX=tru.partners@trugroup.cm`, `DEPLOY_TOKEN=`, `SUNGKU_BASE_URL=`, `SUNGKU_API_KEY=`, `SUNGKU_WEBHOOK_SECRET=`
- [X] T003 [P] Initialiser le projet Flutter dans `mobile/` (identifiant `cm.trugroup.kolo`, Android minSdk 29) et ajouter dans `mobile/pubspec.yaml` : `drift`, `sqlite3_flutter_libs`, `flutter_riverpod`, `go_router`, `dio`, `workmanager`, `flutter_secure_storage`, `local_auth`, `mobile_scanner`, `pdf`, `share_plus`, `url_launcher`, `flutter_local_notifications`, `intl`, `uuid`, `crypto`
- [X] T004 [P] Configurer l'analyse et le formatage : `mobile/analysis_options.yaml` (flutter_lints strict) et `server/pint.json` (Laravel Pint, PSR-12) — *Réalisé :* analyse Dart stricte (strict-raw-types, strict-inference, règles en plus) ; côté serveur php-cs-fixer (règles @Symfony, `server/.php-cs-fixer.dist.php`) à la place de Pint
- [X] T005 [P] Ajouter l'identité Kolo au mobile : couleurs `#0B5D3B`, `#14804F`, `#3FAE7A`, `#E8A33D`, `#E8F4ED`, `#14201A` et polices Bricolage Grotesque (montants, titres) et Instrument Sans (interface) embarquées dans `mobile/assets/fonts/`, thème dans `mobile/lib/app/theme.dart`
- [X] T006 [P] Ajouter les mêmes couleurs et polices au serveur pour le back-office et le site dans `server/resources/css/kolo.css` (compilé par Vite en CI) et le logo dans `server/public/images/` — *Réalisé :* `server/public/css/site.css` et `admin.css` écrits à la main (pas de Node chez Camoo, donc pas de Vite), polices dans `server/public/fonts/`, logo dans `server/public/img/`
- [X] T007 [P] Créer `deploy/htaccess-racine` : réécriture de toutes les requêtes vers `public/`, refus d'accès à `.env`, `vendor/`, `storage/`, `app/`, `database/`, `config/`, redirection HTTP vers HTTPS ; et `deploy/README.md` décrivant la procédure FTP, la liste des *GitHub Secrets* (`FTP_HOST`, `FTP_USER`, `FTP_PASSWORD`, `DEPLOY_TOKEN`) et la création manuelle unique du `.env` de production — *Réalisé :* `deploy/web.htaccess` (racine) et `deploy/app.htaccess` (code interdit), procédure dans `deploy/README.md` , redirection HTTP → HTTPS faite par l'hébergeur
- [X] T008 Créer `.github/workflows/server-ci.yml` : sur push et pull request, PHP 8.2, `composer install`, Pint, `php artisan test` ; sur `main` seulement : `composer install --no-dev --optimize-autoloader`, `npm ci && npm run build`, dépôt FTP incrémental de `server/` vers `/home/trugro9159/kolo` (action `SamKirkland/FTP-Deploy-Action`, exclusions `.env`, `storage/logs/`, `node_modules/`), copie de `deploy/htaccess-racine` en `.htaccess`, puis `POST https://kolo.trugroup.cm/deploy/migrate` avec l'en-tête `X-Deploy-Token: ${{ secrets.DEPLOY_TOKEN }}` — *Réalisé :* la CI lance audit des dépendances, style et tests ; le déploiement se fait par `deploy/deploy.sh` (voir la note d'implémentation)
- [X] T009 [P] Créer `.github/workflows/mobile-ci.yml` : `flutter analyze`, `flutter test`, construction d'un APK de recette publié comme artefact (signature de recette, clé hors dépôt)
- [X] T010 Créer la route protégée de migration dans `server/routes/deploy.php` et `server/app/Http/Controllers/DeployController.php` : `POST` uniquement, comparaison à temps constant de `X-Deploy-Token` avec `DEPLOY_TOKEN`, exécute `migrate --force` puis `config:cache`, `route:cache`, `view:cache`, répond 404 si le jeton est absent ou faux, journalise l'appel sans le jeton
- [X] T011 [P] Créer `server/routes/api.php` avec `GET /api/v1/health` (200, version, heure serveur) et la structure de routes `/` (site), `/api/v1` (application), `/admin` (back-office) dans `server/bootstrap/app.php`

**Point de contrôle** : la CI passe, un dépôt sur `main` met en ligne `https://kolo.trugroup.cm/api/v1/health`, et `/.env`, `/vendor/`, `/storage/` répondent 403 ou 404 (quickstart §3).

---

## Phase 0 — Fondations techniques (bloquant)

**But** : rendre possibles les principes non négociables avant toute fonction visible.

**⚠️ Aucune user story ne commence avant la fin de cette phase.**

### Serveur

- [X] T012 Créer les migrations du socle dans `server/database/migrations/` : `users` (`email` unique nullable, « obligatoire pour le propriétaire, facultatif pour gérant et caissier », `email_verified_at`, `msisdn` unique « +237 et 9 chiffres », `msisdn_verified_at`, `name`, `password_hash`, `status` `active|disabled`, `locale`), `shops` (`status` `incomplete|active|suspended`, `plan_code`, `plan_expires_at`, `tax_regime` `liberatoire|simplifie|reel`, `locale` `fr|en`), `memberships` (`role` `owner|manager|cashier`, `can_cancel_sales`, `status`), `devices` (`series_prefix` unique par `shop_id`, `series_status` `open|closed`, `last_seq_received`, `last_sync_at`, `status` `active|suspended`), toutes avec UUID en `BINARY(16)`, InnoDB, utf8mb4
- [X] T013 Créer la migration `events` dans `server/database/migrations/` : `event_id` unique, `shop_id`, `device_id`, `device_seq`, contrainte unique `(device_id, device_seq)`, `type`, `payload` JSON, `occurred_at`, `received_at`, `prev_hash`, `hash` (64 hexa), `status` `applied|rejected|flagged`, index `(shop_id, received_at)`
- [X] T014 [P] Créer la migration `audit_entries` (`shop_id`, `event_id`, `actor_id`, `action`, `object_type`, `object_id`, `before` JSON, `after` JSON, `prev_hash`, `hash`) et `alerts` (`type` parmi `low_stock`, `expiry_30`, `expiry_7`, `expiry_1`, `oversell`, `cancel_ratio`, `no_sync`, `pin_failures`, `negative_balance`, `subject_ref`, `recipient_role`, `status` `open|closed`) dans `server/database/migrations/`
- [X] T015 [P] Créer les migrations techniques `confirmation_codes` (`email_hash?`, `user_id?`, `code_hash`, `purpose` `signup|new_device|staff_activation`, `channel` `screen|owner_screen`, `device_id`, `ip_hash`, `expires_at`, `attempts`), `password_resets` (`token_hash`, `expires_at` 30 min, `used_at`), `outgoing_mails` (`template`, `recipient_hash`, `locale`, `status` `queued|sent|failed`, `attempts`), `jobs` et `failed_jobs` (file `database`) dans `server/database/migrations/`
- [X] T016 Implémenter l'isolation par commerce : portée globale `ShopScope` et trait `BelongsToShop` dans `server/app/Domain/Shared/`, qui filtre toute requête par le `shop_id` du jeton (FR-052) et lève une exception si aucun commerce n'est résolu
- [X] T017 [P] Implémenter les modèles Eloquent `User`, `Shop`, `Membership`, `Device` dans `server/app/Domain/Shop/Models/` et une garde « ajout seul » (`AppendOnly` : lève une exception sur `update` et `delete`) dans `server/app/Domain/Shared/AppendOnly.php`
- [X] T018 Implémenter l'authentification par appareil : jetons Sanctum liés à `device_id` et `shop_id`, middleware `EnsureDeviceActive` (refuse un appareil `suspended` ou un utilisateur `disabled`) dans `server/app/Http/Middleware/EnsureDeviceActive.php`
- [X] T019 Implémenter les *policies* de la matrice des droits (spec annexe A) dans `server/app/Policies/` et un service `RoleMatrix` dans `server/app/Domain/Shop/RoleMatrix.php` réutilisé par la réception des événements
- [X] T020 Implémenter la chaîne d'empreintes serveur : `HashChain::compute(prevHash, canonicalJson(payload), deviceId, deviceSeq)` en SHA-256 avec JSON canonique (clés triées, sans espaces) dans `server/app/Domain/Audit/HashChain.php`, et la commande `php artisan kolo:verify-chain {shop}` dans `server/app/Console/Commands/VerifyChain.php`
- [X] T021 Implémenter `POST /api/v1/sync/push` dans `server/app/Http/Api/SyncPushController.php` et `server/app/Sync/EventIngestor.php` selon contracts/api-mobile.openapi.yaml : lot ≤ 200 trié par `device_seq`, insertion idempotente (`duplicate` si `event_id` déjà présent), contrôle de continuité de `device_seq` (trou → 409 et appareil `suspended` + alerte), vérification de la chaîne, contrôle des droits via `RoleMatrix`, accusé par événement `applied|duplicate|flagged|rejected`, le tout en transaction
- [X] T022 Implémenter le registre des projecteurs dans `server/app/Sync/ProjectorRegistry.php` (un projecteur par type d'événement de contracts/evenements-synchro.md, appelé par `EventIngestor`) et l'écriture de `audit_entries` chaînée par commerce dans `server/app/Domain/Audit/AuditWriter.php`
- [X] T023 Implémenter `GET /api/v1/sync/pull` dans `server/app/Http/Api/SyncPullController.php` : changements du commerce postérieurs au curseur (table `change_log` alimentée par les projecteurs), pages de 500 (max 1 000), `next_cursor`, `has_more`
- [X] T024 [P] Implémenter l'attribution des préfixes de série (`C01`, `C02`…) à l'enrôlement d'un appareil et la fermeture d'une série à la réinstallation dans `server/app/Domain/Shop/DeviceSeries.php` (research.md §R4) — *Réalisé :* `server/src/Account/Devices.php` ; une réinstallation (même personne, même modèle, même commerce) ferme l'ancienne série avec son dernier numéro, sans rien révoquer ; si l'ancien téléphone envoie encore des ventes, sa série est rouverte
- [X] T025 [P] Implémenter le canal d'envoi interchangeable : interface `NotificationChannel` et adaptateur `MailChannel` (SMTP `noreply@trugroup.cm`, file `database`, gabarits Blade FR/EN aux couleurs Kolo avec version texte) dans `server/app/Mail/` et `server/app/Domain/Notifications/`, journal `outgoing_mails` sans adresse en clair ; prévoir l'emplacement d'un futur `SmsChannel` sans l'implémenter
- [X] T026 [P] Configurer le planificateur dans `server/routes/console.php` (`queue:work --stop-when-empty` chaque minute, agrégats quotidiens, alertes `no_sync`) pour la tâche cron Camoo `php artisan schedule:run` — *Réalisé :* `server/src/Ops/Scheduler.php`, au plus un passage par heure, déclenché par une synchro, par `POST /deploy/cron` ou `bin/console kolo:cron` ; rappels d'abonnement et alertes `no_sync`. Pas de file d'attente (e-mails envoyés tout de suite) ni d'agrégat précalculé
- [X] T027 Écrire les tests d'idempotence de la synchro dans `server/tests/Feature/Sync/SyncPushTest.php` : rejeu d'un lot → aucun doublon ; lot interrompu puis renvoyé → aucun manque ; trou de séquence → 409 et appareil suspendu ; chaîne altérée → 409
- [X] T028 [P] Écrire les tests de la chaîne d'audit et de l'isolation dans `server/tests/Unit/Audit/HashChainTest.php` et `server/tests/Feature/Shop/ShopIsolationTest.php` (un jeton du commerce A ne lit aucune donnée du commerce B)

### Mobile

- [X] T029 Créer le schéma drift du socle dans `mobile/lib/core/db/database.dart` : tables `local_events` (ajout seul, `event_id`, `device_seq`, `type`, `payload`, `occurred_at`, `prev_hash`, `hash`), `outbox` (`event_id`, `attempts`, `last_error`, `sent_at`), `sync_cursor` (`cursor`, `last_success_at`), `device_info` (`device_id`, `series_prefix`, `next_ticket_no`, `next_device_seq`)
- [X] T030 Implémenter l'écriture transactionnelle `EventStore.record(type, payload, applyProjection)` dans `mobile/lib/core/events/event_store.dart` : dans une seule transaction SQLite, mise à jour des tables de lecture, ajout dans `local_events` avec `device_seq` suivant et empreinte SHA-256 chaînée (même JSON canonique que T020), ajout dans `outbox`
- [X] T031 Implémenter le moteur de synchro dans `mobile/lib/core/sync/sync_engine.dart` : envoi par lots de 200 dans l'ordre `device_seq`, retrait de l'outbox seulement après accusé, puis `pull` jusqu'à `has_more=false`, application des changements, mise à jour de `last_success_at` ; déclenchement par `workmanager` (15 min), au retour du réseau et après chaque vente si le réseau est là, dans `mobile/lib/core/sync/sync_scheduler.dart`
- [X] T032 [P] Implémenter le client API `dio` avec jeton d'appareil en stockage sécurisé, en-tête `Accept-Language` et gestion des erreurs `Error` du contrat dans `mobile/lib/core/api/api_client.dart`
- [X] T033 [P] Implémenter les utilitaires FCFA dans `mobile/lib/core/money/fcfa.dart` : formatage avec espace des milliers et suffixe « F », décomposition du rendu en billets et pièces (10 000, 5 000, 2 000, 1 000, 500, 100, 50, 25, 10, 5) (FR-022)
- [X] T034 [P] Mettre en place l'i18n (`mobile/lib/app/l10n/app_fr.arb`, `app_en.arb`), le routeur `go_router` et la coquille de navigation à 5 onglets Jour, Vendre, Stock, Clients, Rapports dans `mobile/lib/app/router.dart` et `mobile/lib/app/shell.dart`
- [X] T035 Écrire le test de la sortie de phase 0 dans `mobile/integration_test/sync_two_devices_test.dart` : deux appareils hors ligne créent chacun 50 événements factices, puis synchronisent ; le serveur contient exactement 100 événements, `device_seq` continu par appareil, chaîne valide — *Réalisé sans téléphone :* `mobile/test/sync/two_devices_test.dart` (deux téléphones hors ligne, 2 × 50 événements, coupure réseau puis synchro avec le vrai moteur) produit les envois exacts, rejoués sur la vraie API par `server/tests/Api/TwoDevicesSyncTest.php` (alternés, puis renvoyés : 100 événements, séquence continue, chaîne valide, aucun doublon)
- [X] T036 [P] Ajouter la feuille « P0 Fondations » au cahier de qualification en complétant `docs/qualif/cases.py` puis en régénérant `docs/qualif/Cahier de test qualif Kolo.xlsx` avec `docs/qualif/build_cahier.py` — *Réalisé :* 15 cas (9 nominaux, 6 contre-cas) ; `build_cahier.py` sait maintenant régénérer le cahier à partir de lui-même

**Point de contrôle** : un événement factice créé hors ligne sur deux téléphones arrive une seule fois au serveur, dans l'ordre, avec une chaîne d'audit valide.

---

## Phase 1 — MVP caisse « jour 1 » (P1) 🎯 MVP

### User Story 1 — Inscription du propriétaire et création du commerce (P1)

**But** : un commerçant s'inscrit, crée son commerce sans RCCM ni NIU et arrive sur un tableau de bord vide.

**Test indépendant** : un nouveau numéro s'inscrit, crée son commerce avec nom, secteur et langue seulement, et accède au tableau de bord vide en moins de 5 minutes.

- [X] T037 [US1] Implémenter `POST /api/v1/auth/code` dans `server/app/Http/Api/Auth/ConfirmationCodeController.php` : code de 6 chiffres renvoyé dans la réponse (décision du 2026-12-10, pas d'envoi), stocké haché, usage unique, 5 minutes ; 409 si e-mail ou MSISDN déjà inscrit ; 429 au-delà de 5 demandes par appareil et par IP dans l'heure
- [X] T038 [US1] Implémenter `POST /api/v1/auth/signup` dans `server/app/Http/Api/Auth/SignupController.php` : vérifie `challenge_id` + code, crée `User` (mot de passe Argon2id, `email_verified_at` et `msisdn_verified_at` nuls), enrôle l'appareil, renvoie `Session` ; envoie l'e-mail de confirmation d'inscription (sans code) via `NotificationChannel`
- [X] T039 [US1] Implémenter `POST /api/v1/shops` dans `server/app/Http/Api/ShopController.php` et le projecteur `shop.created` / `shop.updated` dans `server/app/Sync/Projectors/ShopProjector.php` : statut `incomplete` tant que RCCM ou NIU manque, `active` quand les deux sont saisis, création du client « Client Divers » (`is_default`, non supprimable, plafond 0, sans points), création de la membership `owner` qui est aussi caissier, attribution du préfixe de série
- [X] T040 [P] [US1] Implémenter `POST /api/v1/auth/login` (mot de passe + code `new_device` affiché) et `POST /api/v1/auth/password-reset` (lien valable 30 min envoyé à l'e-mail du compte, réponse identique si le compte n'existe pas) dans `server/app/Http/Api/Auth/LoginController.php` et `PasswordResetController.php`, avec la page web de nouveau mot de passe `server/resources/views/auth/reset.blade.php`
- [X] T041 [US1] Créer l'écran d'inscription (maquette « 9 · Inscription et commerce », étape 1 sur 4) dans `mobile/lib/features/onboarding/signup_screen.dart` : nom, e-mail, téléphone +237, mot de passe ; bouton « Continuer » (et non « Recevoir mon code par SMS »)
- [X] T042 [US1] Créer l'écran de confirmation dans `mobile/lib/features/onboarding/confirm_code_screen.dart` : le code renvoyé par le serveur s'affiche déjà rempli, l'utilisateur appuie sur « Continuer » ; code expiré → nouveau code demandé sans ressaisir le formulaire ; e-mail ou numéro déjà inscrit → renvoi vers « Me connecter » ou « Mot de passe oublié »
- [X] T043 [US1] Créer l'écran de création du commerce dans `mobile/lib/features/onboarding/shop_form_screen.dart` (nom obligatoire, adresse, RCCM, NIU, secteur, régime fiscal, langue) qui enregistre l'événement `shop.created` via `EventStore` et ouvre le tableau de bord
- [X] T044 [P] [US1] Créer les écrans « Me connecter » et « Mot de passe oublié » dans `mobile/lib/features/onboarding/login_screen.dart` et `forgot_password_screen.dart`
- [X] T045 [US1] Ajouter les cas de la feuille « P1 MVP caisse » pour US1 (6 scénarios d'acceptation, contre-cas compris) dans `docs/qualif/cases.py` — *Réalisé :* feuille « P1 MVP caisse » réécrite selon l’application réelle (code affiché à l’écran, connexion, mot de passe oublié) avec ses contre-cas

**Point de contrôle** : US1 testable seule.

### User Story 2 — Catalogue minimal : produits et catégories (P1)

**But** : créer vite un produit (nom + prix) et des catégories colorées qui structurent la grille de caisse.

**Test indépendant** : créer 5 produits dont un sans prix d'achat ni photo, et les retrouver dans la grille de caisse par catégorie.

- [X] T046 [P] [US2] Créer les tables drift `categories` (`name`, `color`, `is_food`) et `products` (`name`, `sale_price` > 0, `last_purchase_price?`, `unit` `piece|kg|g|l|ml|pack`, `pack_size?`, `barcode?` unique par commerce, `alert_threshold` 5 par défaut, `expiry_date?`, `photo_path?`, `stock_qty`, `active`) et `stock_movements` dans `mobile/lib/core/db/catalog_tables.dart` — *Réalisé :* tables `categories`, `products`, `stock_movements` en SQL brut dans `mobile/lib/core/db/database.dart` (pas de génération drift)
- [X] T047 [P] [US2] Créer les migrations serveur `categories`, `products`, `stock_movements` (`type` `initial|in|out|sale|sale_cancel|adjust|import`, `qty` signée, `resulting_qty`, `reason?`, `ref_type`, `ref_id`) dans `server/database/migrations/` et les projecteurs `category.upserted`, `product.created`, `product.updated`, `product.deactivated` dans `server/app/Sync/Projectors/CatalogProjector.php` (code-barres en double entre deux téléphones → alerte)
- [X] T048 [US2] Implémenter le service catalogue dans `mobile/lib/features/catalog/catalog_service.dart` : validation (nom requis, prix de vente > 0, code-barres unique dans le commerce), stock initial → mouvement `initial`, désactivation au lieu de suppression si le produit a été vendu (FR-019)
- [X] T049 [US2] Créer le formulaire produit rapide dans `mobile/lib/features/catalog/product_form_screen.dart` (nom et prix obligatoires, autres champs repliés, photo par l'appareil photo, scan du code-barres) et l'écran des catégories avec couleur dans `mobile/lib/features/settings/categories_screen.dart` — *Réalisé :* formulaire dans `mobile/lib/features/catalog/catalog_screens.dart`, photo par l'appareil photo (`product_photos.dart`, gardée sur le téléphone, jamais envoyée, conservée à la synchro), catégories avec couleur dans `categories_screen.dart`
- [X] T050 [US2] Créer la liste « Produits et stock » (maquette 5, onglet Tous) dans `mobile/lib/features/catalog/products_screen.dart` avec le bouton « + Produit »
- [X] T051 [US2] Ajouter les cas US2 à la feuille « P1 MVP caisse » dans `docs/qualif/cases.py` — *Réalisé :* cas catalogue, photo, catégories, mouvements de stock, retrait du catalogue

### User Story 3 — Vendre en espèces et remettre le ticket (P1)

**But** : composer un panier, encaisser en espèces, lire le rendu, envoyer le ticket sur WhatsApp.

**Test indépendant** : riz × 2 (4 000 F), reçu 5 000, « Rendu : 1 000 F », ticket envoyé par WhatsApp.

- [X] T052 [P] [US3] Créer les tables drift `sales` (`ticket_no` `C01-000123`, `subtotal`, `discount_total`, `total`, `change_given`, `status` `validated|cancelled`, `cancels_sale_id?`), `sale_lines` (`name_snapshot`, `unit_price_snapshot`, `qty`, `line_total`, `purchase_price_snapshot?`), `payments` (`method` `cash|mobile_money|credit`, `amount`, `operator_ref?`, `status` `pending|confirmed|failed|refunded`) dans `mobile/lib/core/db/sales_tables.dart`
- [X] T053 [P] [US3] Créer les migrations serveur `sales`, `sale_lines`, `payments` dans `server/database/migrations/` et le projecteur `sale.validated` dans `server/app/Sync/Projectors/SaleProjector.php` : continuité du numéro dans la série, décrément du stock, stock négatif → alerte `oversell`
- [X] T054 [US3] Implémenter l'état du panier (Riverpod) dans `mobile/lib/features/sale/cart_controller.dart` : appui sur un produit déjà au panier → quantité +1, total recalculé en moins de 200 ms, prix figé à l'ajout
- [X] T055 [US3] Créer l'écran « Nouvelle vente » (maquette 3) dans `mobile/lib/features/sale/new_sale_screen.dart` : recherche, filtres de catégories colorés, grille paginée avec stock (rouge sous le seuil), pastille de quantité, panier en bas avec −/+, bouton « Encaisser · n article(s) · total », scan par `mobile_scanner`
- [X] T056 [US3] Créer l'écran d'encaissement espèces dans `mobile/lib/features/sale/cash_payment_screen.dart` : saisie du montant reçu, « Rendu : 5 000 F (1 × 5 000) », refus si reçu < total avec le reste dû, refus si aucune session ouverte (invitation à ouvrir la caisse)
- [X] T057 [US3] Implémenter la validation de vente dans `mobile/lib/features/sale/sale_service.dart` : dans une transaction, numéro de ticket suivant sans trou de la série de l'appareil, lignes, paiement, mouvements de stock `sale`, événement `sale.validated`
- [X] T058 [US3] Implémenter le ticket dans `mobile/lib/features/sale/receipt.dart` (commerce, NIU s'il existe, n°, date et heure, caissier, articles, remises, total, paiements, rendu, mention « Vente à crédit, à régler » le cas échéant) et l'envoi par lien `wa.me` pré-rempli dans `mobile/lib/features/sale/whatsapp_receipt.dart`
- [X] T059 [US3] Ajouter les cas US3 à la feuille « P1 MVP caisse » dans `docs/qualif/cases.py` — *Réalisé :* cas vente, recherche, scan, rendu, numérotation, ticket WhatsApp

### User Story 4 — Session de caisse : ouverture, mouvements, clôture (P1)

**But** : ouvrir avec un fond, enregistrer dépenses et apports avec motif, clôturer avec un écart calculé.

**Test indépendant** : fond 50 000, vente 4 000, dépense 5 000, apport 10 000, clôture à 59 000 → écart 0.

- [X] T060 [P] [US4] Créer les tables drift et migrations serveur `cash_sessions` (`opening_float`, `counted?`, `theoretical?`, `gap?`, `gap_confirmed`, `status` `open|closed`) et `cash_movements` (`type` `expense|deposit|credit_repayment`, `reason` `achat_fournisseur|depense_courante|apport|remboursement_credit|autre`, `label`, `amount`) dans `mobile/lib/core/db/cash_tables.dart` et `server/database/migrations/`
- [X] T061 [US4] Implémenter le calcul de clôture dans `mobile/lib/features/cash_session/closing_calculator.dart` : théorique = fond + apports − dépenses + ventes espèces + remboursements de crédit en espèces ; écart = compté − théorique ; confirmation exigée si |écart| > 5 % du théorique (FR-035)
- [X] T062 [US4] Écrire les tests du calcul de clôture dans `mobile/test/cash_session/closing_calculator_test.dart` (cas de la spec : écart 0 ; 55 000 comptés → −4 000, 6,8 %, confirmation exigée ; ventes mobile money et crédit hors théorique)
- [X] T063 [US4] Implémenter le service de session dans `mobile/lib/features/cash_session/cash_session_service.dart` : une seule session ouverte par caissier (FR-032), motif obligatoire, texte libre obligatoire pour `autre`, session clôturée non modifiable, événements `cash_session.opened`, `cash_movement.recorded`, `cash_session.closed`
- [X] T064 [US4] Créer l'écran d'ouverture (fond) dans `mobile/lib/features/cash_session/open_session_screen.dart` et l'écran « Clôture de caisse » (maquette 4) dans `mobile/lib/features/cash_session/closing_screen.dart` : récapitulatif, « + Dépense ou apport oublié », espèces comptées, encadré « Il manque −500 F · Le système calcule, personne n'est accusé. »
- [X] T065 [US4] Générer le rapport de clôture PDF local dans `mobile/lib/features/cash_session/closing_report_pdf.dart` et l'ouvrir dans la feuille de partage
- [X] T066 [US4] Implémenter le projecteur `cash_session.*` avec recalcul serveur (divergence → alerte) dans `server/app/Sync/Projectors/CashProjector.php`
- [X] T067 [US4] Ajouter les cas US4 à la feuille « P1 MVP caisse » dans `docs/qualif/cases.py` — *Réalisé :* cas ouverture, dépense, apport, clôture (écarts), PDF

### User Story 5 — Fonctionnement hors ligne et synchronisation (P1)

**But** : tout fonctionne en mode avion ; au retour du réseau, tout part seul ; l'utilisateur voit ce qui reste à envoyer.

**Test indépendant** : en mode avion, 12 ventes et une clôture ; compteur ≥ 12 ; réseau rétabli → compteur à 0 et ventes visibles côté serveur.

- [X] T068 [US5] Créer l'indicateur de synchro (« À jour » ou nombre d'événements en attente, date de la dernière synchro réussie) dans `mobile/lib/features/dashboard/widgets/sync_badge.dart` (FR-048)
- [X] T069 [US5] Créer la bannière rouge persistante et non bloquante « Vos données n'ont pas été sauvegardées depuis N jours » au-delà de 24 h sans synchro réussie dans `mobile/lib/app/widgets/stale_sync_banner.dart` (FR-049)
- [X] T070 [US5] Rendre le mobile money indisponible hors ligne avec message et repli espèces ou crédit dans `mobile/lib/features/sale/payment_method_picker.dart` (règle et sélecteur en place ; le paiement mobile money lui-même arrive avec T129, le crédit avec T119)
- [X] T071 [US5] Écrire le test d'intégration hors ligne dans `mobile/integration_test/offline_day_test.dart` (ouverture, 12 ventes, clôture sans réseau, puis synchro : compteur à 0, aucune perte, aucun doublon) — *Réalisé :* `mobile/test/sync/offline_day_test.dart` (lancé par `flutter test` et la CI, sans téléphone) : 12 ventes et clôture hors ligne, réponse du premier envoi perdue, renvoi reconnu comme doublon ; compteur à 0, aucune perte, aucun doublon, séquence et chaîne intactes
- [X] T072 [US5] Ajouter les cas US5 à la feuille « P1 MVP caisse » dans `docs/qualif/cases.py` — *Réalisé :* cas hors ligne, synchro, coupure, bannière 24 h, TRU GROUP Money sans réseau

### User Story 6 — Tableau de bord du jour (P1)

**But** : CA, ventes, panier moyen, top 3, rafraîchis toutes les 30 s depuis les données locales.

**Test indépendant** : après 3 ventes (4 000, 6 000, 2 000) : CA 12 000, 3 ventes, panier moyen 4 000.

- [X] T073 [US6] Implémenter les requêtes d'indicateurs locales dans `mobile/lib/features/dashboard/dashboard_queries.dart` : CA, nombre de ventes, panier moyen, top 3, filtres Aujourd'hui, Hier, Semaine, Mois ; ventes annulées exclues (FR-043)
- [X] T074 [US6] Créer l'écran « Tableau du jour » (maquette 2) dans `mobile/lib/features/dashboard/dashboard_screen.dart` : en-tête commerce et session, filtres, carte CA, bouton « Nouvelle vente », top produits, cartes « produits sous le seuil » et « périment dans 7 jours », « Clôturer ma caisse », rafraîchissement toutes les 30 s
- [X] T075 [US6] Créer l'état vide (« + Produit », « + Caissier », « Ouvrir caisse », « Créez votre premier produit ») dans `mobile/lib/features/dashboard/empty_dashboard.dart`
- [X] T076 [US6] Ajouter les cas US6 à la feuille « P1 MVP caisse » dans `docs/qualif/cases.py` — *Réalisé :* cas tableau du jour (premier accès, indicateurs, périodes)

### Site public (FR-056, sortie en phase 1)

**But** : le site Kolo est en ligne au plus tard avec la première publication de l'application (la page de confidentialité est exigée par Google Play).

**Test indépendant** : les contrôles « Site public » de quickstart.md passent.

- [X] T077 [P] [SITE] Créer la migration et le modèle `plans` (`code` `basique|standard|premium`, `price_fcfa?`, `max_shops`, `max_products`, `max_cashiers`, `report_level`, `active`) avec les valeurs des maquettes (Basique gratuit, 1 commerce, 50 produits, 1 caissier « le propriétaire » ; Standard 5 000 F/mois, 1 commerce, 500 produits ; Premium illimité, prix vide) dans `server/database/migrations/` et `server/database/seeders/PlanSeeder.php`
- [X] T078 [SITE] Créer la page d'accueil (maquette du site) dans `server/resources/views/site/home.blade.php` et `server/app/Http/Site/HomeController.php` : accroche, téléphone, boutons Google Play et iPhone « Bientôt », « Avec le cahier / Avec Kolo », six fonctions, « Sans réseau ? Aucun problème », « Prêt à vendre en 15 minutes » (étape 2 : « Ton nom, ton numéro, ton e-mail, et c'est parti. RCCM et NIU peuvent attendre. »), tarifs lus dans `plans` (plan sans prix masqué), questions fréquentes, appel final ; paiement affiché « Mobile Money » tant que l'arbitrage A2 n'est pas fait
- [X] T079 [P] [SITE] Créer les pages `/aide`, `/conditions`, `/confidentialite` (données collectées, export, conservation, aucun usage des données clients sans consentement) dans `server/resources/views/site/` avec des textes provisoires marqués « à valider par TRU GROUP »
- [X] T080 [SITE] Créer `/contact` dans `server/app/Http/Site/ContactController.php` : formulaire (nom, e-mail, téléphone facultatif, message), champ piège anti-robot, limite de débit ; crée un `SupportTicket` (`source=site`, `status=new`) et envoie une copie via `NotificationChannel` à `SUPPORT_INBOX` (`tru.partners@trugroup.cm`)
- [X] T081 [P] [SITE] Ajouter la version anglaise `/en/...`, les balises de partage (titre, description, image), `server/public/robots.txt` (exclut `/admin` et `/api`) et `sitemap.xml` dans `server/app/Http/Site/`
- [X] T082 [SITE] Ajouter les cas « Site public » au cahier de qualification dans `docs/qualif/cases.py` — *Réalisé :* cas « [Site] » dans la feuille P1 (pages FR/EN, démo, téléchargement, contact, robots)

### Clôture de la phase 1

- [X] T083 Écrire le test d'intégration du parcours « jour 1 » dans `mobile/integration_test/day_one_test.dart` (inscription → commerce → 5 produits → fond 50 000 → vente riz × 2 → clôture écart 0) et mesurer la durée (SC-003) — *Réalisé :* `mobile/test/day_one_ui_test.dart` pilote les vrais écrans (inscription, code affiché, boutique, 5 produits, caisse 50 000, Riz × 2 reçu 5 000 → rendu 1 000, clôture juste) avec un serveur simulé et la synchro hors ligne ; 44 gestes. La durée réelle (SC-003, moins de 15 min) se mesure en recette (cas « [Parcours] Jour 1 complet »). Correctif : listes déroulantes élargies (débordement avec un nom long ou un grand texte)
- [ ] T084 Régénérer `docs/qualif/Cahier de test qualif Kolo.xlsx` avec `docs/qualif/build_cahier.py` et dérouler la feuille « P1 MVP caisse » à 100 % (sortie de phase, constitution VII)

**Point de contrôle MVP** : un commerçant seul fait le parcours « jour 1 » en moins de 15 minutes, y compris hors ligne ; le site est en ligne.

---

## Phase 2 — Équipe et sécurité (P1)

### User Story 7 — Gérants, caissiers, PIN et biométrie (P1)

**But** : le propriétaire ajoute son équipe ; chacun a un PIN lié à son téléphone.

**Test indépendant** : créer un caissier sans e-mail, l'activer sur un second téléphone avec le code affiché chez le propriétaire, vérifier qu'il ne voit pas les rapports, tester le verrouillage après 5 PIN erronés.

- [X] T085 [US7] Implémenter `POST /api/v1/memberships/{id}/activation-code` (réservé au propriétaire, code 6 chiffres, 15 min, usage unique, renvoyé pour affichage `owner_screen`) et `POST /api/v1/auth/activate` (MSISDN + code + appareil) dans `server/app/Http/Api/Auth/ActivationController.php` ; e-mail de bienvenue sans code si le membre a un e-mail
- [X] T086 [US7] Implémenter les projecteurs `membership.created` / `membership.disabled` (payload `user_name`, `user_msisdn`, `user_email?`, `role`) et le refus d'accès dès la synchro suivante pour un utilisateur désactivé dans `server/app/Sync/Projectors/MembershipProjector.php`
- [X] T087 [US7] Créer l'onglet « Équipe » des paramètres dans `mobile/lib/features/settings/team_screen.dart` : ajout (nom, MSISDN, rôle, e-mail facultatif, droit d'annuler), affichage du code d'activation en grand, désactivation et réactivation
- [X] T088 [US7] Créer l'écran d'activation d'un membre dans `mobile/lib/features/onboarding/activate_member_screen.dart` (MSISDN + code)
- [X] T089 [US7] Implémenter le PIN local dans `mobile/lib/core/auth/pin_service.dart` : 4 à 6 chiffres, PBKDF2-SHA256 100 000 itérations, sel en stockage sécurisé, jamais transmis ; 5 échecs → verrouillage 15 min sur ce téléphone ; événement `pin.failed` ; biométrie via `local_auth`
- [X] T090 [US7] Créer l'écran « Qui tient la caisse ? » (maquette 1) dans `mobile/lib/features/onboarding/who_is_cashier_screen.dart` : tuiles des membres, PIN de 4 points, clavier, biométrie, mention « PIN lié à ce téléphone · 5 essais, puis blocage 15 min » ; accès en moins de 3 s
- [X] T091 [US7] Implémenter le verrouillage après 5 minutes d'inactivité dans `mobile/lib/core/auth/inactivity_lock.dart` (FR-007)
- [X] T092 [US7] Appliquer la matrice des droits dans l'application (menus et actions masqués pour le caissier : rapports de marge, paramètres, équipe) dans `mobile/lib/core/auth/permissions.dart`
- [X] T093 [US7] Envoyer l'e-mail d'alerte au propriétaire au 10e échec cumulé de PIN dans `server/app/Domain/Notifications/PinFailureAlert.php`
- [X] T094 [US7] Ajouter les cas US7 (8 scénarios) à la feuille « P2 Équipe & sécurité » dans `docs/qualif/cases.py` — *Réalisé :* feuille « P2 Équipe & sécurité » remise en accord avec l’application (code d’activation affiché chez le propriétaire, PIN trop facile refusé, alerte par e-mail au 10e échec)

### User Story 8 — Sessions simultanées et survente hors ligne (P2)

**But** : plusieurs caissiers en parallèle ; la survente hors ligne est constatée et régularisée.

**Test indépendant** : stock 2, deux téléphones hors ligne vendent 2 chacun ; à la synchro, stock −2 et alerte nommant le caissier B.

- [X] T095 [US8] Détecter la survente à la réception (stock projeté négatif) et créer l'alerte « Produit X en rupture de stock observée, N unités vendues hors stock (caissier B). À régulariser. » dans `server/app/Domain/Catalog/OversellDetector.php` ; alerte redescendue par `sync/pull` et envoyée par e-mail au gérant
- [X] T096 [US8] Créer la carte « Survente détectée à la synchronisation » avec le bouton « Régulariser (+N reçus du fournisseur) » dans `mobile/lib/features/catalog/widgets/oversell_alert_card.dart`, qui crée un mouvement `in` avec motif « Réception fournisseur » et clôt l'alerte
- [X] T097 [US8] Créer l'onglet « Appareils » des paramètres (appareils, séries de tickets, dernière synchro) dans `mobile/lib/features/settings/devices_screen.dart`
- [X] T098 [US8] Exécuter la campagne SC-007 / SC-009 (1 000 ventes hors ligne sur 3 téléphones, puis synchro : zéro perte, zéro doublon, aucun trou par série) avec `mobile/integration_test/campaign_1000_sales_test.dart` et `php artisan kolo:verify-chain` — *Réalisé :* `mobile/test/sync/campaign_1000_sales_test.dart` (3 téléphones, 3 personnes, 1 000 ventes et 3 clôtures hors ligne, envois gardés dans `server/tests/fixtures/mobile_campaign_1000.json.gz`) rejoué par `server/tests/Api/CampaignSyncTest.php` (lots alternés puis renvoi : zéro perte, zéro doublon, aucun trou par série, clôtures justes). Contrôle d’exploitation : `php app/bin/console kolo:verify-chain [--shop=…]` (`src/Sync/ChainVerifier.php`), qui détecte aussi une altération du journal
- [X] T099 [US8] Ajouter les cas US8 à la feuille « P2 Équipe & sécurité » dans `docs/qualif/cases.py` — *Réalisé :* cas survente, campagne 1 000 ventes, même personne sur deux caisses, journal altéré

### User Story 9 — Annulation sécurisée et remises (P2)

**But** : annuler par écriture inverse avec PIN et motif ; remises prédéfinies ; alerte sur annulations anormales.

**Test indépendant** : vendre, annuler avec le PIN du gérant ; stock restauré, ticket marqué annulé, entrée d'audit.

- [X] T100 [P] [US9] Créer la table `discounts` (`label`, `amount`) côté mobile et serveur, et l'écran de gestion des remises dans `mobile/lib/features/settings/discounts_screen.dart`
- [X] T101 [US9] Appliquer une remise de la liste au panier (jamais supérieure au total, affichée au ticket) dans `mobile/lib/features/sale/cart_controller.dart`
- [X] T102 [US9] Implémenter l'annulation dans `mobile/lib/features/sale/cancel_sale_service.dart` : PIN d'un gérant si le caissier n'a pas le droit, motif obligatoire, vente inverse liée, restauration du stock (mouvement `sale_cancel`), de l'encours et des points, rattachement à la session ouverte de celui qui annule, ticket d'origine inchangé, événement `sale.cancelled`
- [X] T103 [US9] Implémenter le projecteur `sale.cancelled` et l'alerte `cancel_ratio` (> 10 % des ventes du jour d'un caissier) au gérant et au back-office dans `server/app/Sync/Projectors/SaleCancelProjector.php`
- [ ] T104 [US9] Ajouter les cas US9 et dérouler la feuille « P2 Équipe & sécurité » à 100 % dans `docs/qualif/cases.py`

---

## Phase 3 — Stock (P2)

### User Story 10 — Import CSV du catalogue (P2)

**Test indépendant** : un fichier de 50 lignes dont 10 codes-barres existants → 40 créations, 10 mises à jour, rapport affiché.

- [X] T105 [US10] Fournir le modèle CSV (`nom,prix_vente,prix_achat,categorie,unite,stock,code_barres,date_peremption`) et l'importeur dans `mobile/lib/features/catalog/csv_import_service.dart` : détection du séparateur (`,` ou `;`) et de l'encodage (UTF-8 ou Windows-1252), mise à jour par code-barres, création des catégories absentes, mouvement « Ajustement import » sur l'écart de stock, lignes invalides rejetées avec motif, arrêt à la limite du palier
- [X] T106 [US10] Créer l'écran d'import et le rapport ligne par ligne dans `mobile/lib/features/catalog/csv_import_screen.dart`
- [X] T107 [US10] Implémenter le projecteur `stock.imported` avec contrôle de la limite du palier dans `server/app/Sync/Projectors/StockProjector.php` (réalisé : écart d’import porté par `stock.adjusted` de type `import` ; limite de produits de la taille contrôlée dans `CatalogProjector`, alerte `plan_limit` au propriétaire, produits gardés)
- [X] T108 [US10] Ajouter les cas US10 à la feuille « P3 Stock » dans `docs/qualif/cases.py`

### User Story 11 — Alertes de seuil et historique de stock (P2)

**Test indépendant** : produit à 6, seuil 5 ; vendre 1 → badge et notification ; historique consultable.

- [X] T109 [US11] Déclencher badge et notification locale (`flutter_local_notifications`) quand le stock atteint le seuil dans `mobile/lib/features/catalog/stock_alerts.dart`
- [X] T110 [US11] Créer l'ajustement manuel avec motif obligatoire (événement `stock.adjusted`) dans `mobile/lib/features/catalog/stock_adjust_screen.dart` et son projecteur dans `server/app/Sync/Projectors/StockProjector.php`
- [X] T111 [US11] Créer les onglets « Alertes » et « Historique » de « Produits et stock » (type, quantité, stock résultant, date, opérateur, référence) dans `mobile/lib/features/catalog/stock_history_screen.dart` ; gestion des quantités au poids (0,5 kg)
- [X] T112 [US11] Ajouter les cas US11 à la feuille « P3 Stock » dans `docs/qualif/cases.py`

### User Story 12 — Gestion des péremptions (P2)

**Test indépendant** : produit alimentaire expirant à J+7 → alerte J-7 et présence dans « Produits à écouler ».

- [X] T113 [US12] Rendre la date de péremption obligatoire pour les catégories `is_food` dans `mobile/lib/features/catalog/catalog_service.dart`
- [X] T114 [US12] Émettre une alerte unique à J-30, J-7 et J-1 (notification locale quotidienne) dans `mobile/lib/features/catalog/expiry_alerts.dart` et l'avertissement non bloquant à l'ajout d'un produit périmé au panier dans `mobile/lib/features/sale/cart_controller.dart`
- [X] T115 [US12] Créer l'onglet « Péremptions » et le rapport « Produits à écouler » (sous 30 jours, trié par date, avec stock) dans `mobile/lib/features/catalog/expiry_screen.dart`
- [ ] T116 [US12] Ajouter les cas US12 et dérouler la feuille « P3 Stock » à 100 % dans `docs/qualif/cases.py` (cas US12 ajoutés ; reste le déroulé manuel de la feuille sur téléphone)

---

## Phase 4 — Clients, crédit et fidélité (P2)

### User Story 13 — Fiches clients et vente à crédit (P2)

**Test indépendant** : plafond 50 000, encours 30 000 : crédit de 15 000 accepté, de 25 000 refusé avec « disponible 20 000 ».

- [X] T117 [P] [US13] Créer les tables `customers` (`name`, `msisdn?`, `credit_limit` 0 par défaut, `balance`, `points`, `is_default`) côté mobile et serveur, et le projecteur `customer.upserted` / `customer.credit_limit_set` (gérant ou propriétaire seulement) dans `server/app/Sync/Projectors/CustomerProjector.php`
- [X] T118 [US13] Créer la fiche client et la modification du plafond (tracée) dans `mobile/lib/features/customers/customer_form_screen.dart`
- [X] T119 [US13] Ajouter le paiement à crédit dans `mobile/lib/features/sale/payment_method_picker.dart` : refusé pour « Client Divers » et si l'encours après vente dépasse le plafond, avec le disponible affiché ; mention au ticket
- [X] T120 [US13] Ajouter les cas US13 à la feuille « P4 Clients & crédit » dans `docs/qualif/cases.py`

### User Story 14 — Remboursement de crédit et relances WhatsApp (P2)

**Test indépendant** : encours 45 000, remboursement espèces 20 000 → encours 25 000, reçu, entrée en caisse ; relance WhatsApp pré-remplie.

- [X] T121 [US14] Implémenter le remboursement (≤ encours, reçu, entrée « Remboursement crédit » dans la session, événement `credit.repaid`) dans `mobile/lib/features/customers/repayment_service.dart` et son projecteur (remboursement > encours entre deux téléphones → alerte)
- [X] T122 [US14] Créer l'écran « Clients à relancer » (maquette 6) dans `mobile/lib/features/customers/debtors_screen.dart` : encours total, tri par encours décroissant, barre plafond, points, « Relancer sur WhatsApp » (désactivé sans MSISDN), « Encaisser »
- [X] T123 [US14] Ajouter les cas US14 à la feuille « P4 Clients & crédit » dans `docs/qualif/cases.py`

### User Story 15 — Points de fidélité (P3)

**Test indépendant** : vente de 4 000 → +40 points ; conversion de 100 points → remise de 500 F.

- [X] T124 [US15] Créer `loyalty_settings` (`fcfa_per_point` 100, `redeem_points` 100, `redeem_value` 500) et `loyalty_movements` (`earn|redeem|reverse`) et le service dans `mobile/lib/features/customers/loyalty_service.dart` : gain arrondi à l'inférieur, aucun point pour « Client Divers », restitution à l'annulation
- [X] T125 [US15] Ajouter la conversion de points en remise au panier dans `mobile/lib/features/sale/cart_controller.dart` et le projecteur `loyalty.redeemed` (solde négatif → alerte)
- [ ] T126 [US15] Ajouter les cas US15 et dérouler la feuille « P4 Clients & crédit » à 100 % dans `docs/qualif/cases.py` (cas US13 à US15 ajoutés ; reste le déroulé manuel de la feuille sur téléphone)

---

## Phase 5 — Encaissement étendu (P2)

**⚠️ Prérequis bloquant** : opérateur de mobile money choisi et environnement de test fourni (arbitrage A2). Sans eux, US16 et US17 sont reportées ; US18 peut avancer.

### User Story 16 — Paiement mobile money par USSD push (P2)

**Test indépendant** : panier de 3 000 payé sur un numéro de test ; confirmation reçue, vente validée, référence au ticket.

- [X] T127 [US16] Définir l'interface `MobileMoneyGateway` (demande, statut, remboursement) dans `server/app/Integrations/MobileMoney/MobileMoneyGateway.php` et l'adaptateur `server/app/Integrations/MobileMoney/SungkuGateway.php` selon research.md §R8 (`POST /deposits`, `GET /transactions/{id}`, issue indéterminée sur absence de réponse ou 5xx, variables `SUNGKU_*` lues dans `.env`) (fait dans `server/src/Integrations/MobileMoney/` ; interrupteur `MOBILE_MONEY_ENABLED`, coupé en production tant que la clé Sungku n'est pas régénérée ; Sungku n'offre pas encore de remboursement : une vente annulée passe « à rembourser » avec alerte au gérant, FR-031)
- [X] T128 [US16] Implémenter `POST /api/v1/payments/mobile-money`, `GET /api/v1/payments/{id}` et la réception du webhook Sungku `POST /api/v1/webhooks/sungku` (signature `x-apisungku-signature` HMAC-SHA256 sur `timestamp.corps brut`, fenêtre de 5 min, rapprochement d'une confirmation tardive sans double encaissement, événements `payment.*`) dans `server/app/Http/Api/PaymentController.php` et `server/app/Http/Api/OperatorCallbackController.php`
- [X] T129 [US16] Créer l'écran de paiement mobile money (MSISDN, attente de confirmation, refus, expiration, relance ou bascule espèces) dans `mobile/lib/features/sale/mobile_money_screen.dart` ; montant hors théorique espèces
- [X] T130 [US16] Ajouter les cas US16 à la feuille « P5 Encaissement » dans `docs/qualif/cases.py`

### User Story 17 — Paiement mixte (P3)

- [X] T131 [US17] Permettre plusieurs lignes de paiement (espèces, mobile money, crédit) sur une vente, vente en attente tant que la part mobile money n'est pas confirmée, seule la part crédit augmentant l'encours, dans `mobile/lib/features/sale/mixed_payment_screen.dart`
- [X] T132 [US17] Ajouter les cas US17 à la feuille « P5 Encaissement » dans `docs/qualif/cases.py`

### User Story 18 — Impression Bluetooth ESC/POS (P3)

- [X] T133 [US18] Implémenter l'appairage et l'impression 58 mm (encodage CP858, accents et « F »), mention « DUPLICATA » à la réimpression, repli WhatsApp si l'imprimante est éteinte, dans `mobile/lib/features/sale/escpos_printer.dart` (greffon print_bluetooth_thermal, appairage dans les réglages Bluetooth d'Android puis choix dans Réglages > Imprimante ; à valider sur une vraie imprimante)
- [ ] T134 [US18] Ajouter les cas US18 et dérouler la feuille « P5 Encaissement » à 100 % dans `docs/qualif/cases.py` (cas ajoutés ; déroulé manuel à faire avec une imprimante 58 mm et la passerelle Sungku de test)

---

## Phase 6 — Rapports (P3)

### User Story 19 — Top produits et marge brute (P3)

**Test indépendant** : acheté 100, vendu 120, 50 unités → marge 1 000 F.

- [X] T135 [US19] Implémenter les requêtes locales top produits (quantité, CA ; top 5 au palier Basique) et marge brute ((prix de vente − dernier prix d'achat) × quantité, « non calculable » sans prix d'achat) dans `mobile/lib/features/reports/report_queries.dart` (top 5 Basique abandonné : la spec 002 a retiré les limites par palier)
- [X] T136 [US19] Créer l'écran « Rapports » (maquette 7, onglets Marge, Top ventes, Stock) dans `mobile/lib/features/reports/reports_screen.dart`, inaccessible au caissier
- [X] T137 [US19] Ajouter les cas US19 à la feuille « P6 Rapports » dans `docs/qualif/cases.py`

### User Story 20 — Exports PDF et filtres de période (P3)

- [X] T138 [US20] Ajouter les filtres jour, semaine, mois, plage personnalisée (fin avant début refusée) et l'export PDF local (en-tête commerce, période, date d'édition) avec « Exporter en PDF » et « Au comptable » via la feuille de partage dans `mobile/lib/features/reports/report_pdf.dart`
- [X] T139 [US20] Implémenter l'export complet des données (`POST /api/v1/exports` : ZIP de CSV et JSON du journal, lien envoyé par e-mail au propriétaire) dans `server/app/Http/Api/ExportController.php` et le bouton « Exporter toutes mes données » dans `mobile/lib/features/settings/settings_screen.dart` (FR-051)
- [ ] T140 [US20] Ajouter les cas US20 et dérouler la feuille « P6 Rapports » à 100 % dans `docs/qualif/cases.py` (cas ajoutés ; déroulé manuel sur téléphone à faire)

---

## Phase 7 — Monétisation et supervision (P3)

**Prérequis** : arbitrage A1 (prix du Premium) et A4 (caissiers en Standard) ; paiement de l'abonnement dépendant de la phase 5.

### User Story 21 — Paliers d'abonnement et paiement (P3)

> **Remplacée par [specs/002-abonnements-essai](../002-abonnements-essai/tasks.md)** (2026-12-24) : essai de 3 mois, montant selon la taille, accès suspendu jusqu'au paiement. T141 à T144 et la partie « Abonnements » de T149 y sont reprises.

- [X] T141 [US21] Implémenter l'application des limites de palier côté serveur (produits, commerces, caissiers, niveau de rapports) sans jamais bloquer une vente en cours, et le retour à Basique à l'échéance sans perte de données, dans `server/app/Domain/Billing/PlanLimits.php` (remplacée par la spec 002, faite : essai 3 mois, tailles, blocage jusqu'au paiement)
- [X] T142 [US21] Créer la table `subscriptions` et le paiement de l'abonnement par mobile money avec reçu et rappels d'échéance par e-mail dans `server/app/Domain/Billing/SubscriptionService.php` (remplacée par la spec 002, faite : essai 3 mois, tailles, blocage jusqu'au paiement)
- [X] T143 [US21] Créer l'écran « Mon abonnement » (maquette 8 : bandeau « 46 produits sur 50 », plans, « Payer par Mobile Money ») dans `mobile/lib/features/subscription/subscription_screen.dart` (remplacée par la spec 002, faite : essai 3 mois, tailles, blocage jusqu'au paiement)
- [X] T144 [US21] Ajouter les cas US21 à la feuille « P7 Monétisation » dans `docs/qualif/cases.py` (remplacée par la spec 002, faite : essai 3 mois, tailles, blocage jusqu'au paiement)

### User Story 22 — Back-office Super admin TRU GROUP (P3)

**Test indépendant** : 3 annulations sur 20 ventes → l'alerte apparaît dans le back-office avec le commerce et le caissier.

- [X] T145 [US22] Créer `admin_users` (`role` `super_admin|support|finance|read_only`, second facteur TOTP) et `admin_audit_entries`, l'authentification `/admin` séparée et les *policies* par rôle dans `server/app/Http/Admin/Auth/` et `server/app/Policies/Admin/`
- [X] T146 [US22] Calculer les agrégats quotidiens (commerces actifs, nouveaux, payants, revenu, encaissé, taux d'annulation, entonnoir d'activation, santé de la synchro, moyens de paiement) dans `server/app/Domain/Admin/DailyAggregates.php`, lancés par le planificateur (calculés à la demande depuis les tables ; à pré-calculer si le volume l’exige)
- [X] T147 [US22] Créer la « Vue d'ensemble » (maquette « Super admin TRU GROUP ») dans `server/resources/views/admin/overview.blade.php`
- [X] T148 [US22] Créer « Commerçants » et la fiche commerçant (utilisateurs avec e-mail et MSISDN « non vérifié », appareils, suspendre, réactiver, transférer la propriété, prolonger, export pour litige fiscal) dans `server/resources/views/admin/merchants/`, sans aucune donnée des clients des commerçants (FR-054)
- [X] T149 [P] [US22] Créer « Abonnements » (répartition, paiements échoués, relances par e-mail) et « Alertes et audit » (journal en lecture seule) dans `server/resources/views/admin/` (fait avec la spec 002 : pages « Abonnements » et « Alertes et audit » avec journal d'audit en lecture seule)
- [X] T150 [P] [US22] Créer « Configuration » : « Plans et tarifs » (maquette ; un nouveau tarif s'applique aux nouveaux abonnements, abonnés prévenus 7 jours avant), « Règles et seuils », « Équipe et droits » dans `server/resources/views/admin/config/` (fait avec la spec 002 : « Tailles et tarifs » remplace « Plans et tarifs », un nouveau tarif s'applique au prochain paiement ; « Règles et seuils », « Équipe et droits »)
- [X] T151 [P] [US22] Créer « Opérations » : « Paiements » (maquette « Paiements TRU GROUP Money », MSISDN client masqué), « Support » (tickets du site et de l'application, statut, agent assigné), « Communication » (e-mails par segment), « Supervision technique » dans `server/resources/views/admin/operations/`
- [X] T152 [US22] Ajouter le formulaire « Aide et support » de l'application qui crée un `SupportTicket` (`source=app`) avec copie à `tru.partners@trugroup.cm` dans `mobile/lib/features/settings/support_screen.dart` et `server/app/Http/Api/SupportController.php` (fait : `server/src/Controller/Api/SupportController.php`, 5 messages par heure, accessible même impayé)
- [ ] T153 [US22] Ajouter les cas US22 et dérouler la feuille « P7 Monétisation » à 100 % dans `docs/qualif/cases.py` (cas réécrits selon la spec 002 ; déroulé manuel à faire)

---

## Phase 8 — iOS (P3)

### User Story 23 — Parité iOS (P3)

- [X] T154 [US23] Configurer la cible iOS 15+ dans `mobile/ios/` (Face ID et Touch ID via `local_auth`, feuille de partage iOS, permissions caméra et Bluetooth dans `Info.plist`) et l'ajouter à `.github/workflows/mobile-ci.yml` (iOS 15, Podfile, permissions caméra, photos, Face ID, Bluetooth, schémas WhatsApp et e-mail, notifications iOS ; job CI macOS `flutter build ios --no-codesign` ; signature et TestFlight attendent le compte Apple Developer)
- [ ] T155 [US23] Rejouer toutes les feuilles du cahier de qualification sur iPhone et vérifier la cohérence d'un même commerce utilisé sur Android et iOS ; consigner le résultat dans `docs/qualif/Cahier de test qualif Kolo.xlsx` (à faire sur un iPhone de référence ; déjà automatisé le 25-12-2026 : inscription, produit, caisse et vente sur iPhone simulé, job `ios-simulateur`)

---

## Finitions transverses

- [ ] T156 [P] Mesurer sur le téléphone de référence (2 Go) : panier < 200 ms, encaissement < 60 s, accès PIN < 3 s, démarrage < 4 s ; consigner dans `docs/qualif/performances.md`
- [X] T157 [P] Revue de sécurité : aucun secret dans le dépôt (recherche dans l'historique Git), en-têtes HTTP de sécurité dans `server/app/Http/Middleware/SecurityHeaders.php`, aucune donnée personnelle dans les journaux techniques (constitution IV) (fait : `server/src/Http/SecurityHeaders.php`, `server/src/Logging/PersonalDataMasker.php`, compte rendu dans `docs/qualif/revue-securite.md`)
- [ ] T158 [P] Vérifier la délivrabilité des e-mails de `noreply@trugroup.cm` (SPF, DKIM, DMARC de `trugroup.cm`, test Gmail, Outlook, Yahoo) et consigner dans `deploy/README.md` (DNS contrôlé et consigné : SPF neutre, DKIM présent, DMARC absent ; corrections DNS et essais Gmail, Outlook, Yahoo à faire par TRU GROUP)
- [ ] T159 Dérouler [quickstart.md](./quickstart.md) en entier sur l'environnement de production

---

## Dépendances et ordre d'exécution

### Entre phases

- **Mise en place** → **Phase 0** (bloquante) → toutes les user stories.
- **Phase 1** (US1 à US6 + site) : US1 d'abord (compte et commerce) ; US2 avant US3 (pas de vente sans produit) ; US4 avant la fin de US3 (vente rattachée à une session) ; US5 et US6 après US3. Le site (`[SITE]`) est indépendant et peut avancer en parallèle dès la mise en place.
- **Phase 2** dépend de la phase 1. US8 et US9 dépendent de US7.
- **Phases 3, 4 et 6** dépendent de la phase 1 et sont indépendantes entre elles ; l'annulation de vente à crédit (US13, US15) suppose US9.
- **Phase 5** dépend de la phase 1 et de l'arbitrage A2 (US16, US17) ; US18 n'en dépend pas.
- **Phase 7** dépend des phases 2 (alertes) et 5 (paiement), et des arbitrages A1 et A4.
- **Phase 8** dépend des phases livrées sur Android.

### Dans chaque story

Tables et migrations → services → écrans → projecteurs serveur → cas de qualification.

## Exemples de parallélisme

```text
# Mise en place
T003 (Flutter), T004 (lint), T005 (thème mobile), T006 (thème serveur), T007 (htaccess), T009 (CI mobile)

# Phase 0
T014, T015 (migrations), T017 (modèles), T024 (séries), T025 (e-mail), T026 (planificateur) en parallèle
T032, T033, T034 côté mobile en parallèle

# Phase 1
US2 : T046 (tables mobile) et T047 (migrations serveur) ensemble
US3 : T052 et T053 ensemble
Site : T077, T079, T081 en parallèle du travail sur l'application
```

## Stratégie

1. **MVP** : mise en place + phase 0 + phase 1 (US1 à US6 + site). S'arrêter, dérouler la feuille « P1 MVP caisse », présenter à un commerçant pilote.
2. **Commercialisable** : phases 2 à 5 (fin du MVP Android, avec ou sans mobile money selon A2).
3. **Ensuite** : phases 6, 7, puis 8 (iOS à T+45 jours).

## Notes

- Une tâche `[P]` touche des fichiers différents et ne dépend d'aucune tâche non terminée.
- Faire un commit par tâche ou groupe logique ; ne jamais commiter `server/.env`.
- Points ouverts qui peuvent modifier des tâches : A1 et A4 (T141 à T143, T150), A2 (T127 à T131), A3 série par téléphone (T024, T057), C4 TVA (T058).
