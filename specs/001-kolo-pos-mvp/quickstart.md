# Quickstart : valider Kolo de bout en bout

Ce guide décrit comment monter l'environnement et vérifier, phase par phase, que le produit fonctionne. Les détails des données sont dans [data-model.md](./data-model.md) et ceux des API dans [contracts/](./contracts/). **Aucun mot de passe ne doit être écrit dans le dépôt** : les secrets vont dans `server/.env` (non versionné) et dans les *GitHub Secrets*.

## 1. Vérifications préalables sur l'hébergement Camoo (une fois)

1. Changer les mots de passe FTP, MySQL et de la boîte noreply@trugroup.cm, car ils ont circulé en clair.
2. Dans le panneau : choisir PHP 8.2 ou 8.3 pour `kolo.trugroup.cm` ; activer HTTPS (Let's Encrypt).
3. Déposer temporairement un `phpinfo()` dans le dossier du sous-domaine, vérifier la version et les extensions (`pdo_mysql`, `mbstring`, `openssl`, `bcmath`, `intl`, `fileinfo`, `zip`), puis **supprimer le fichier**.
4. Vérifier si les tâches cron et SSH sont disponibles ; noter la réponse dans research.md §R5.
5. Créer la tâche cron : `* * * * * php /home/trugro9159/kolo/artisan schedule:run` (chemin de PHP à confirmer dans le panneau).
6. Vérifier l'envoi d'e-mails depuis `noreply@trugroup.cm` : port SMTP (587 ou 465), enregistrements SPF, DKIM et DMARC du domaine `trugroup.cm`, et le quota d'envoi horaire de l'hébergeur.

## 2. Environnement de développement

- **Serveur** : PHP 8.2+, Composer, MySQL 8 local, Node 20 (pour compiler les assets du back-office). Dans `server/` : copier `.env.example` en `.env`, `composer install`, `php artisan key:generate`, `php artisan migrate --seed`, `php artisan serve`.
- **Mobile** : Flutter stable, Android SDK, un émulateur Android 10 et le téléphone de référence (2 Go de RAM). Dans `mobile/` : `flutter pub get`, `flutter run --dart-define=API_BASE=http://10.0.2.2:8000/api/v1`.
- **Tests** : `php artisan test` (serveur, y compris contrats OpenAPI) ; `flutter test` puis `flutter test integration_test` (mobile).

## 3. Mise en ligne

1. Saisir dans les *GitHub Secrets* du dépôt `efoka24-ops/kolo` : `FTP_HOST`, `FTP_USER`, `FTP_PASSWORD`, `DEPLOY_TOKEN`.
2. Créer une fois, par FTP, le fichier `.env` de production (base `trugro9159_kolo` sur `localhost`, `APP_URL=https://kolo.trugroup.cm`, paramètres SMTP `MAIL_HOST=mx-dc03.ewodi.net`, `MAIL_USERNAME=noreply@trugroup.cm`, `MAIL_PASSWORD`, `MAIL_PORT` et `MAIL_ENCRYPTION` à confirmer, `DEPLOY_TOKEN`).
3. Pousser sur `main` : le workflow `server-ci.yml` teste, construit, dépose par FTP, puis appelle la route de migration protégée.
4. Contrôle : `https://kolo.trugroup.cm/api/v1/health` répond `200` ; `https://kolo.trugroup.cm/.env`, `/vendor/` et `/storage/` répondent `403` ou `404`.

## 4. Scénarios de validation

Chaque scénario renvoie à sa feuille du cahier de test `docs/qualif/Cahier de test qualif Kolo.xlsx`.

### Phase 0 — socle

- Deux émulateurs en mode avion créent chacun 50 événements factices, puis reviennent en ligne : le serveur contient exactement 100 événements, `device_seq` continu par appareil, chaîne d'empreintes valide (commande `php artisan kolo:verify-chain {shop}`).
- Couper le réseau au milieu d'un envoi puis relancer : aucun doublon (unicité `event_id`).

### Phase 1 — parcours « jour 1 » (SC-003, chronomètre)

1. Inscription : nom, e-mail, MSISDN, mot de passe ; le code de confirmation s'affiche pré-rempli en moins de 2 s ; « Continuer » crée le compte.
2. Commerce créé avec nom, secteur et langue seulement : statut « Configuration incomplète », « Client Divers » présent.
3. Cinq produits, ouverture avec un fond de 50 000.
4. Vente riz × 2 = 4 000, reçu 5 000 : affichage « Rendu : 1 000 F » ; ticket `C01-000001` ; lien WhatsApp pré-rempli.
5. Dépense 5 000 (transport), apport 10 000, clôture à 59 000 : écart 0.
6. Résultat attendu : parcours en moins de 15 min ; tableau du jour : CA 4 000, 1 vente.
7. Refaire le parcours en mode avion à partir de l'étape 3 : aucun blocage ; compteur d'événements en attente > 0 ; retour réseau : compteur à 0, vente visible côté serveur.

### Phase 2 — équipe et sécurité

- Stock 2, deux téléphones hors ligne vendent 2 chacun : après synchro, stock −2 et alerte de survente nommant le caissier B (SC-005, SC-007 sur 1 000 ventes réparties sur 3 téléphones, SC-009 aucun trou par série).
- Caissier sans e-mail : le propriétaire le crée, un code s'affiche sur son téléphone ; saisi avec le MSISDN sur le second téléphone, il active le compte. Code réutilisé ou expiré (15 min) : refusé.
- Mot de passe oublié : le lien arrive à l'e-mail du compte (vérifier qu'il ne tombe pas dans les courriers indésirables) ; aucun code de réinitialisation ne s'affiche à l'écran ; la réponse est la même pour une adresse inconnue.
- Sixième demande de code d'inscription dans l'heure depuis le même téléphone : refusée (429).
- 5 PIN erronés : verrouillage 15 min ; accès PIN en moins de 3 s.

### Phases 3 à 7

Dérouler les scénarios d'acceptation de la spec (US10 à US22) feuille par feuille. Phase 5 : seulement après réception de l'environnement de test de l'opérateur de paiement.

### Back-office

- Se connecter avec chaque rôle : les écrans visibles correspondent à [back-office.md](./contracts/back-office.md).
- Vérifier qu'aucun écran n'affiche le nom ou le MSISDN d'un client de commerçant.

### Site public (phase 1)

- `https://kolo.trugroup.cm/` s'affiche correctement sur le téléphone de référence et sur un ordinateur, en FR et en EN.
- Les tarifs affichés sont ceux de la table `plans` : modifier un prix dans le back-office le change sur le site ; un plan sans prix n'est pas affiché.
- `/confidentialite` et `/conditions` répondent `200` (URL à déclarer dans la fiche Google Play).
- Le formulaire de contact crée un ticket visible dans Opérations · Support et envoie une copie à tru.partners@trugroup.cm ; dix envois rapides depuis la même adresse sont limités.
- Aucun texte ne parle de SMS ; `robots.txt` exclut `/admin` et `/api`.
