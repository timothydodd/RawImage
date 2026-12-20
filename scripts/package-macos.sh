#!/bin/sh
# Builds RawImage.app for macOS and zips it.
#   scripts/package-macos.sh <osx-arm64|osx-x64> <version> [extra dotnet publish args...]
# Output: dist/RawImage-<version>-macos-<arm64|x64>.zip, and for the Drydock build also
# dist/RawImage-<version>-macos-<arm64|x64>.dmg, a drag-to-Applications installer (signed, notarized
# and stapled by ~/github/drydock/scripts/mac-dmg.sh). Publish both; the updater uses the zip.
# The Drydock release build adds -p:DrydockUpdates=true to turn on the in-app updater; that build is
# also signed with Developer ID and notarized (see Signing below).
set -eu

RID="$1"; VERSION="$2"; shift 2
case "$RID" in
  osx-arm64) ARCH=arm64 ;;
  osx-x64) ARCH=x64 ;;
  *) echo "unsupported runtime: $RID" >&2; exit 1 ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist/$RID"
PUBLISH="$OUT/publish"
APP="$OUT/RawImage.app"
rm -rf "$OUT"; mkdir -p "$OUT"

dotnet publish "$ROOT/RawImage/RawImage.csproj" -c Release -r "$RID" \
  -p:Version="$VERSION" -o "$PUBLISH" "$@"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Native executable plus the native libraries it loads (Skia, HarfBuzz, AvaloniaNative); no debug symbols.
find "$PUBLISH" -maxdepth 1 -type f ! -name '*.dSYM' ! -name '*.pdb' -exec cp {} "$APP/Contents/MacOS/" \;

ICONSET="$OUT/RawImage.iconset"
mkdir -p "$ICONSET"
ICO="$ROOT/RawImage/Assets/Icons/logo.ico"
for s in 16 32 128 256; do
  sips -s format png -z $s $s "$ICO" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -s format png -z $d $d "$ICO" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/RawImage.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>RawImage</string>
  <key>CFBundleDisplayName</key><string>RawImage</string>
  <key>CFBundleIdentifier</key><string>com.timothydodd.rawimage</string>
  <key>CFBundleExecutable</key><string>RawImage</string>
  <key>CFBundleIconFile</key><string>RawImage</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>RawImage checks registry.dodd.rocks on your home network for updates.</string>
</dict>
</plist>
PLIST

# Signing. The Drydock build (-p:DrydockUpdates=true) is signed with Developer ID, with the hardened
# runtime and a secure timestamp, then notarized and stapled by Apple, so it opens on any Mac with no
# Gatekeeper warning; it stops if the identity or the notarytool profile (drydock-notary) is missing.
# Other builds are signed ad hoc (runs on Apple silicon, no certificate needed) unless
# MAC_SIGN_IDENTITY is set.
DRYDOCK=0
for a in "$@"; do
  case "$a" in -p:DrydockUpdates=true|/p:DrydockUpdates=true) DRYDOCK=1 ;; esac
done
IDENTITY="${MAC_SIGN_IDENTITY:-}"
[ "$DRYDOCK" = 1 ] && IDENTITY="${IDENTITY:-Developer ID Application: Timothy Dodd (473TMQ54K3)}"
if [ -n "$IDENTITY" ]; then
  security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\"" ||
    { echo "Signing identity not in the keychain: $IDENTITY" >&2; exit 1; }
  # Inside out: every native library first, then the bundle (which signs the main executable).
  find "$APP/Contents/MacOS" -type f ! -name RawImage | while read -r f; do
    if file -b "$f" | grep -q Mach-O; then
      codesign --force --options runtime --timestamp --sign "$IDENTITY" "$f"
    fi
  done
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/RawImage/RawImage.entitlements" --sign "$IDENTITY" "$APP"
  if [ "$DRYDOCK" = 1 ]; then
    "$HOME/github/drydock/scripts/mac-notarize.sh" "$APP"
  fi
else
  codesign --force --deep --sign - "$APP"
fi

ZIP="$ROOT/dist/RawImage-$VERSION-macos-$ARCH.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "$ZIP"

if [ "$DRYDOCK" = 1 ]; then
  DMG="$ROOT/dist/RawImage-$VERSION-macos-$ARCH.dmg"
  "$HOME/github/drydock/scripts/mac-dmg.sh" "$APP" "$DMG" RawImage
  echo "$DMG"
fi
