# Déploiement de Kolo sur Camoo

Hébergement mutualisé Camoo : PHP 8.1, MySQL 8, accès FTP seulement (pas de ligne de commande, ni Node, ni Docker).
Le site, l'API et le back-office sont servis à la racine de `kolo.trugroup.cm` (dossier FTP `/home/trugro9159/kolo`).

## Ce qui est en ligne

```
/home/trugro9159/kolo/
├── .htaccess          ← deploy/web.htaccess : tout vers index.php ; app/, fichiers cachés, .env, .lock, .yaml et .twig refusés
├── index.php          ← deploy/web.index.php : charge app/
├── css/ fonts/ img/   ← server/public/
├── telecharger/       ← APK Android (deploy/publish-apk.sh)
└── app/               ← code Symfony, interdit au web (deploy/app.htaccess : « Require all denied »)
    └── .env.local     ← copie de deploy/secrets.prod.env, jamais versionnée
```

Camoo refuse `Options`, `DirectoryIndex` et `ExpiresActive` dans un `.htaccess` (erreur 500) : ne pas les ajouter.
HTTPS est actif : l'hébergeur redirige lui-même HTTP vers HTTPS (301). L'application et les liens des e-mails utilisent directement `https://`.

## Fichiers secrets (jamais dans Git)

Deux fichiers non suivis, à créer à la main sur le poste qui déploie :

- `deploy/.deploy-env` : `FTP_HOST`, `FTP_USER`, `FTP_PASS`, `SITE_URL`
- `deploy/secrets.prod.env` : `APP_ENV=prod`, `APP_DEBUG=0`, `APP_SECRET`, `DATABASE_URL` (MySQL Camoo), `MAILER_DSN`
  (envoi depuis noreply@trugroup.cm), `KOLO_PUBLIC_URL`, `DEPLOY_TOKEN`, `SUNGKU_BASE_URL`, `SUNGKU_API_KEY`, `SUNGKU_WEBHOOK_SECRET`

Ne jamais afficher ni copier ces valeurs dans un ticket, un journal ou un commit. Le `.gitignore` les exclut.

## Déployer le serveur

```bash
bash deploy/deploy.sh
```

Le script :

1. prépare une copie de `server/` (sans tests, `var/`, `vendor/`) ;
2. installe les dépendances de production (`composer install --no-dev`) ;
3. fait une archive ;
4. l'envoie par FTP, avec un petit script de dépaquetage au nom et au jeton aléatoires ;
5. appelle ce script, qui dépaquette puis se supprime ;
6. appelle `POST /deploy/migrate` avec l'en-tête `X-Deploy-Token` : schéma mis à jour en ajout seul
   (`server/src/Db/KoloSchema.php`), tarifs et essais créés si besoin, anciens caches supprimés ; puis vérifie `/api/v1/health`.

Vérification : `curl http://kolo.trugroup.cm/api/v1/health` doit renvoyer `"status":"ok"` et `"db":"ok"`.

## Tâches périodiques (rappels, téléphones sans synchro)

Elles tournent au plus une fois par heure. Sans rien configurer, elles se lancent « au passage » d'une synchro de téléphone.
Si le panneau Camoo propose les tâches cron, en ajouter une par heure (le jeton reste dans le panneau, jamais dans Git) :

```bash
curl -s -X POST -H "X-Deploy-Token: <DEPLOY_TOKEN>" https://kolo.trugroup.cm/deploy/cron
# ou, si PHP en ligne de commande est disponible :
php /home/trugro9159/kolo/app/bin/console kolo:cron
```

## Publier l'application Android

```bash
JAVA_HOME=… bash deploy/build-apk.sh            # APK signé avec la clé de production
JAVA_HOME=… bash deploy/publish-apk.sh mobile/build/app/outputs/apk/release/app-release.apk
```

`publish-apk.sh` refuse un APK qui n'est pas signé avec la clé Kolo, l'envoie sous un nom provisoire puis le renomme, et vérifie
que la copie en ligne est identique. La clé de signature reste hors du dépôt (`*.jks`, `key.properties` sont ignorés) : en garder
une sauvegarde, sans elle aucune mise à jour n'est possible.

## Intégration continue (GitHub Actions)

- `.github/workflows/server-ci.yml` : audit de sécurité des dépendances, style PHP (`php-cs-fixer check`), tests PHPUnit.
- `.github/workflows/mobile-ci.yml` : `flutter analyze` et `flutter test`.

Le déploiement se fait depuis le poste avec `deploy.sh` (aucun secret FTP dans GitHub). Pour le passer un jour en CI, déclarer
les *GitHub Secrets* `FTP_HOST`, `FTP_USER`, `FTP_PASSWORD`, `DEPLOY_TOKEN` et le contenu de `secrets.prod.env`.
