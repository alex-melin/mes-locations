#!/bin/bash
# Compile « Mes Locations.app » dans build/.
# Variables facultatives : VERSION (ex. 3.0.1), UPDATE_REPO (ex. compte/mes-locations), ARCHS ("arm64 x86_64").
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Mes Locations.app"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
ARCHS="${ARCHS:-$(uname -m)}"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

BINS=()
for ARCH in $ARCHS; do
    echo "Compilation pour $ARCH..."
    xcrun swiftc -O -swift-version 5 -parse-as-library \
        -target "$ARCH-apple-macos13.0" -sdk "$SDK" \
        Sources/*.swift -o "build/obj/MesLocations-$ARCH"
    BINS+=("build/obj/MesLocations-$ARCH")
done
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/MesLocations"

cp Info.plist "$APP/Contents/Info.plist"
PLIST="$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$PLIST"
fi
if [ -n "${UPDATE_REPO:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :MLUpdateRepo $UPDATE_REPO" "$PLIST"
fi

# Icône
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s Icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s*2))
    sips -z $d $d Icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Signature locale (nécessaire pour le Trousseau)
# Retire les attributs étendus (Finder, iCloud) que codesign refuse
xattr -cr "$APP"
codesign --force --deep --sign - --identifier fr.meslocations.app "$APP"
echo "OK : $APP"
