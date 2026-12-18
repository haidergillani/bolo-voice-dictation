#!/usr/bin/env bash
# Builds Bolo.app (and a zip) into ./build.
#
#   ./scripts/build-app.sh                 # ad-hoc signed, for your own Mac
#   SIGN_IDENTITY="Developer ID Application: You (TEAMID)" ./scripts/build-app.sh
#
# Note: with ad-hoc signing, macOS treats every rebuild as a new app, so you may
# need to re-grant Accessibility / Input Monitoring after rebuilding.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
BUNDLE_ID="${BUNDLE_ID:-io.github.bolo-dictation}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

echo "==> Building Bolo ${VERSION} (${BUILD}) for Apple Silicon"
swift build -c release --product Bolo --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
EXECUTABLE="$BIN_DIR/Bolo"

APP="build/Bolo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$EXECUTABLE" "$APP/Contents/MacOS/Bolo"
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

# macOS 26 and later put old-style icons on a grey tile. Compile the Icon Composer
# version (Resources/AppIcon.icon, a full-bleed square the system shapes itself) into
# Assets.car when this Xcode can; older macOS keeps using AppIcon.icns above.
if [[ -d Resources/AppIcon.icon ]] && xcrun --find actool >/dev/null 2>&1; then
  echo "==> Compiling the macOS 26 app icon"
  if xcrun actool Resources/AppIcon.icon \
      --compile "$APP/Contents/Resources" \
      --platform macosx --target-device mac --minimum-deployment-target 14.0 \
      --app-icon AppIcon --include-all-app-icons \
      --output-partial-info-plist build/icon-partial.plist \
      --output-format human-readable-text --errors --warnings \
    && [[ -f "$APP/Contents/Resources/Assets.car" ]]; then
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
    ls -la "$APP/Contents/Resources"
    xcrun assetutil --info "$APP/Contents/Resources/Assets.car" | grep -E '"(AssetType|Name|RenditionName|Idiom)"' | sort | uniq -c | head -20 || true
  else
    echo "    (this Xcode can't compile .icon files; using AppIcon.icns only)"
    rm -f "$APP/Contents/Resources/Assets.car"
  fi
fi

echo "==> Signing (${SIGN_IDENTITY})"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - --entitlements Resources/Bolo.entitlements "$APP"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" \
    --entitlements Resources/Bolo.entitlements "$APP"
fi

(cd build && rm -f Bolo.zip && ditto -c -k --keepParent Bolo.app Bolo.zip)
echo "==> Done: $APP  (and build/Bolo.zip)"
echo "    Install: drag build/Bolo.app to /Applications, then open it."
