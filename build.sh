#!/bin/bash
# Builds Universal (arm64 + x86_64) Tuck.app next to this script.
# Usage: ./build.sh [--arm64] [--install] [--dmg]
set -euo pipefail
cd "$(dirname "$0")"

ARCH="universal"
DO_INSTALL=0
DO_DMG=0
for arg in "$@"; do
  case "$arg" in
    --arm64) ARCH="arm64" ;;
    --install) DO_INSTALL=1 ;;
    --dmg) DO_DMG=1 ;;
    *) echo "Unknown flag: $arg" >&2; exit 1 ;;
  esac
done

APP=Tuck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ "$ARCH" = "universal" ]; then
  swift build -c release --arch arm64
  swift build -c release --arch x86_64
  lipo -create \
    .build/arm64-apple-macosx/release/Tuck \
    .build/x86_64-apple-macosx/release/Tuck \
    -output "$APP/Contents/MacOS/Tuck"
else
  swift build -c release --arch arm64
  cp .build/arm64-apple-macosx/release/Tuck "$APP/Contents/MacOS/Tuck"
fi

cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns Mascot.png "$APP/Contents/Resources/"

SIGN_IDENTITY="${TUCK_SIGN_IDENTITY:--}"
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --deep --sign - "$APP" >/dev/null
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi

echo "built $(pwd)/$APP ($(lipo -archs "$APP/Contents/MacOS/Tuck"))"

if [ "$DO_INSTALL" -eq 1 ]; then
  pkill -x Tuck 2>/dev/null || true
  rm -rf /Applications/Tuck.app && cp -R "$APP" /Applications/ && open /Applications/Tuck.app
  echo "installed to /Applications and opened"
fi

if [ "$DO_DMG" -eq 1 ]; then
  ./package-dmg.sh
fi
