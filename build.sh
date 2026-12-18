#!/bin/bash
# Compila o TurboClean e gera build/TurboClean.app, build/TurboClean.pkg e build/TurboClean.dmg
set -euo pipefail
cd "$(dirname "$0")"

APP="TurboClean"
VERSION="${VERSION:-1.0}"
BUILD="build"
BUNDLE="$BUILD/$APP.app"

echo "▶ Compilando ${APP} ${VERSION}…"
rm -rf "$BUILD"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

# Se estiver usando CommandLineTools puro com MacOSX27+ (sem plugin SwiftUIMacros do Xcode.app), usa o MacOSX26.sdk compatível.
SDK_ARGS=()
if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ] && [[ "$(xcode-select -p 2>/dev/null || true)" == *CommandLineTools* ]]; then
  SDK_ARGS=(-sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk)
fi

# Universal: roda em Apple Silicon (M1/M2/M3…) e em Macs Intel.
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -parse-as-library \
    ${SDK_ARGS[@]+"${SDK_ARGS[@]}"} \
    -target "${ARCH}-apple-macos13.0" \
    -framework SwiftUI -framework AppKit -framework CryptoKit -framework AVFoundation -framework Vision -framework PDFKit -framework QuickLookThumbnailing -framework SceneKit -framework IOKit -framework Security -framework UserNotifications \
    Sources/*.swift \
    -o "$BUILD/$APP-$ARCH"
done
lipo -create "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64" -output "$BUNDLE/Contents/MacOS/$APP"
rm "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64"

cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$BUNDLE/Contents/Info.plist"
# Número do build: é ele que o app compara para saber se tem atualização.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER:-0}" "$BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

echo "▶ Criando o ícone…"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "▶ Vozes neurais (offline)…"
# Motor sherpa-onnx (Apache-2.0) + vozes Piper em português. Baixa uma vez e guarda em vendor/.
SHERPA="1.13.8"
VENDOR="vendor"
mkdir -p "$VENDOR"
if [ ! -x "$VENDOR/turbovoice" ]; then
  curl -fsSL "https://github.com/k2-fsa/sherpa-onnx/releases/download/v${SHERPA}/sherpa-onnx-v${SHERPA}-osx-universal2-static.tar.bz2" -o "$VENDOR/sherpa.tbz"
  tar xjf "$VENDOR/sherpa.tbz" -C "$VENDOR" "sherpa-onnx-v${SHERPA}-osx-universal2-static/bin/sherpa-onnx-offline-tts"
  mv "$VENDOR/sherpa-onnx-v${SHERPA}-osx-universal2-static/bin/sherpa-onnx-offline-tts" "$VENDOR/turbovoice"
  rm -rf "$VENDOR/sherpa.tbz" "$VENDOR/sherpa-onnx-v${SHERPA}-osx-universal2-static"
fi
for V in dii-high miro-high cadu-medium faber-medium jeff-medium; do
  NAME="${V%%-*}"
  if [ ! -f "$VENDOR/voices/$NAME/model.onnx" ]; then
    mkdir -p "$VENDOR/voices/$NAME"
    curl -fsSL "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-pt_BR-${V}-int8.tar.bz2" | tar xj -C "$VENDOR"
    D="$VENDOR/vits-piper-pt_BR-${V}-int8"
    mv "$D/pt_BR-${V}.onnx" "$VENDOR/voices/$NAME/model.onnx"
    mv "$D/tokens.txt" "$VENDOR/voices/$NAME/tokens.txt"
    [ -d "$VENDOR/voices/espeak-ng-data" ] || mv "$D/espeak-ng-data" "$VENDOR/voices/espeak-ng-data"
    cp "$D"/README.md "$D"/MODEL_CARD "$VENDOR/voices/$NAME/" 2>/dev/null || true
    rm -rf "$D"
  fi
done
cp "$VENDOR/turbovoice" "$BUNDLE/Contents/MacOS/turbovoice"
chmod +x "$BUNDLE/Contents/MacOS/turbovoice"
cp -R "$VENDOR/voices" "$BUNDLE/Contents/Resources/Voices"
du -sh "$BUNDLE/Contents/Resources/Voices" "$BUNDLE/Contents/MacOS/turbovoice"

echo "▶ Assinando (assinatura local)…"
codesign --force --sign - --identifier com.turboclean.voice "$BUNDLE/Contents/MacOS/turbovoice"
# Requisito fixo (pelo identificador): o Acesso Total ao Disco continua valendo depois de cada atualização.
codesign --force --deep --sign - --requirements "=designated => identifier \"com.turboclean.app\"" "$BUNDLE"
codesign -d -r- "$BUNDLE" || true

echo "▶ Gerando o instalador .pkg…"
PKGROOT="$BUILD/pkgroot"
mkdir -p "$PKGROOT/Applications"
cp -R "$BUNDLE" "$PKGROOT/Applications/"
pkgbuild --analyze --root "$PKGROOT" "$BUILD/component.plist"
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$BUILD/component.plist"
pkgbuild --root "$PKGROOT" \
  --component-plist "$BUILD/component.plist" \
  --identifier com.turboclean.app \
  --version "$VERSION" \
  --install-location / \
  --scripts installer/scripts \
  "$BUILD/TurboClean-component.pkg"
productbuild --distribution installer/distribution.xml \
  --resources installer/resources \
  --package-path "$BUILD" \
  "$BUILD/$APP.pkg"
rm -rf "$PKGROOT" "$BUILD/TurboClean-component.pkg" "$BUILD/component.plist"

echo "▶ Gerando o .zip da atualização automática…"
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$BUILD/$APP.zip"
(cd "$BUILD" && shasum -a 256 "$APP.zip" > "$APP.zip.sha256" && shasum -a 256 "$APP.pkg" > "$APP.pkg.sha256")

echo "▶ Gerando o .dmg (alternativa)…"
DMGDIR="$BUILD/dmg"
mkdir -p "$DMGDIR"
cp -R "$BUNDLE" "$DMGDIR/"
ln -s /Applications "$DMGDIR/Aplicativos"
hdiutil create -volname "$APP" -srcfolder "$DMGDIR" -ov -format UDZO "$BUILD/$APP.dmg" >/dev/null
rm -rf "$DMGDIR"

echo "✅ Pronto: $BUILD/$APP.pkg, $BUILD/$APP.dmg"
