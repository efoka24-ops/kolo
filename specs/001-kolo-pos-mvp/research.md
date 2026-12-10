# Recherche et décisions techniques : Kolo · caisse mobile

Chaque décision suit le format : **Décision**, **Justification**, **Alternatives écartées**. Les points encore à vérifier sur le terrain sont signalés « À vérifier ».

## R1. Technologie mobile

- **Décision** : Flutter (Dart), une base de code pour Android puis iOS.
- **Justification** : parité iOS à T+45 jours exigée par la constitution, sans réécrire ; rendu fluide en AOT sur les téléphones à 2 Go ; écosystème mûr pour SQLite (drift), biométrie, scan, ESC/POS Bluetooth, PDF. L'interface des maquettes (grille de tuiles, gros boutons, typographie personnalisée) se reproduit fidèlement.
- **Alternatives écartées** : Kotlin natif puis Swift (deux applications à maintenir, parité à 45 jours irréaliste) ; React Native (pont JS plus lourd sur entrée de gamme, SQLite moins intégré) ; PWA (synchro en arrière-plan, Bluetooth et biométrie trop limités, surtout sur iOS).

## R2. Base locale et modèle d'événements

- **Décision** : SQLite via `drift`. Chaque écriture métier produit, dans une même transaction : (1) la mise à jour des tables de lecture locales, (2) une ligne dans `local_events` (ajout seul, chaîné), (3) une ligne dans `outbox`. L'événement porte un UUID v4, l'identifiant de l'appareil, un compteur monotone par appareil (`device_seq`), l'horodatage local et l'empreinte SHA-256 de l'événement précédent de l'appareil.
- **Justification** : la transaction unique garantit qu'aucune vente n'existe sans son événement (constitution I et II). Le compteur par appareil ordonne les événements même si l'horloge du téléphone change (cas limite de la spec).
- **Alternatives écartées** : Realm, Isar (moins de contrôle SQL, pérennité incertaine) ; synchronisation d'état par table avec « dernier écrit gagne » (perd l'historique, incompatible avec le journal immuable).

## R3. Protocole de synchronisation

- **Décision** : HTTP JSON en deux temps, déclenché par `workmanager` (toutes les 15 min au minimum Android, plus à chaque retour réseau et après chaque vente si le réseau est là).
  1. **Envoi** `POST /api/v1/sync/push` : lot de 200 événements au plus, dans l'ordre `device_seq`. Le serveur insère chaque événement avec une contrainte d'unicité sur `event_id` (et sur `device_id, device_seq`) : un rejeu renvoie « déjà reçu » sans doublon. Il répond par la liste des accusés ; le téléphone ne retire de l'outbox que les événements accusés.
  2. **Réception** `GET /api/v1/sync/pull?cursor=…` : le serveur renvoie les changements du commerce (catalogue, utilisateurs, plafonds, alertes, palier) postérieurs au curseur, par pages.
- **Contrôles serveur à la réception** : continuité de `device_seq` (un trou suspend l'appareil côté serveur et lève une alerte), vérification de la chaîne d'empreintes, droits du rôle à la date de l'événement, puis projection dans les tables de lecture MySQL. Les règles qui ne peuvent être vérifiées qu'avec la vue de tous les téléphones (survente, encours négatif) produisent des **alertes**, jamais des rejets (constitution V).
- **Justification** : fonctionne sur un hébergement mutualisé sans processus permanent ni WebSocket ; idempotent par construction (FR-047, SC-007).
- **Alternatives écartées** : CRDT ou bases synchronisées clés en main (PowerSync, Couchbase Lite, Firebase) : exigent un service hébergé ou un serveur dédié, et masquent l'événement métier dont le journal a besoin.

## R4. Numérotation des tickets (hypothèse A3)

- **Décision** : à l'enrôlement, chaque appareil reçoit du serveur un préfixe de série unique dans le commerce (`C01`, `C02`…). Le ticket vaut `{préfixe}-{compteur sur 6 chiffres}`, compteur local sans trou incrémenté dans la transaction de vente. Une réinstallation crée une nouvelle série ; la série close est déclarée « fermée » avec son dernier numéro connu du serveur.
- **Justification** : seule solution sans trou hors ligne (cdc-analysis A3).
- **Alternatives écartées** : plages réservées par le serveur (trous si téléphone perdu) ; numéro définitif attribué à la synchro (le ticket remis au client n'aurait pas de numéro).
- **À valider** : acceptation fiscale de séries multiples par commerce.

## R5. Serveur : PHP et Laravel sur Camoo

- **Décision** : Laravel 11 (PHP ≥ 8.2), Sanctum pour les jetons d'appareil, Blade + Alpine.js pour le back-office, file d'attente sur la base MySQL, planificateur lancé par une tâche cron Camoo chaque minute (`php artisan schedule:run`).
- **Justification** : l'hébergement impose PHP + MySQL sans Node ni Docker. Laravel fournit migrations, *policies*, files d'attente, planificateur, localisation et tests, et se déploie par simple copie de fichiers si `vendor/` et les assets sont construits en CI.
- **Alternatives écartées** : Slim ou PHP sans framework (tout le socle sécurité à réécrire) ; Symfony (plus lourd à configurer pour une petite équipe) ; Node/NestJS (impossible sur cet hébergement).
- **À vérifier** : version de PHP sélectionnable dans le panneau Camoo (8.2 minimum, 8.3 souhaitée), extensions `pdo_mysql`, `mbstring`, `openssl`, `bcmath`, `intl`, `fileinfo`, `zip` ; disponibilité des tâches cron ; présence d'un accès SSH (rendrait la route de migration inutile).

## R6. Mise en ligne sur l'hébergement mutualisé

- **Décision** :
  - Le dossier du sous-domaine (`/home/trugro9159/kolo`, racine du compte FTP) reçoit le contenu de `server/`. Un `.htaccess` racine réécrit tout vers `public/` ; `.env`, `storage/`, `vendor/` et le code ne sont jamais servis.
  - GitHub Actions, sur la branche `main` : tests, `composer install --no-dev --optimize-autoloader`, `npm ci && npm run build` (Vite), puis dépôt FTP incrémental (action `SamKirkland/FTP-Deploy-Action`), puis appel de la route de migration protégée.
  - Le `.env` de production est créé une fois à la main par FTP et exclu du dépôt automatique. Les secrets (FTP, base, SMTP, jeton de déploiement, opérateur) vivent uniquement dans les *GitHub Secrets* et dans ce `.env`.
  - HTTPS : certificat du sous-domaine via le panneau Camoo (Let's Encrypt) ; redirection HTTP vers HTTPS dans le `.htaccess`.
- **Justification** : déploiement reproductible sans SSH ; aucun secret dans Git.
- **Alternatives écartées** : FTP manuel depuis un poste (non reproductible, oublis de fichiers) ; mettre l'application hors de la racine web (impossible : le compte FTP est limité au dossier `kolo`).
- **Sécurité** : les mots de passe FTP, MySQL et de la boîte `noreply@trugroup.cm` ont été communiqués en clair pendant la préparation ; ils doivent être changés avant la première mise en ligne.

## R7. Authentification et PIN

- **Décision** :
  - Inscription et nouveau téléphone (décision métier du 2026-12-10) : e-mail (identifiant) + mot de passe (Argon2id côté serveur). Le serveur crée un code de confirmation (6 chiffres, 5 min, usage unique) et le renvoie dans la réponse ; l'application l'affiche pré-rempli et l'utilisateur appuie sur « Continuer ». Le code lie la confirmation à la demande (pas de rejeu) mais ne prouve pas la possession de l'e-mail ni du numéro : ils sont enregistrés « non vérifiés ».
  - Gérants et caissiers : créés par le propriétaire (nom, MSISDN, rôle, e-mail facultatif). Le code d'activation (6 chiffres, 15 min, usage unique) s'affiche sur le téléphone du propriétaire, qui le donne sur place ; le caissier le saisit sur son téléphone avec son MSISDN. Un membre avec e-mail reçoit aussi un e-mail de bienvenue, sans code. Sur un téléphone partagé déjà enrôlé, le caissier définit son PIN directement.
  - Mot de passe oublié : **exception**, lien de réinitialisation (valable 30 min) envoyé à l'e-mail du compte, jamais affiché à l'écran, sinon quiconque connaît une adresse pourrait prendre le compte.
  - Garde-fous liés au code affiché : limite de 5 inscriptions par appareil et par adresse IP et par heure ; un e-mail ou un MSISDN déjà pris ne peut pas être réinscrit ; litige sur un compte (adresse ou numéro utilisé par un tiers) traité par le Support avec « Transférer la propriété » du back-office ; vérification de l'e-mail par lien proposée plus tard (non bloquante). Quand le SMS sera intégré, la détection automatique Android (SMS User Consent) pourra remplacer l'affichage direct.
  - Chaque appareil enrôlé reçoit un jeton Sanctum à portée « appareil + utilisateur(s) du commerce ». Plusieurs caissiers peuvent partager un téléphone ; le changement d'utilisateur se fait par PIN.
  - PIN de 4 à 6 chiffres haché localement (PBKDF2-SHA256, 100 000 itérations, sel aléatoire en stockage sécurisé), jamais envoyé ; verrouillage 15 min après 5 échecs ; événement `pin.failed` synchronisé pour l'alerte au 10e échec.
  - Biométrie via `local_auth` pour déverrouiller le PIN stocké de l'utilisateur courant.
- **Justification** : FR-001 à FR-008, constitution V.
- **Alternatives écartées** : PIN vérifié par le serveur (impossible hors ligne, et transmis).

## R8. Intégrations externes

| Service | Décision | Remarque |
| --- | --- | --- |
| E-mail (inscription, bienvenue, mot de passe oublié, notifications) | Laravel Mail en SMTP via `mx-dc03.ewodi.net`, expéditeur `noreply@trugroup.cm` ; envoi par la file d'attente `database` (le lien de mot de passe oublié part immédiatement) ; gabarits Blade FR/EN aux couleurs Kolo, avec une version texte | Port et chiffrement à confirmer (587 STARTTLS ou 465 SSL). Mot de passe uniquement dans le `.env` du serveur. Vérifier SPF, DKIM et DMARC de `trugroup.cm` pour éviter les courriers indésirables. Journal technique sans adresse en clair (constitution IV) |
| Canal d'envoi interchangeable | Interface `NotificationChannel` (e-mail maintenant, SMS plus tard) ; chaque envoi choisit le canal selon les coordonnées de l'utilisateur (e-mail, sinon SMS quand il existera, sinon rien hors application) | Le SMS sera un second adaptateur ; aucun parcours ni écran à refaire |
| Alertes dans l'application | Badge et notification locale (`flutter_local_notifications`) générés par le téléphone, y compris hors ligne ; les alertes calculées par le serveur redescendent par `sync/pull` | Pas de notification push (FCM) : décision de tout notifier par e-mail |
| Mobile money (décidé : passerelle Sungku de TRU GROUP) | Adaptateur `SungkuGateway` derrière `MobileMoneyGateway`, calqué sur le client `apps/api/src/gateway.ts` du dépôt `efoka24-ops/sungku` : en-tête `X-Api-Key` ; `POST /deposits` (`amount` en texte entier, `currency` `XAF`, `phoneNumber`, `reference` = id du paiement Kolo, `customerMessage`, `metadata`), l'opérateur étant déduit du numéro par la passerelle ; `GET /transactions/{id}`. Statuts : `PENDING`, `PROCESSING` et `NEEDS_ATTENTION` restent « en attente », seul `COMPLETED` confirme, `FAILED` échoue. Délai 25 s : une absence de réponse ou un 5xx est une issue **indéterminée** (on interroge le statut, on ne conclut jamais à l'échec), un 4xx est un refus certain. Webhook signé : en-têtes `x-apisungku-signature` (`sha256=` + HMAC-SHA256 du secret sur `timestamp.corps brut`) et `x-apisungku-timestamp`, fenêtre de 5 min, comparaison à temps constant ; le statut n'avance que depuis « en attente » (webhook rejoué sans effet). Variables `SUNGKU_BASE_URL`, `SUNGKU_API_KEY`, `SUNGKU_WEBHOOK_SECRET` dans `.env` seulement | URL de base à confirmer : `https://sungku.trugroup.cm` fourni, alors que le code Sungku appelle `https://apisungku.trugroup.cm/v1`. Remboursement (`REFUND`) : le type existe mais le client n'a aucun appel de remboursement, à demander à l'équipe Sungku (FR-031). Clé et secret communiqués en clair : à régénérer avant la production |
| WhatsApp | Lien `wa.me` pré-rempli, ouvert par le téléphone | Pas d'API WhatsApp Business au MVP |
| Impression | Paquet Flutter ESC/POS Bluetooth, gabarit 58 mm, encodage CP858 pour accents et « F » | Phase 5 |

## R9. Limites de l'hébergement mutualisé

- **Décision** : rester sur Camoo jusqu'au premier de ces seuils : 3 000 commerces actifs, temps médian de `sync/push` > 1 s, ou refus de l'hébergeur (quotas CPU, processus, connexions MySQL). Au-delà, bascule vers un VPS avec le même code (seuls la file d'attente et le planificateur passent en processus permanents).
- **Mesures prises dès le départ** : lots de synchro bornés, index sur `(shop_id, …)` partout, agrégats quotidiens pré-calculés par le planificateur pour le back-office, pas de requête lourde dans les requêtes mobiles.
- **Alternatives écartées** : démarrer directement sur VPS ou cloud (hors de la contrainte donnée).

## R10. Hypothèses de travail sur les points bloquants du CDC

| # | Hypothèse retenue | Effet si l'arbitrage diffère |
| --- | --- | --- |
| A1 | Paliers stockés dans une table `plans` modifiable depuis le back-office ; seul Basique est commercialisé jusqu'à la phase 7 | Changement de données, pas de code |
| A2 | Opérateur derrière une interface ; aucun adaptateur avant l'arbitrage | Phase 5 décalée ; MVP en espèces + crédit |
| A3 | Série de tickets par téléphone (R4) | Si refus fiscal : réouvrir la constitution II, impact fort |
| A4 | Nombre de caissiers par palier dans `plans` : Basique 1 (le propriétaire) et Premium illimité, comme dans les maquettes ; Standard encore « à définir » (proposition : 3) | Changement de données |
| C4 | Pas de TVA au MVP ; champ `tax_regime` conservé | Ajout d'un calcul de taxe sur la ligne de vente |
| E1 | Les caissiers peuvent ne pas avoir d'e-mail (confirmé le 2026-12-10) : activation sur place par le propriétaire ; l'envoi par SMS sera intégré plus tard | Ajout d'un adaptateur SMS derrière `NotificationChannel`, sans changer les parcours |

## R11. Interface et identité

- **Décision** : thème Flutter et feuille de style du back-office construits sur l'identité Kolo : Vert caisse `#0B5D3B`, Vert vif `#14804F`, Menthe `#3FAE7A`, Safran `#E8A33D`, Brume `#E8F4ED`, Encre `#14201A` ; polices **Bricolage Grotesque** (montants, titres) et **Instrument Sans** (interface, tickets, rapports), embarquées dans l'application (pas de téléchargement à l'exécution). Ton : phrases courtes, chiffres d'abord, jamais d'accusation sur un écart.
- **Correspondance écrans → stories** : 1 Connexion (US7), 2 Tableau du jour (US5, US6), 3 Vente (US3, US9, US16, US17), 4 Clôture (US4), 5 Produits et stock (US2, US10 à US12), 6 Clients et crédit (US13 à US15), 7 Rapports (US19, US20), 8 Abonnement (US21), 9 Inscription (US1), 10 Paramètres (US7, langue, export) ; Super admin : vue d'ensemble, commerçants, abonnements, alertes et audit, configuration, opérations (US22).

## R12. Back-office Super admin

- **Décision** : application web Blade dans le projet Laravel, sous `/admin`, authentification distincte (e-mail + mot de passe + code à usage unique par e-mail ou TOTP), rôles Super admin, Support, Finance, Lecture seule (carte des fonctionnalités). Les vues lisent des agrégats et des tables techniques ; aucune requête ne lit `customers` ni les lignes de vente nominatives (FR-054). Le Super admin ne modifie jamais une vente, un ticket ou une clôture.
- **Alternatives écartées** : Filament ou Nova (Filament impose Livewire, utilisable, mais l'interface des maquettes est spécifique ; à reconsidérer si l'équipe le préfère) ; une application séparée (deux déploiements pour les mêmes données).

## R13. Site vitrine public

- **Décision** : le site Kolo est servi par le même projet Laravel, à la racine de `kolo.trugroup.cm`, en Blade rendu côté serveur, FR/EN. Les tarifs viennent de la table `plans`, que le back-office modifie (« Plans et tarifs »). Le formulaire de contact enregistre le message comme ticket dans le back-office (Opérations · Support) et l'envoie par e-mail, via le SMTP `noreply@trugroup.cm`, à `tru.partners@trugroup.cm`. Contrat : [contracts/site-web.md](./contracts/site-web.md).
- **Justification** : un seul déploiement FTP, une seule source pour les tarifs, et pas de Node sur le serveur. La page de confidentialité est exigée par Google Play avant la publication de l'APK : le site doit donc sortir **en phase 1**, au plus tard avec la première version publique de l'application.
- **Alternatives écartées** : site statique séparé (tarifs recopiés à la main, risque d'écart avec l'application) ; constructeur de sites hébergé (hors du domaine `trugroup.cm`, identité moins fidèle).
- **À mettre à jour dans les maquettes** : l'étape « un code par SMS » du site et le bouton « Recevoir mon code par SMS » de l'écran d'inscription disparaissent : le bouton devient « Continuer » et le code s'affiche pré-rempli à l'écran suivant.
