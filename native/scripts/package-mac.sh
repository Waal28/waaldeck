#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NATIVE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$NATIVE_DIR/.." && pwd)"

APP_NAME="WaalDeck"
VERSION="0.1.0"
ARCH="$(uname -m)"
DIST_DIR="$NATIVE_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-${ARCH}.dmg"
ICON_SRC="$REPO_ROOT/build/icon.icns"
PLIST_SRC="$NATIVE_DIR/Info.plist"

INSTALL_APP=0
SKIP_DMG=0

for arg in "$@"; do
  case "$arg" in
    --install)
      INSTALL_APP=1
      ;;
    --skip-dmg)
      SKIP_DMG=1
      ;;
    -h|--help)
      echo "Usage: $(basename "$0") [--install] [--skip-dmg]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

echo "==> [1/5] Building Swift release binary..."
swift build --package-path "$NATIVE_DIR" -c release --product "$APP_NAME"
BIN_DIR="$(swift build --package-path "$NATIVE_DIR" -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: built binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> [2/5] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
strip -S "$APP_BUNDLE/Contents/MacOS/$APP_NAME" || true
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

cp "$PLIST_SRC" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$ICON_SRC" ]]; then
  cp "$ICON_SRC" "$APP_BUNDLE/Contents/Resources/icon.icns"
fi

echo "==> [3/5] Ad-hoc codesigning bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$SKIP_DMG" -eq 0 ]]; then
  echo "==> [4/5] Creating DMG at $DMG_PATH..."
  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"' EXIT
  cp -R "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
  ln -s /Applications "$STAGE_DIR/Applications"
  rm -f "$DMG_PATH"
  hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null
  hdiutil verify "$DMG_PATH" >/dev/null
else
  echo "==> [4/5] Skipping DMG (--skip-dmg)"
fi

if [[ "$INSTALL_APP" -eq 1 ]]; then
  echo "==> [5/5] Installing $APP_NAME.app to /Applications/$APP_NAME.app..."
  rm -rf "/Applications/$APP_NAME.app"
  ditto "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  codesign --verify --deep --strict "/Applications/$APP_NAME.app"
else
  echo "==> [5/5] Skipping /Applications install (pass --install to install)"
fi

echo ""
echo "Packaging complete:"
du -sh "$APP_BUNDLE"
if [[ "$SKIP_DMG" -eq 0 && -f "$DMG_PATH" ]]; then
  du -sh "$DMG_PATH"
fi
