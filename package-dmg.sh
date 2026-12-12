#!/bin/bash
# Packages Tuck.app into a compressed drag-to-Applications DMG and ZIP (../site/download or ./dist).
# Usage: ./package-dmg.sh
set -euo pipefail
cd "$(dirname "$0")"

APP="Tuck.app"
if [ -n "${TUCK_OUT_DIR:-}" ]; then
  OUT_DIR="$TUCK_OUT_DIR"
elif [ -d "../site" ]; then
  OUT_DIR="../site/download"
else
  OUT_DIR="./dist"
fi
DMG_OUT="$OUT_DIR/Tuck.dmg"
ZIP_OUT="$OUT_DIR/Tuck.zip"
VOL_NAME="Tuck"

if [ ! -d "$APP" ]; then
  echo "error: $APP not found. Run ./build.sh first." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"

STAGE="$(mktemp -d /tmp/tuck-dmg-stage.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/$APP"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/First Launch Help.txt" <<'EOF'
Tuck — Install & First Launch
=============================

1. Drag Tuck.app into the Applications folder.
2. Open Tuck from Applications.

First launch (macOS Gatekeeper):
Tuck is not yet notarized with an Apple Developer ID, so macOS may warn you
the first time you open it.

- macOS Sequoia (15+):
  1. Double-click Tuck in Applications and click "Done" on the warning.
  2. Open System Settings -> Privacy & Security.
  3. Scroll to the Security section and click "Open Anyway" next to Tuck.

- macOS Sonoma (14):
  Right-click (or Control-click) Tuck.app in Applications and choose "Open",
  then click "Open" in the confirmation dialog.

- Or via Terminal (one-time):
  xattr -dr com.apple.quarantine /Applications/Tuck.app

Everything Tuck saves stays locally on your Mac in:
~/Library/Application Support/Tuck/

Support: shyamrathore013@gmail.com
EOF

if [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$STAGE/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$STAGE" || true
  fi
fi

rm -f "$DMG_OUT" "$ZIP_OUT"
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_OUT" >/dev/null

SIGN_IDENTITY="${TUCK_SIGN_IDENTITY:--}"
if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_OUT"
  if [ -n "${TUCK_NOTARY_PROFILE:-}" ]; then
    echo "submitting $DMG_OUT for Apple notarization (profile: $TUCK_NOTARY_PROFILE)..."
    xcrun notarytool submit "$DMG_OUT" --keychain-profile "$TUCK_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_OUT"
    xcrun stapler validate "$DMG_OUT"
  fi
fi

ditto -c -k --keepParent "$APP" "$ZIP_OUT"

(
  cd "$OUT_DIR"
  shasum -a 256 Tuck.dmg Tuck.zip > SHA256SUMS.txt
)

if [ -f "$OUT_DIR/../install.sh" ]; then
  DMG_SHA="$(awk '/Tuck\.dmg$/ {print $1}' "$OUT_DIR/SHA256SUMS.txt")"
  sed -i '' "s|^SHA=\".*\"|SHA=\"$DMG_SHA\"|" "$OUT_DIR/../install.sh"
fi

echo "packaged $DMG_OUT ($(du -h "$DMG_OUT" | awk '{print $1}'))"
echo "packaged $ZIP_OUT ($(du -h "$ZIP_OUT" | awk '{print $1}'))"
cat "$OUT_DIR/SHA256SUMS.txt"
