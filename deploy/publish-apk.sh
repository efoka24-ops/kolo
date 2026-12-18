#!/usr/bin/env bash
# Met l'APK signé en téléchargement sur le site. Usage : bash deploy/publish-apk.sh chemin/app.apk
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/.deploy-env"
APK="$1"
SIGNER="$(ls -d "$LOCALAPPDATA"/Android/sdk/build-tools/*/lib/apksigner.jar | tail -1)"
CERT="$("${JAVA_HOME:?JAVA_HOME requis}/bin/java" -jar "$SIGNER" verify --print-certs "$APK")"
grep -q "CN=Kolo" <<<"$CERT" || { echo "Refusé : cet APK n'est pas signé avec la clé de production Kolo."; exit 1; }
LOCAL="$(sha256sum "$APK" | cut -d' ' -f1)"
# Envoi sous un nom provisoire puis renommage (curl est alors dans telecharger/) : jamais de fichier à moitié en ligne.
curl -sS --ftp-create-dirs --user "$FTP_USER:$FTP_PASS" -T "$APK" "ftp://$FTP_HOST/telecharger/kolo.part" -Q "-RNFR kolo.part" -Q "-RNTO kolo.apk"
REMOTE="$(curl -sS --max-time 600 "$SITE_URL/telecharger/kolo.apk" | sha256sum | cut -d' ' -f1)"
[ "$LOCAL" = "$REMOTE" ] && echo "En ligne et identique : $SITE_URL/telecharger/kolo.apk" || { echo "Le fichier en ligne diffère."; exit 1; }
