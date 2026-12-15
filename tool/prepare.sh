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
  cp platform/android/VideoCompressor.kt "$(dirname "$DEST")/VideoCompressor.kt"
  mkdir -p android/app/src/main/res/xml
  cp platform/android/wifidrop_paths.xml android/app/src/main/res/xml/wifidrop_paths.xml
  # Acceso rápido: botón de ajustes rápidos y widget
  cp platform/android/QuickTileService.kt "$(dirname "$DEST")/QuickTileService.kt"
  cp platform/android/WiFiDropWidget.kt "$(dirname "$DEST")/WiFiDropWidget.kt"
  cp platform/android/PhoneBridge.kt "$(dirname "$DEST")/PhoneBridge.kt"
  cp platform/android/MirrorService.kt "$(dirname "$DEST")/MirrorService.kt"
  cp platform/android/SoundService.kt "$(dirname "$DEST")/SoundService.kt"
  cp platform/android/CallKit.kt "$(dirname "$DEST")/CallKit.kt"
  cp platform/android/LocateKit.kt "$(dirname "$DEST")/LocateKit.kt"
  cp -r platform/android/res/. android/app/src/main/res/
  # Media3 Transformer (compresión de video por hardware)
  GRADLE=android/app/build.gradle.kts
  if ! grep -q "media3-transformer" "$GRADLE"; then
    cat >> "$GRADLE" <<'GR'

dependencies {
    implementation("androidx.media3:media3-transformer:1.8.0")
    implementation("androidx.media3:media3-effect:1.8.0")
    implementation("androidx.media3:media3-common:1.8.0")
    implementation("androidx.core:core-ktx:1.13.1")
}
GR
  fi
  python3 tool/patch_manifest.py android/app/src/main/AndroidManifest.xml
  python3 tool/patch_signing.py android/app/build.gradle.kts
  # la conexión desde lejos (WebRTC) necesita Android 6 o más nuevo
  sed -i 's/minSdk = flutter.minSdkVersion/minSdk = maxOf(flutter.minSdkVersion, 23)/' android/app/build.gradle.kts
  # La revisión "lint" de versiones finales se cuelga con el complemento del visor web
  # (es un fallo de la herramienta, no del código): se saltea en todos los módulos.
  if ! grep -q "lintVital" android/build.gradle.kts; then
    cat >> android/build.gradle.kts <<'KTS'

subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
KTS
  fi
fi

if [ "$P" = "windows" ]; then
  # Título de la ventana
  sed -i 's/L"wifidrop"/L"WiFiDrop"/' windows/runner/main.cpp || true
fi
# Ícono propio de WiFiDrop
flutter pub get
dart run flutter_launcher_icons -f "tool/icons_$P.yaml"
echo "prepare $P OK"
