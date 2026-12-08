#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

DEV_DIR="$(xcode-select -p)"
FRAMEWORKS_DIR="$DEV_DIR/Library/Developer/Frameworks"
USR_LIB_DIR="$DEV_DIR/Library/Developer/usr/lib"

EXTRA_ARGS=()
if [[ -d "$FRAMEWORKS_DIR/Testing.framework" ]]; then
  EXTRA_ARGS+=(
    -Xswiftc -F -Xswiftc "$FRAMEWORKS_DIR"
    -Xlinker -F -Xlinker "$FRAMEWORKS_DIR"
    -Xlinker -rpath -Xlinker "$FRAMEWORKS_DIR"
  )
fi
if [[ -d "$USR_LIB_DIR" ]]; then
  EXTRA_ARGS+=(
    -Xlinker -rpath -Xlinker "$USR_LIB_DIR"
  )
fi

echo "==> Running QuickSlots unit tests (Swift Testing)..."
# shellcheck disable=SC2086
swift test \
  --enable-swift-testing \
  --disable-xctest \
  ${SWIFT_FLAGS:-} \
  "${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}" \
  "$@"
