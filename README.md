# Kolo · caisse mobile

Caisse mobile hors ligne d'abord pour les petits commerces du Cameroun (TRU GROUP).

- `server/` : API de synchronisation, site public et (à venir) back-office Super admin. Symfony 6.4 LTS + Doctrine DBAL, PHP 8.1, MySQL 8 (SQLite pour les tests).
- `mobile/` : application caisse Flutter (Android d'abord).
- `specs/001-kolo-pos-mvp/` : spécification, plan, contrats et tâches (Spec Kit).

## Serveur en local

```sh
cd server
composer install
php vendor/bin/phpunit          # tests (base SQLite neuve à chaque test)
php -S localhost:8000 -t public # site et API
```

La base locale (`var/data.db`) se crée par `POST /deploy/migrate` avec l'en-tête `X-Deploy-Token` (valeur de `DEPLOY_TOKEN`, 32 caractères au moins, dans `server/.env.local`).

## Secrets

Aucun mot de passe ni clé dans le dépôt. Les valeurs réelles (MySQL, SMTP, Sungku, jeton de déploiement) vivent dans `server/.env.local` sur le serveur et sur le poste de déploiement, jamais versionné.

## Déploiement

Hébergement mutualisé Camoo (FTP, sans ligne de commande) : voir `deploy/README.md`.
