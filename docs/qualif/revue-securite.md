# Revue de sécurité (T157) — 24/12/2026

## Secrets dans le dépôt

- Recherche dans tout l'historique Git (toutes branches) des motifs `password`, `secret`, `api_key`, `token`, `DATABASE_URL`, `MAILER_DSN`, des URL avec identifiants et des clés privées : rien de réel (valeurs de test et exemples `UTILISATEUR:MOT_DE_PASSE` seulement).
- Les 12 valeurs des fichiers non suivis (`deploy/secrets.prod.env`, `deploy/.deploy-env`) ont été cherchées une à une dans l'historique, sans être affichées : seules des valeurs publiques y figurent (adresse du site, adresse de l'API Sungku, nom d'utilisateur FTP déjà cité dans le plan). Aucun mot de passe, aucune clé, aucun jeton.
- Jamais suivis : `.env.local`, `*.jks`, `*.keystore`, `key.properties`, fichiers de secrets de déploiement.

## En-têtes HTTP

`server/src/Http/SecurityHeaders.php` (testé par `tests/Api/SecurityHeadersTest.php`) pose sur toutes les réponses :
`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy` (caméra, micro, position, paiement coupés), `Strict-Transport-Security` en HTTPS ;
`Content-Security-Policy: default-src 'none'` pour l'API ; politique stricte sans script externe et `Cache-Control: no-store` pour le back-office.

## Données personnelles dans les journaux

- `server/src/Logging/PersonalDataMasker.php` (processeur Monolog, testé) masque e-mails, numéros de téléphone et jetons dans le message et le contexte de chaque entrée, y compris le tampon vidé à la première erreur en production.
- Les journaux d'envoi d'e-mails ne gardent qu'une empreinte de l'adresse ; les paiements TRU GROUP Money redescendus aux téléphones ne contiennent pas le numéro du client.
- Application mobile : les seuls `debugPrint` affichent un type d'erreur, sans donnée.

## Reste à faire hors dépôt

- Régénérer la clé Sungku avant d'ouvrir TRU GROUP Money en production.
- DMARC et SPF de trugroup.cm : voir `deploy/README.md` (T158).
