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

# Universal: roda em Apple Silicon (M1/M2/M3…) e em Macs Intel.
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -parse-as-library \
    -target "${ARCH}-apple-macos13.0" \
    -framework SwiftUI -framework AppKit -framework CryptoKit \
    Sources/*.swift \
    -o "$BUILD/$APP-$ARCH"
done
lipo -create "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64" -output "$BUNDLE/Contents/MacOS/$APP"
rm "$BUILD/$APP-arm64" "$BUILD/$APP-x86_64"

cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$BUNDLE/Contents/Info.plist"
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

echo "▶ Assinando (assinatura local)…"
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

echo "▶ Gerando o .dmg (alternativa)…"
DMGDIR="$BUILD/dmg"
mkdir -p "$DMGDIR"
cp -R "$BUNDLE" "$DMGDIR/"
ln -s /Applications "$DMGDIR/Aplicativos"
hdiutil create -volname "$APP" -srcfolder "$DMGDIR" -ov -format UDZO "$BUILD/$APP.dmg" >/dev/null
rm -rf "$DMGDIR"

echo "✅ Pronto: $BUILD/$APP.pkg, $BUILD/$APP.dmg"
