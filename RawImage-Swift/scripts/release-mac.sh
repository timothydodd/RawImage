#!/usr/bin/env bash
# Build the Swift RawImage.app (universal: arm64 + x86_64, with the Drydock updater) on this Mac and
# publish it to Drydock as a release of the project "rawimage" (https://registry.dodd.rocks/p/rawimage).
# Mac builds are made here, never in CI.
#
#   RawImage-Swift/scripts/release-mac.sh [version]     default: the v* tag on HEAD (tag first)
#   DRY_RUN=1 RawImage-Swift/scripts/release-mac.sh ...  build and show the notes; publish nothing
#
# Signs with Developer ID (hardened runtime, secure timestamp), then notarizes and staples
# (~/github/drydock/scripts/mac-notarize.sh, notarytool profile drydock-notary), also on a dry run.
# Ships a .zip (for the updater and the install script) and a .dmg installer (mac-dmg.sh) per arch.
# The app is universal, so the arm64 and x64 files hold the same app.
#
# Notes: the GitHub release's body, else the annotated tag's message, else the commits since the
# previous tag. Token: $DRYDOCK_TOKEN, else the registry.dodd.rocks login in the macOS keychain.
set -euo pipefail
cd "$(dirname "$0")/.."

TAG=${1:-$(git describe --tags --exact-match --match 'v*' HEAD 2>/dev/null || true)}
[ -n "$TAG" ] || { echo "No v* tag on HEAD: tag first or pass a version." >&2; exit 1; }
TAG=v${TAG#v}
VERSION=${TAG#v}
export CI=true   # no Finder windows from packaging steps

FLAGS=(-c release --arch arm64 --arch x86_64 -Xswiftc -DDRYDOCK_UPDATES)
swift build "${FLAGS[@]}" --product RawImage
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)"

rm -rf dist && mkdir -p dist
APP=dist/RawImage.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/RawImage" "$APP/Contents/MacOS/"
cp Support/Info.plist "$APP/Contents/"
cp Support/AppIcon.icns "$APP/Contents/Resources/"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"

SIGN_IDENTITY=${MAC_SIGN_IDENTITY:-Developer ID Application: Timothy Dodd (473TMQ54K3)}
security find-identity -v -p codesigning | grep -qF "\"$SIGN_IDENTITY\"" ||
  { echo "Signing identity not in the keychain: $SIGN_IDENTITY" >&2; exit 1; }
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
"$HOME/github/drydock/scripts/mac-notarize.sh" "$APP"
for arch in arm64 x64; do
  ditto -c -k --keepParent "$APP" "dist/RawImage-$VERSION-macos-$arch.zip"
  "$HOME/github/drydock/scripts/mac-dmg.sh" "$APP" "dist/RawImage-$VERSION-macos-$arch.dmg" RawImage
done

notes=$(mktemp); trap 'rm -f "$notes"' EXIT
gh release view "$TAG" --json body -q .body > "$notes" 2>/dev/null || true
if [ -z "$(tr -d '[:space:]' < "$notes")" ] && [ "$(git cat-file -t "$TAG" 2>/dev/null)" = tag ]; then
  git tag -l --format='%(contents)' "$TAG" > "$notes"
fi
if [ -z "$(tr -d '[:space:]' < "$notes")" ]; then
  prev=$(git describe --tags --abbrev=0 --match 'v*' "$TAG^" 2>/dev/null || true)
  git log --pretty='- %s' "${prev:+$prev..}$(git rev-parse -q --verify "$TAG" >/dev/null && echo "$TAG" || echo HEAD)" > "$notes"
fi

if [ -n "${DRY_RUN:-}" ]; then
  echo "--- notes ---"; cat "$notes"; echo "--- would publish to Drydock as $VERSION ---"; ls -l dist
  exit 0
fi

export DRYDOCK_URL=${DRYDOCK_URL:-https://registry.dodd.rocks}
if [ -z "${DRYDOCK_TOKEN:-}" ]; then
  DRYDOCK_TOKEN=$(echo registry.dodd.rocks | docker-credential-osxkeychain get | python3 -c 'import json,sys; print(json.load(sys.stdin)["Secret"])')
  export DRYDOCK_TOKEN
fi
"$HOME/github/drydock/scripts/publish.sh" rawimage "$VERSION" --notes-file "$notes" dist/*.zip dist/*.dmg
