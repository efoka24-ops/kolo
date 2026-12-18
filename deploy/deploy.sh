#!/usr/bin/env bash
# Déploiement Kolo sur Camoo (FTP, sans ligne de commande côté serveur).
# Secrets lus dans deploy/.deploy-env et deploy/secrets.prod.env (jamais versionnés).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
source "$HERE/.deploy-env"
STAGE="${KOLO_STAGE:-$ROOT/deploy/.stage}"
DEPLOY_TOKEN="$(grep '^DEPLOY_TOKEN=' "$HERE/secrets.prod.env" | cut -d= -f2)"
BUILD_ID="$(git -C "$ROOT" rev-parse --short HEAD)-$(date +%s)"
UNPACK_TOKEN="$(php -r 'echo bin2hex(random_bytes(24));')"
UNPACK_NAME="_unpack_$(php -r 'echo bin2hex(random_bytes(6));').php"

echo "1/6 Préparation de $BUILD_ID"
rm -rf "$STAGE" && mkdir -p "$STAGE/pkg/app"
(cd "$ROOT/server" && tar cf - --exclude=./var --exclude=./vendor --exclude=./tests --exclude=./public --exclude=./.env.local --exclude=./.phpunit.result.cache .) | (cd "$STAGE/pkg/app" && tar xf -)
cp -r "$ROOT/server/public/." "$STAGE/pkg/"
cp "$HERE/web.index.php" "$STAGE/pkg/index.php"
cp "$HERE/web.htaccess" "$STAGE/pkg/.htaccess"
cp "$HERE/app.htaccess" "$STAGE/pkg/app/.htaccess"
cp "$HERE/secrets.prod.env" "$STAGE/pkg/app/.env.local"
echo "$BUILD_ID" > "$STAGE/pkg/app/config/build_id"

echo "2/6 Dépendances de production"
powershell.exe -NoProfile -Command "Set-Location '$(cygpath -w "$STAGE/pkg/app")'; \$env:APP_ENV='prod'; composer install --no-dev --optimize-autoloader --classmap-authoritative --no-interaction --no-scripts --quiet" 
test -f "$STAGE/pkg/app/vendor/autoload_runtime.php"

echo "3/6 Archive"
php "$HERE/zip.php" "$STAGE/pkg" "$STAGE/kolo-build.zip"
sed "s/__TOKEN__/$UNPACK_TOKEN/" "$HERE/unpack.php.tpl" > "$STAGE/$UNPACK_NAME"

FTP="ftp://$FTP_HOST"
up() { curl -sS --retry 2 --connect-timeout 60 --speed-limit 1 --speed-time 600 --ftp-create-dirs --user "$FTP_USER:$FTP_PASS" -T "$1" "$FTP/$2"; }

echo "4/6 Envoi FTP"
up "$HERE/app.htaccess" app/.htaccess
up "$STAGE/kolo-build.zip" app/kolo-build.zip
up "$STAGE/$UNPACK_NAME" "$UNPACK_NAME"

echo "5/6 Dépaquetage"
curl -sS --max-time 300 -H "X-Unpack-Token: $UNPACK_TOKEN" "$SITE_URL/$UNPACK_NAME"

echo "6/6 Base de données et vérification"
curl -sS --max-time 120 -X POST -H "X-Deploy-Token: $DEPLOY_TOKEN" "$SITE_URL/deploy/migrate"; echo
curl -sS --max-time 30 "$SITE_URL/api/v1/health"; echo
rm -rf "$STAGE"
