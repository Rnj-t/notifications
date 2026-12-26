#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"

VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
CONFIGURATION="${CONFIGURATION:-debug}"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/build/package}"
ARCH="$(uname -m)"

echo "==> Build $CONFIGURATION ($ARCH)"
swift build -c "$CONFIGURATION"
BIN_PATH="$(swift build -c "$CONFIGURATION" --show-bin-path)"
BINARY="$BIN_PATH/CodeIsland"

if [[ ! -x "$BINARY" ]]; then
  echo "Binaire introuvable : $BINARY" >&2
  exit 1
fi

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/app" "$WORK_DIR/pkg-root" "$WORK_DIR/pkg" "$WORK_DIR/dmg" "$DIST_DIR"

APP_BUNDLE="$WORK_DIR/app/CodeIsland.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
ditto "$BINARY" "$APP_BUNDLE/Contents/MacOS/CodeIsland"
cp "packaging/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Signature ad hoc de l’application"
codesign --force --deep --sign - "$APP_BUNDLE"

ditto "$APP_BUNDLE" "$WORK_DIR/pkg-root/CodeIsland.app"
INSTALL_KB="$(du -sk "$APP_BUNDLE" | awk '{print $1}')"

sed \
  -e "s/__VERSION__/$VERSION/g" \
  -e "s/__INSTALL_KB__/$INSTALL_KB/g" \
  -e "s/__ARCH__/$ARCH/g" \
  "packaging/Distribution.xml" > "$WORK_DIR/Distribution.xml"

chmod +x "packaging/scripts/postinstall"

echo "==> Paquet d’installation"
pkgbuild \
  --root "$WORK_DIR/pkg-root" \
  --identifier "com.codeisland.app" \
  --version "$VERSION" \
  --install-location "/Applications" \
  --scripts "packaging/scripts" \
  "$WORK_DIR/pkg/CodeIslandComponent.pkg"

productbuild \
  --distribution "$WORK_DIR/Distribution.xml" \
  --resources "packaging/resources" \
  --package-path "$WORK_DIR/pkg" \
  "$WORK_DIR/dmg/Installer Code Island.pkg"

cp "packaging/resources/Lisez-moi.txt" "$WORK_DIR/dmg/Lisez-moi.txt"

DMG_NAME="CodeIsland-$VERSION"
if [[ "$CONFIGURATION" != "release" ]]; then
  DMG_NAME="$DMG_NAME-$CONFIGURATION"
fi
DMG_PATH="$DIST_DIR/$DMG_NAME.dmg"

echo "==> Image disque"
hdiutil create \
  -volname "Code Island Installer" \
  -srcfolder "$WORK_DIR/dmg" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

(
  cd "$DIST_DIR"
  shasum -a 256 "$DMG_NAME.dmg" > "$DMG_NAME.dmg.sha256"
)

echo "DMG prêt : $DMG_PATH"
