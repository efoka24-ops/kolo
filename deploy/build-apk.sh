#!/usr/bin/env bash
# Construit les APK signés. Le numéro de version vient de mobile/pubspec.yaml.
# Passe par Gradle directement : Flutter choisirait le Java 25 d'Android Studio, non pris en charge.
set -euo pipefail
cd "$(dirname "$0")/../mobile"
: "${JAVA_HOME:?JAVA_HOME doit viser un JDK 17 ou 21}"
V="$(sed -n 's/^version: *//p' pubspec.yaml | tr -d '\r')"
sed -i "s/^flutter.versionName=.*/flutter.versionName=${V%+*}/; s/^flutter.versionCode=.*/flutter.versionCode=${V#*+}/" android/local.properties
cd android
# Un seul APK (32 et 64 bits), celui du site.
./gradlew assembleRelease "$@" -Ptarget-platform=android-arm,android-arm64
ls -la ../build/app/outputs/apk/release/app-release.apk
