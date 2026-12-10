#!/usr/bin/env bash
# Genera la carpeta de plataforma (android o windows) y aplica los ajustes propios de WiFiDrop.
# Uso: bash tool/prepare.sh android|windows
set -euo pipefail
P="$1"

if [ ! -d "$P" ]; then
  flutter create --org com.victortandil --project-name wifidrop --platforms="$P" .
  rm -rf test
fi

if [ "$P" = "android" ]; then
  MA=$(find android/app/src/main -name 'MainActivity.*' | head -1)
  DEST="android/app/src/main/kotlin/com/victortandil/wifidrop/MainActivity.kt"
  [ -n "$MA" ] && rm -f "$MA"
  mkdir -p "$(dirname "$DEST")"
  cp platform/android/MainActivity.kt "$DEST"
  cp platform/android/WifiDropService.kt "$(dirname "$DEST")/WifiDropService.kt"
  python3 tool/patch_manifest.py android/app/src/main/AndroidManifest.xml
fi

if [ "$P" = "windows" ]; then
  # Título de la ventana
  sed -i 's/L"wifidrop"/L"WiFiDrop"/' windows/runner/main.cpp || true
fi
echo "prepare $P OK"
