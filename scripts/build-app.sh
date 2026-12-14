#!/usr/bin/env bash
# Builds Murmur.app (and a zip) into ./build.
#
#   ./scripts/build-app.sh                 # ad-hoc signed, for your own Mac
#   UNIVERSAL=1 ./scripts/build-app.sh     # Apple Silicon + Intel
#   SIGN_IDENTITY="Developer ID Application: You (TEAMID)" ./scripts/build-app.sh
#
# Note: with ad-hoc signing, macOS treats every rebuild as a new app, so you may
# need to re-grant Accessibility / Input Monitoring after rebuilding.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
BUNDLE_ID="${BUNDLE_ID:-io.github.murmur-dictation}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

echo "==> Building Murmur ${VERSION} (${BUILD})"
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  # One arch at a time: building both in a single `swift build` trips a SwiftPM
  # bug with WhisperKit's two CLI products ("duplicate key ... ArgmaxCLI").
  BINARIES=()
  for arch in arm64 x86_64; do
    swift build -c release --product Murmur --arch "$arch"
    BINARIES+=("$(swift build -c release --arch "$arch" --show-bin-path)/Murmur")
  done
  BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
  mkdir -p build
  lipo -create -output build/Murmur-universal "${BINARIES[@]}"
  EXECUTABLE="build/Murmur-universal"
else
  swift build -c release --product Murmur
  BIN_DIR="$(swift build -c release --show-bin-path)"
  EXECUTABLE="$BIN_DIR/Murmur"
fi

APP="build/Murmur.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$EXECUTABLE" "$APP/Contents/MacOS/Murmur"
sed -e "s/__VERSION__/${VERSION}/" -e "s/__BUILD__/${BUILD}/" -e "s/__BUNDLE_ID__/${BUNDLE_ID}/" \
  Resources/Info.plist > "$APP/Contents/Info.plist"

# SwiftPM resource bundles, if any dependency ships them.
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$APP/Contents/Resources/" \;

# App icon from Resources/AppIcon.png.
if [[ -f Resources/AppIcon.png ]]; then
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
fi

echo "==> Signing (${SIGN_IDENTITY})"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - --entitlements Resources/Murmur.entitlements "$APP"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" \
    --entitlements Resources/Murmur.entitlements "$APP"
fi

(cd build && rm -f Murmur.zip && ditto -c -k --keepParent Murmur.app Murmur.zip)
echo "==> Done: $APP  (and build/Murmur.zip)"
echo "    Install: drag build/Murmur.app to /Applications, then open it."
