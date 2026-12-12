#!/bin/sh
# Cross-compiles libopentui.so for Android (Termux) using Zig + Android NDK.
#
# Supports:
#   TERMUX_ARCH=arm      -> arm-linux-androideabi (32-bit, API 24+)
#   TERMUX_ARCH=aarch64  -> aarch64-linux-android  (64-bit, API 24+)
#
# Environment variables:
#   ANDROID_NDK_HOME  Path to Android NDK (required)
#   OPENTUI_SRC       Path to anomalyco/opentui checkout (default: work/opentui)
#   ZIG               Path to zig binary (default: zig on PATH)
#   ANDROID_API       Target Android API level (default: 24)
#   OPTIMIZE          Zig optimize mode: ReleaseFast or ReleaseSmall (default: ReleaseFast)
#   TERMUX_ARCH       Target Termux arch: arm | aarch64 (default: arm)
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../versions.env
. "$HERE/versions.env"

ANDROID_API="${ANDROID_API:-24}"
OPTIMIZE="${OPTIMIZE:-ReleaseFast}"
ZIG="${ZIG:-zig}"
WORK_DIR="${WORK_DIR:-$HERE/work}"
OUT_DIR="${OUT_DIR:-$HERE/out}"
OPENTUI_SRC="${OPENTUI_SRC:-$WORK_DIR/opentui}"
TERMUX_ARCH="${TERMUX_ARCH:-arm}"

case "$TERMUX_ARCH" in
  arm)
    ANDROID_ABI="arm-linux-androideabi"
    ZIG_TARGET="arm-linux-androideabi.${ANDROID_API}"
    ASSET_DIR="core-android-arm"
    NEED_ARM32_PATCHES=1
    ;;
  aarch64)
    ANDROID_ABI="aarch64-linux-android"
    ZIG_TARGET="aarch64-linux-android.${ANDROID_API}"
    ASSET_DIR="core-android-arm64"
    NEED_ARM32_PATCHES=0
    ;;
  *)
    echo "Error: unsupported TERMUX_ARCH '$TERMUX_ARCH' (expected: arm or aarch64)" >&2
    exit 1
    ;;
esac

OUT_LIB="${OUT_LIB:-$OUT_DIR/opentui/$ASSET_DIR/libopentui.so}"

if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  # Try common Android NDK locations automatically
  for candidate in \
    "${ANDROID_NDK_ROOT:-}" \
    "$HOME/Android/Sdk/ndk/"* \
    "/usr/local/lib/android/sdk/ndk/"* \
    "/opt/android-ndk"*; do
    if [ -d "$candidate/toolchains/llvm/prebuilt" ]; then
      ANDROID_NDK_HOME="$candidate"
      break
    fi
  done
fi

if [ -z "${ANDROID_NDK_HOME:-}" ] || [ ! -d "$ANDROID_NDK_HOME" ]; then
  echo "Error: ANDROID_NDK_HOME not found. Set ANDROID_NDK_HOME to your Android NDK r26/r27 directory." >&2
  exit 1
fi

SYSROOT=$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/sysroot 2>/dev/null | head -1)
if [ -z "$SYSROOT" ] || [ ! -d "$SYSROOT/usr/lib/$ANDROID_ABI/$ANDROID_API" ]; then
  echo "Error: Android NDK sysroot for $ANDROID_ABI API $ANDROID_API not found under $ANDROID_NDK_HOME" >&2
  exit 1
fi

ZIG_ACTUAL=$("$ZIG" version)
if [ "$ZIG_ACTUAL" != "$ZIG_VERSION" ]; then
  echo "Error: OpenTUI $OPENTUI_VERSION requires Zig $ZIG_VERSION, found $ZIG_ACTUAL (ZIG=$ZIG)" >&2
  exit 1
fi

# Clone pinned OpenTUI if needed
if [ ! -d "$OPENTUI_SRC/.git" ]; then
  mkdir -p "$(dirname "$OPENTUI_SRC")"
  GIT_LFS_SKIP_SMUDGE=1 git clone --depth 1 https://github.com/anomalyco/opentui.git "$OPENTUI_SRC"
  git -C "$OPENTUI_SRC" fetch --depth 1 origin "$OPENTUI_COMMIT" || true
  git -C "$OPENTUI_SRC" checkout "$OPENTUI_COMMIT"
fi

# Reset and apply Android patches idempotently
git -C "$OPENTUI_SRC" checkout -- .
for patch in "$HERE"/patches/opentui/common/*.patch; do
  echo "[build-opentui] applying $(basename "$patch")"
  git -C "$OPENTUI_SRC" apply "$patch"
done
if [ "$NEED_ARM32_PATCHES" = "1" ]; then
  for patch in "$HERE"/patches/opentui/arm32/*.patch; do
    echo "[build-opentui] applying arm32 $(basename "$patch")"
    git -C "$OPENTUI_SRC" apply "$patch"
  done
fi

# Prepare vendored Zig dependencies (yoga, uucode, etc.)
sh "$OPENTUI_SRC/packages/native/scripts/prepare-zig-deps.sh"

# Generate Zig --libc configuration file for Android NDK API level
mkdir -p "$WORK_DIR"
LIBC_FILE="$WORK_DIR/android-${TERMUX_ARCH}-api${ANDROID_API}.libc"
cat > "$LIBC_FILE" <<EOF
include_dir=$SYSROOT/usr/include
sys_include_dir=$SYSROOT/usr/include/$ANDROID_ABI
cc_dir=$SYSROOT/usr/lib/$ANDROID_ABI/$ANDROID_API
crt_dir=$SYSROOT/usr/lib/$ANDROID_ABI/$ANDROID_API
msvc_lib_dir=
kernel32_lib_dir=
darwin_sdk_dir=
EOF

echo "[build-opentui] compiling libopentui.so for $ZIG_TARGET ($OPTIMIZE)..."
(
  cd "$OPENTUI_SRC/packages/native"
  "$ZIG" build \
    -Doptimize="$OPTIMIZE" \
    -Dvideo=false \
    -Dlibrary-target="$ZIG_TARGET" \
    -Dlibc-file="$LIBC_FILE" \
    -Dandroid-sysroot="$SYSROOT"
)

BUILT_LIB="$OPENTUI_SRC/packages/native/lib/$ZIG_TARGET/libopentui.so"
mkdir -p "$(dirname "$OUT_LIB")"
cp "$BUILT_LIB" "$OUT_LIB"

# Verify ELF architecture, Bionic DT_NEEDED, and API level symbols
echo "[build-opentui] auditing ELF: $OUT_LIB"
if command -v readelf >/dev/null 2>&1; then
  readelf -h "$OUT_LIB" | grep -E "Class:|Machine:|Flags:"
  NEEDED=$(readelf -d "$OUT_LIB" | awk '/\(NEEDED\)/ {print $5}')
  echo "[build-opentui] DT_NEEDED: $NEEDED"
  if echo "$NEEDED" | grep -qvE '^\[(libc\.so|libm\.so|libdl\.so)\]$'; then
    echo "Error: unexpected DT_NEEDED library in $OUT_LIB: $NEEDED" >&2
    exit 1
  fi
  OT_COUNT=$(readelf --dyn-syms -W "$OUT_LIB" | grep -c " ot_")
  echo "[build-opentui] exported ot_* symbols: $OT_COUNT"

  # Ensure EVERY undefined dynamic symbol exists in Android API $ANDROID_API libc/libm/libdl
  API_LIB_DIR="$SYSROOT/usr/lib/$ANDROID_ABI/$ANDROID_API"
  readelf --dyn-syms -W "$API_LIB_DIR/libc.so" "$API_LIB_DIR/libm.so" "$API_LIB_DIR/libdl.so" \
    | awk '$7 != "UND" && $8 != "" {sub(/@.*/, "", $8); print $8}' | sort -u > "$WORK_DIR/api${ANDROID_API}_${TERMUX_ARCH}_syms.txt"
  readelf --dyn-syms -W "$OUT_LIB" \
    | awk '$7 == "UND" && $8 != "" {sub(/@.*/, "", $8); print $8}' | sort -u > "$WORK_DIR/lib_und_syms_${TERMUX_ARCH}.txt"
  MISSING_SYMS=$(comm -23 "$WORK_DIR/lib_und_syms_${TERMUX_ARCH}.txt" "$WORK_DIR/api${ANDROID_API}_${TERMUX_ARCH}_syms.txt")
  rm -f "$WORK_DIR/api${ANDROID_API}_${TERMUX_ARCH}_syms.txt" "$WORK_DIR/lib_und_syms_${TERMUX_ARCH}.txt"
  if [ -n "$MISSING_SYMS" ]; then
    echo "Error: libopentui.so references symbols missing from Android API $ANDROID_API Bionic:" >&2
    echo "$MISSING_SYMS" >&2
    exit 1
  fi
  echo "[build-opentui] Android API $ANDROID_API symbol audit ($TERMUX_ARCH): 0 missing symbols"
fi

# Verify C ABI struct layouts on the target Android ABI
if [ "$NEED_ARM32_PATCHES" = "1" ]; then
  ZIG_DIR=$(dirname "$(command -v "$ZIG")")
  PATH="$ZIG_DIR:$PATH" \
    OPENTUI_SRC="$OPENTUI_SRC" \
    ANDROID_SYSROOT="$SYSROOT" \
    ANDROID_API="$ANDROID_API" \
    ZIG="$ZIG" \
    bun "$HERE/scripts/verify-arm32-abi.ts"
else
  echo "[build-opentui] skipping arm32 ABI struct verification for $TERMUX_ARCH (aarch64 uses natural 64-bit layout)"
fi

echo "[build-opentui] OK: $OUT_LIB ($(du -h "$OUT_LIB" | cut -f1))"
