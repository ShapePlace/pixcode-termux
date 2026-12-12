#!/bin/sh
# End-to-end build pipeline for PixCode (OpenCode-based, with native OpenTUI) on Termux Android.
#
# Builds for one Termux arch per invocation:
#   TERMUX_ARCH=arm      (32-bit, armeabi-v7a / API 24+)
#   TERMUX_ARCH=aarch64  (64-bit, arm64-v8a  / API 24+)
#
# Usage:
#   ANDROID_NDK_HOME=/path/to/ndk ZIG=/path/to/zig TERMUX_ARCH=arm sh scripts/build-all.sh
#
# Optional overrides:
#   OPENCODE_REPO   Reuse an existing anomalyco/opencode checkout (default: work/opencode)
#   OPENTUI_SRC     Reuse an existing anomalyco/opentui checkout (default: work/opentui)
#   ANDROID_API     Target Android API level (default: 24)
#   OPTIMIZE        Zig optimize mode: ReleaseFast or ReleaseSmall (default: ReleaseFast)
#   SKIP_INSTALL    Set to 1 if bun install was already run in OPENCODE_REPO
#   SKIP_BUNDLE     Set to 1 to reuse an existing bundle (useful when building 2nd arch)
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../versions.env
. "$HERE/versions.env"

export TERMUX_ARCH="${TERMUX_ARCH:-arm}"
export ANDROID_API="${ANDROID_API:-24}"
export WORK_DIR="${WORK_DIR:-$HERE/work}"
export OUT_DIR="${OUT_DIR:-$HERE/out}"
export OPENCODE_REPO="${OPENCODE_REPO:-$WORK_DIR/opencode}"
export OPENTUI_SRC="${OPENTUI_SRC:-$WORK_DIR/opentui}"
export ZIG="${ZIG:-zig}"
export BUNDLE_OUT="${BUNDLE_OUT:-$OUT_DIR/bundle}"

case "$TERMUX_ARCH" in
  arm)
    export ASSET_DIR="core-android-arm"
    ;;
  aarch64)
    export ASSET_DIR="core-android-arm64"
    ;;
  *)
    echo "Error: unsupported TERMUX_ARCH '$TERMUX_ARCH' (expected: arm or aarch64)" >&2
    exit 1
    ;;
esac

export OUT_LIB="${OUT_LIB:-$OUT_DIR/opentui/$ASSET_DIR/libopentui.so}"

echo "=== [1/4] Cross-compiling OpenTUI $OPENTUI_VERSION for $TERMUX_ARCH (API $ANDROID_API) ==="
sh "$HERE/scripts/build-opentui-android.sh"

echo "=== [2/4] Preparing OpenCode $OPENCODE_VERSION workspace ==="
if [ ! -d "$OPENCODE_REPO/.git" ]; then
  mkdir -p "$(dirname "$OPENCODE_REPO")"
  git clone --depth 1 https://github.com/anomalyco/opencode.git "$OPENCODE_REPO"
  git -C "$OPENCODE_REPO" fetch --depth 1 origin "$OPENCODE_COMMIT" || true
  git -C "$OPENCODE_REPO" checkout "$OPENCODE_COMMIT"
fi

if [ "${SKIP_INSTALL:-0}" != "1" ] && [ ! -d "$OPENCODE_REPO/node_modules" ]; then
  bun install --cwd "$OPENCODE_REPO" --os='*' --cpu='*'
fi

echo "=== [3/4] Installing patched @opentui/core & bundling PixCode/OpenCode for Node.js ==="
sh "$HERE/scripts/install-patched-opentui.sh"

# Apply PixCode TUI/branding patches to the opencode source (idempotent)
if [ -d "$HERE/patches/opencode" ]; then
  echo "[pixcode] applying PixCode patches..."
  for patch in "$HERE"/patches/opencode/*.patch; do
    if [ -f "$patch" ]; then
      echo "[pixcode] applying $(basename "$patch")"
      git -C "$OPENCODE_REPO" apply --check "$patch" 2>/dev/null && git -C "$OPENCODE_REPO" apply "$patch" || echo "[pixcode] skip (already applied or not applicable): $(basename "$patch")"
    fi
  done
fi

if [ "${SKIP_BUNDLE:-0}" != "1" ] || [ ! -f "$BUNDLE_OUT/opencode.mjs" ]; then
  OPENCODE_CLI="$OPENCODE_REPO/packages/cli" \
    OPENCODE_VERSION="$OPENCODE_VERSION" \
    BUNDLE_OUT="$BUNDLE_OUT" \
    bun "$HERE/scripts/bundle-opencode.ts"
else
  echo "[build-all] SKIP_BUNDLE=1 and bundle exists, reusing $BUNDLE_OUT"
fi

echo "=== [4/4] Building Termux $TERMUX_ARCH .deb package ==="
BUNDLE_DIR="$BUNDLE_OUT" \
  OPENTUI_LIB="$OUT_LIB" \
  TERMUX_ARCH="$TERMUX_ARCH" \
  sh "$HERE/scripts/build-termux-deb.sh"

echo "=== Build complete ($TERMUX_ARCH) ==="
ls -lh "$OUT_DIR"/pixcode_*_${TERMUX_ARCH}.deb
