#!/usr/bin/env bash
# Génère les dossiers de plateforme (android/, ios/) avec `flutter create`, sans toucher à lib/, test/ ni pubspec.yaml,
# puis applique les réglages nécessaires : permission INTERNET (absente des builds release par défaut) et minSdk 23
# (requis par flutter_secure_storage). Usage : tool/prepare-platform.sh android,ios
set -euo pipefail
cd "$(dirname "$0")/.."
platforms="${1:-android}"
keep="$(mktemp -d)"
cp -r lib test pubspec.yaml analysis_options.yaml "$keep"/
flutter create --platforms="$platforms" --org fr.nial --project-name nial_controller --no-pub .
rm -rf lib test pubspec.yaml analysis_options.yaml
cp -r "$keep"/lib "$keep"/test "$keep"/pubspec.yaml "$keep"/analysis_options.yaml .
rm -f test/widget_test.dart
if [ -d ios ] && [ -x /usr/libexec/PlistBuddy ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName NIAL Controller" ios/Runner/Info.plist
fi
if [ -d ios ] && [ -x /usr/libexec/PlistBuddy ]; then
  # http:// autorisé seulement vers le réseau local (l'adresse est aussi vérifiée dans l'app)
  /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" \
    -c "Add :NSLocalNetworkUsageDescription string NIAL Controller se connecte à votre serveur sur le réseau local." ios/Runner/Info.plist
fi
if [ -d android ]; then
  m=android/app/src/main/AndroidManifest.xml
  sed -i '0,/<application/s##<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$m"
  sed -i 's#android:label="[^"]*"#android:label="NIAL Controller"#' "$m"
  sed -i '0,/<application/s##<application android:usesCleartextTraffic="true"#' "$m"
  for f in android/app/build.gradle android/app/build.gradle.kts; do
    [ -f "$f" ] && sed -i 's/minSdk *= *flutter.minSdkVersion/minSdk = 23/; s/minSdkVersion *flutter.minSdkVersion/minSdkVersion 23/' "$f"
  done
  grep -q 'android.permission.INTERNET' "$m" || { echo "permission INTERNET absente" >&2; exit 1; }
  grep -qE 'minSdk(Version)?[ =]+23' android/app/build.gradle* || { echo "minSdk 23 non appliqué" >&2; exit 1; }
fi
