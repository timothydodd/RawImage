#!/bin/sh
# Builds RawImage.app for macOS and zips it.
#   scripts/package-macos.sh <osx-arm64|osx-x64> <version> [extra dotnet publish args...]
# Output: dist/RawImage-<version>-macos-<arm64|x64>.zip
# The Drydock release build adds -p:DrydockUpdates=true to turn on the in-app updater.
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

# Ad-hoc signature so the bundle runs on Apple silicon.
codesign --force --deep --sign - "$APP"

ZIP="$ROOT/dist/RawImage-$VERSION-macos-$ARCH.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "$ZIP"
