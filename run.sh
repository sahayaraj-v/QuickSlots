#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="QuickSlots"
APP_BUNDLE="$ROOT_DIR/build/$APP_NAME.app"

REBUILD=false
FOREGROUND=false
BUILD_ARGS=()

for arg in "$@"; do
  case "$arg" in
    --rebuild|-b)
      REBUILD=true
      ;;
    --debug|-d)
      REBUILD=true
      BUILD_ARGS+=("--debug")
      ;;
    --release|-r)
      REBUILD=true
      BUILD_ARGS+=("--release")
      ;;
    --foreground|-f)
      FOREGROUND=true
      ;;
    --help|-h)
      cat <<'EOF'
Usage: ./run.sh [options]

Builds QuickSlots if needed and launches build/QuickSlots.app.

Options:
  --rebuild, -b     Force a fresh build before launching
  --debug, -d       Build debug configuration and launch
  --release, -r     Build release configuration and launch
  --foreground, -f  Run the app executable directly in the terminal (for logs)
  --help, -h        Show this help message
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [[ "$REBUILD" == true || ! -d "$APP_BUNDLE" ]]; then
  "$ROOT_DIR/build.sh" "${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}"
fi

# Stop any already-running QuickSlots instance so only one menu bar icon is active.
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  echo "==> Stopping existing $APP_NAME instance..."
  pkill -x "$APP_NAME" || true
  sleep 0.3
fi

if [[ "$FOREGROUND" == true ]]; then
  echo "==> Launching $APP_NAME in foreground (Ctrl+C to quit)..."
  exec "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
else
  echo "==> Launching $APP_BUNDLE..."
  open "$APP_BUNDLE"
fi
