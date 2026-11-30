#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

VERSION="1.1.0"
ARCH_MODE="universal"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="${2:-1.1.0}"
      shift 2
      ;;
    --arch)
      ARCH_MODE="${2:-universal}"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

VERSION="${VERSION#v}"
BUILD_DIR="$SCRIPT_DIR/build"
DIST_DIR="$SCRIPT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/Zquick.app"
APPEX_BUNDLE="$APP_BUNDLE/Contents/PlugIns/ZquickFinderSync.appex"
SDK_PATH="$(xcrun --show-sdk-path)"

echo "==> Building Zquick macOS v$VERSION ($ARCH_MODE)..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR" "$DIST_DIR"

# 1. Generate .icns and 32x32 menu icon
ICON_PATH="$BUILD_DIR/Zquick.icns"
MENU_ICON_PATH="$BUILD_DIR/menu_icon.png"
python3 "$SCRIPT_DIR/scripts/generate_icns.py" "$ICON_PATH" "$MENU_ICON_PATH"

SHARED_SRC="$SCRIPT_DIR/Sources/Shared/Models.swift"
FINDER_SRC="$SCRIPT_DIR/Sources/FinderSync/FinderSync.swift"
APP_SRCS=(
  "$SHARED_SRC"
  "$SCRIPT_DIR/Sources/App/Services/KeychainHelper.swift"
  "$SCRIPT_DIR/Sources/App/Services/ConfigService.swift"
  "$SCRIPT_DIR/Sources/App/Services/HistoryService.swift"
  "$SCRIPT_DIR/Sources/App/Services/PathGuard.swift"
  "$SCRIPT_DIR/Sources/App/Services/FinderSyncManager.swift"
  "$SCRIPT_DIR/Sources/App/Services/ProcessRunner.swift"
  "$SCRIPT_DIR/Sources/App/Services/ActionExecutor.swift"
  "$SCRIPT_DIR/Sources/App/AppState.swift"
  "$SCRIPT_DIR/Sources/App/UI/ActionEditView.swift"
  "$SCRIPT_DIR/Sources/App/UI/MainView.swift"
  "$SCRIPT_DIR/Sources/App/UI/RunTaskView.swift"
  "$SCRIPT_DIR/Sources/App/ZquickApp.swift"
)

compile_app_bin() {
  local target_arch="$1"
  local out_bin="$2"
  swiftc -O -swift-version 5 \
    -parse-as-library \
    -sdk "$SDK_PATH" \
    -target "${target_arch}-apple-macosx13.0" \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Combine \
    -framework Security \
    -framework CoreServices \
    "${APP_SRCS[@]}" \
    -o "$out_bin"
}

compile_ext_bin() {
  local target_arch="$1"
  local out_bin="$2"
  swiftc -O -swift-version 5 \
    -parse-as-library \
    -application-extension \
    -sdk "$SDK_PATH" \
    -target "${target_arch}-apple-macosx13.0" \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -framework Foundation \
    -framework Cocoa \
    -framework FinderSync \
    "$SHARED_SRC" \
    "$FINDER_SRC" \
    -o "$out_bin"
}

APP_BIN="$BUILD_DIR/Zquick"
EXT_BIN="$BUILD_DIR/ZquickFinderSync"

if [[ "$ARCH_MODE" == "universal" ]]; then
  echo "==> Compiling Universal Binary (arm64 + x86_64)..."
  compile_app_bin arm64 "$BUILD_DIR/Zquick_arm64"
  compile_app_bin x86_64 "$BUILD_DIR/Zquick_x86_64"
  lipo -create "$BUILD_DIR/Zquick_arm64" "$BUILD_DIR/Zquick_x86_64" -output "$APP_BIN"

  compile_ext_bin arm64 "$BUILD_DIR/ZquickFinderSync_arm64"
  compile_ext_bin x86_64 "$BUILD_DIR/ZquickFinderSync_x86_64"
  lipo -create "$BUILD_DIR/ZquickFinderSync_arm64" "$BUILD_DIR/ZquickFinderSync_x86_64" -output "$EXT_BIN"
else
  HOST_ARCH="$(uname -m)"
  echo "==> Compiling native ($HOST_ARCH)..."
  compile_app_bin "$HOST_ARCH" "$APP_BIN"
  compile_ext_bin "$HOST_ARCH" "$EXT_BIN"
fi

# 2. Assemble .app and .appex bundles
echo "==> Assembling Zquick.app bundle..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APPEX_BUNDLE/Contents/MacOS" "$APPEX_BUNDLE/Contents/Resources"

cp "$APP_BIN" "$APP_BUNDLE/Contents/MacOS/Zquick"
chmod +x "$APP_BUNDLE/Contents/MacOS/Zquick"
cp "$ICON_PATH" "$APP_BUNDLE/Contents/Resources/Zquick.icns"
cp "$MENU_ICON_PATH" "$APP_BUNDLE/Contents/Resources/menu_icon.png"
sed "s/__VERSION__/$VERSION/g" "$SCRIPT_DIR/Resources/AppInfo.plist" > "$APP_BUNDLE/Contents/Info.plist"

cp "$EXT_BIN" "$APPEX_BUNDLE/Contents/MacOS/ZquickFinderSync"
chmod +x "$APPEX_BUNDLE/Contents/MacOS/ZquickFinderSync"
cp "$MENU_ICON_PATH" "$APPEX_BUNDLE/Contents/Resources/menu_icon.png"
sed "s/__VERSION__/$VERSION/g" "$SCRIPT_DIR/Resources/FinderSyncInfo.plist" > "$APPEX_BUNDLE/Contents/Info.plist"

# 3. Sign inside-out (extension first, then main app)
echo "==> Codesigning bundles (inside-out)..."
codesign --force --sign - --entitlements "$SCRIPT_DIR/Entitlements/ZquickFinderSync.entitlements" "$APPEX_BUNDLE"
codesign --force --sign - --entitlements "$SCRIPT_DIR/Entitlements/Zquick.entitlements" "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

# 4. Package DMG & ZIP
DMG_NAME="Zquick-v${VERSION}-macOS-${ARCH_MODE}.dmg"
ZIP_NAME="Zquick-v${VERSION}-macOS-${ARCH_MODE}.zip"
DMG_PATH="$DIST_DIR/$DMG_NAME"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
STAGE_DIR="$BUILD_DIR/dmg_stage"

rm -rf "$STAGE_DIR" "$DMG_PATH" "$ZIP_PATH"
mkdir -p "$STAGE_DIR"
cp -R "$APP_BUNDLE" "$STAGE_DIR/Zquick.app"
cp "$REPO_ROOT/README.md" "$STAGE_DIR/README.md"
cp "$REPO_ROOT/LICENSE" "$STAGE_DIR/LICENSE"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating DMG: $DMG_PATH"
hdiutil create -volname "Zquick v$VERSION" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH" >/dev/null

echo "==> Creating ZIP: $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "[OK] Built macOS artifacts:"
ls -lh "$DMG_PATH" "$ZIP_PATH"
