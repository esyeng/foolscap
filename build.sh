#!/bin/bash
# Builds Foolscap.app. Run ./build.sh from anywhere.
#
#   ./build.sh              universal binary (Apple silicon + Intel)
#   ./build.sh --native     this machine's architecture only, for a faster loop
#
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Foolscap"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
DEPLOYMENT_TARGET="14.0"

NATIVE_ONLY=false
[ "${1:-}" = "--native" ] && NATIVE_ONLY=true

SWIFT_FLAGS=(-O -swift-version 5 -module-name Foolscap -framework AppKit -framework PDFKit)

echo "==> Cleaning"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if $NATIVE_ONLY; then
    echo "==> Compiling for $(uname -m)"
    swiftc "${SWIFT_FLAGS[@]}" \
        -target "$(uname -m)-apple-macos$DEPLOYMENT_TARGET" \
        -o "$APP/Contents/MacOS/$APP_NAME" \
        Sources/*.swift
else
    # Build each slice separately and join them, so the app runs on both Apple
    # silicon and Intel whichever kind of Mac it was built on.
    echo "==> Compiling arm64"
    swiftc "${SWIFT_FLAGS[@]}" \
        -target "arm64-apple-macos$DEPLOYMENT_TARGET" \
        -o "$BUILD_DIR/$APP_NAME-arm64" \
        Sources/*.swift

    echo "==> Compiling x86_64"
    swiftc "${SWIFT_FLAGS[@]}" \
        -target "x86_64-apple-macos$DEPLOYMENT_TARGET" \
        -o "$BUILD_DIR/$APP_NAME-x86_64" \
        Sources/*.swift

    echo "==> Joining into a universal binary"
    lipo -create \
        "$BUILD_DIR/$APP_NAME-arm64" \
        "$BUILD_DIR/$APP_NAME-x86_64" \
        -output "$APP/Contents/MacOS/$APP_NAME"
    rm -f "$BUILD_DIR/$APP_NAME-arm64" "$BUILD_DIR/$APP_NAME-x86_64"
fi

echo "==> Building icon"
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
swiftc -O -o "$BUILD_DIR/makeicon" Tools/makeicon.swift 2>/dev/null

for spec in "16:icon_16x16" "32:icon_16x16@2x" "32:icon_32x32" "64:icon_32x32@2x" \
            "128:icon_128x128" "256:icon_128x128@2x" "256:icon_256x256" \
            "512:icon_256x256@2x" "512:icon_512x512" "1024:icon_512x512@2x"; do
    size="${spec%%:*}"
    name="${spec##*:}"
    "$BUILD_DIR/makeicon" "$size" "$ICONSET/$name.png"
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET" "$BUILD_DIR/makeicon"

echo "==> Assembling bundle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Any fonts in Resources/Fonts are bundled and registered automatically by
# macOS, via ATSApplicationFontsPath in Info.plist. Foolscap prefers Courier
# Prime and falls back to Courier New when it is absent.
shopt -s nullglob
FONTS=(Resources/Fonts/*.ttf Resources/Fonts/*.otf Resources/Fonts/*.ttc)
shopt -u nullglob
if [ ${#FONTS[@]} -gt 0 ]; then
    mkdir -p "$APP/Contents/Resources/Fonts"
    cp "${FONTS[@]}" "$APP/Contents/Resources/Fonts/"
    # The OFL requires its licence to travel with the font.
    [ -f Resources/Fonts/OFL.txt ] && cp Resources/Fonts/OFL.txt "$APP/Contents/Resources/Fonts/"
    echo "    bundled ${#FONTS[@]} font file(s)"
else
    echo "    no bundled font: pages will use Courier New (see Resources/Fonts/README.md)"
fi

echo "==> Signing (ad hoc, for local use)"
codesign --force --deep --sign - "$APP" 2>/dev/null || echo "    (codesign skipped)"

echo "==> Running self test"
"$APP/Contents/MacOS/$APP_NAME" --selftest

echo
echo "==> Running interface test"
"$APP/Contents/MacOS/$APP_NAME" --uitest

echo
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/$APP_NAME"))"
echo "Try it:      open '$PWD/$APP'"
echo "Install it:  cp -R '$PWD/$APP' /Applications/"
