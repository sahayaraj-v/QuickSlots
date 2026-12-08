#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="release"
INSTALL_TO_APPS=false
UNIVERSAL=false
VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug|-d)
      CONFIG="debug"
      shift
      ;;
    --release|-r)
      CONFIG="release"
      shift
      ;;
    --universal|-u)
      UNIVERSAL=true
      shift
      ;;
    --version)
      VERSION="${2:-}"
      if [[ -z "$VERSION" ]]; then
        echo "Error: --version requires a value (e.g. 1.0.0)" >&2
        exit 1
      fi
      VERSION="${VERSION#v}"
      shift 2
      ;;
    --install)
      INSTALL_TO_APPS=true
      shift
      ;;
    --help|-h)
      cat <<'EOF'
Usage: ./build.sh [options]

Builds QuickSlots using Swift Package Manager (no Xcode required) and packages
a runnable, ad-hoc signed macOS bundle at build/QuickSlots.app.

Options:
  --release, -r        Build release configuration (default)
  --debug, -d          Build debug configuration
  --universal, -u      Build Universal Binary (arm64 + x86_64)
  --version <ver>      Override CFBundleShortVersionString in Info.plist
  --install            Copy build/QuickSlots.app to /Applications after building
  --help, -h           Show this help message
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

APP_NAME="QuickSlots"
BUNDLE_ID="com.quickslots.app"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

mkdir -p "$BUILD_DIR"

if [[ "$UNIVERSAL" == true ]]; then
  echo "==> Building $APP_NAME ($CONFIG, arm64) with Swift..."
  # shellcheck disable=SC2086
  swift build -c "$CONFIG" --arch arm64 ${SWIFT_FLAGS:-}
  # shellcheck disable=SC2086
  ARM_BIN="$(swift build -c "$CONFIG" --arch arm64 ${SWIFT_FLAGS:-} --show-bin-path)/$APP_NAME"

  echo "==> Building $APP_NAME ($CONFIG, x86_64) with Swift..."
  # shellcheck disable=SC2086
  swift build -c "$CONFIG" --arch x86_64 ${SWIFT_FLAGS:-}
  # shellcheck disable=SC2086
  X86_BIN="$(swift build -c "$CONFIG" --arch x86_64 ${SWIFT_FLAGS:-} --show-bin-path)/$APP_NAME"

  BIN_PATH="$BUILD_DIR/${APP_NAME}-universal"
  echo "==> Creating Universal Binary with lipo..."
  lipo -create "$ARM_BIN" "$X86_BIN" -output "$BIN_PATH"
else
  echo "==> Building $APP_NAME ($CONFIG) with Swift..."
  # shellcheck disable=SC2086
  swift build -c "$CONFIG" ${SWIFT_FLAGS:-}
  # shellcheck disable=SC2086
  BIN_PATH="$(swift build -c "$CONFIG" ${SWIFT_FLAGS:-} --show-bin-path)/$APP_NAME"
fi

if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Built executable not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
if [[ "$UNIVERSAL" == true ]]; then
  rm -f "$BIN_PATH"
fi

# Resolve Xcode build-setting placeholders in Info.plist so the .app bundle
# works identically when built via SwiftPM without Xcode.
sed \
  -e "s/\$(DEVELOPMENT_LANGUAGE)/en/g" \
  -e "s/\$(EXECUTABLE_NAME)/$APP_NAME/g" \
  -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" \
  -e "s/\$(PRODUCT_NAME)/$APP_NAME/g" \
  -e "s/\$(PRODUCT_BUNDLE_TYPE)/APPL/g" \
  "$ROOT_DIR/QuickSlots/Resources/Info.plist" > "$CONTENTS_DIR/Info.plist"

if [[ -n "$VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS_DIR/Info.plist"
fi

printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

if [[ -f "$ROOT_DIR/QuickSlots/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/QuickSlots/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

if command -v codesign >/dev/null 2>&1; then
  echo "==> Ad-hoc code signing $APP_BUNDLE..."
  codesign --force --deep --sign - \
    --entitlements "$ROOT_DIR/QuickSlots/Resources/QuickSlots.entitlements" \
    "$APP_BUNDLE"
fi

echo "==> Built: $APP_BUNDLE"

if [[ "$INSTALL_TO_APPS" == true ]]; then
  echo "==> Installing to /Applications/$APP_NAME.app..."
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  echo "==> Installed: /Applications/$APP_NAME.app"
fi
