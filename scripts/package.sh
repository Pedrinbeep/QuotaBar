#!/bin/bash
# Compila QuotaBar como app universal (Apple Silicon + Intel) y crea build/QuotaBar.app,
# build/QuotaBar-<versión>.zip y build/QuotaBar-<versión>.dmg.
# Uso: scripts/package.sh [versión]   (por defecto, la de Resources/Info.plist)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)}"
VERSION="${VERSION#v}"

[ -f Resources/AppIcon.icns ] || swift scripts/make-icon.swift .

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/QuotaBar"

APP=build/QuotaBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/QuotaBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$APP/Contents/Info.plist"

# Firma ad hoc (gratuita). Sin cuenta de desarrollador de Apple no hay notarización:
# ver "Instalación" en el README.
codesign --force --deep --sign - "$APP"

ZIP="build/QuotaBar-$VERSION.zip"
DMG="build/QuotaBar-$VERSION.dmg"
rm -f "$ZIP" "$DMG"
ditto -c -k --keepParent "$APP" "$ZIP"

STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "QuotaBar" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

echo "Listo:"
echo "  $APP"
echo "  $ZIP"
echo "  $DMG"
