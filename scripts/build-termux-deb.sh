#!/bin/sh
# Packages the bundled PixCode (OpenCode-based) JS + assets + Android libopentui.so + Termux launcher
# into a Termux .deb package.
#
# Environment variables:
#   BUNDLE_DIR    Directory containing opencode.mjs and assets/ (default: out/bundle)
#   OPENTUI_LIB   Path to libopentui.so for the target arch (default: out/opentui/<asset-dir>/libopentui.so)
#   OUT_DEB       Output .deb path (default: out/pixcode_<version>-<rev>_<arch>.deb)
#   TERMUX_ARCH   arm | aarch64 (default: arm)
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../versions.env
. "$HERE/versions.env"

ANDROID_API="${ANDROID_API:-24}"
TERMUX_ARCH="${TERMUX_ARCH:-arm}"
OUT_DIR="${OUT_DIR:-$HERE/out}"
BUNDLE_DIR="${BUNDLE_DIR:-$OUT_DIR/bundle}"

case "$TERMUX_ARCH" in
  arm)
    ASSET_DIR="core-android-arm"
    DPKG_ARCH="arm"
    ;;
  aarch64)
    ASSET_DIR="core-android-arm64"
    DPKG_ARCH="aarch64"
    ;;
  *)
    echo "Error: unsupported TERMUX_ARCH '$TERMUX_ARCH' (expected: arm or aarch64)" >&2
    exit 1
    ;;
esac

OPENTUI_LIB="${OPENTUI_LIB:-$OUT_DIR/opentui/$ASSET_DIR/libopentui.so}"
OUT_DEB="${OUT_DEB:-$OUT_DIR/pixcode_${OPENCODE_VERSION}-${PACKAGE_REVISION}_${DPKG_ARCH}.deb}"

if [ ! -f "$BUNDLE_DIR/opencode.mjs" ]; then
  echo "Error: missing bundle $BUNDLE_DIR/opencode.mjs" >&2
  exit 1
fi
if [ ! -f "$OPENTUI_LIB" ]; then
  echo "Error: missing Android native library $OPENTUI_LIB" >&2
  exit 1
fi

STAGE="$OUT_DIR/deb-root-${TERMUX_ARCH}"
PREFIX_DIR="$STAGE/data/data/com.termux/files/usr"
APP_DIR="$PREFIX_DIR/lib/pixcode"

rm -rf "$STAGE"
mkdir -p "$PREFIX_DIR/bin" "$APP_DIR/assets/@opentui/$ASSET_DIR" "$STAGE/DEBIAN"

cp "$BUNDLE_DIR/opencode.mjs" "$APP_DIR/opencode.mjs"
cp -r "$BUNDLE_DIR/assets/." "$APP_DIR/assets/"
cp "$OPENTUI_LIB" "$APP_DIR/assets/@opentui/$ASSET_DIR/libopentui.so"
chmod 755 "$APP_DIR/assets/@opentui/$ASSET_DIR/libopentui.so"

cp "$HERE/termux/pixcode" "$PREFIX_DIR/bin/pixcode"
chmod 755 "$PREFIX_DIR/bin/pixcode"

# Convenience alias
ln -sf pixcode "$PREFIX_DIR/bin/pxc" || true

INSTALLED_SIZE=$(du -sk "$STAGE/data" | cut -f1)

cat > "$STAGE/DEBIAN/control" <<EOF
Package: pixcode
Version: ${OPENCODE_VERSION}-${PACKAGE_REVISION}
Architecture: ${DPKG_ARCH}
Maintainer: PixCode contributors
Installed-Size: ${INSTALLED_SIZE}
Depends: nodejs | nodejs-lts, ripgrep, ca-certificates
Recommends: git
Section: devel
Priority: optional
Homepage: https://github.com/anomalyco/opencode
Description: PixCode - OpenCode-based AI coding agent for Termux (${DPKG_ARCH})
 PixCode is a rebranded OpenCode (${OPENCODE_VERSION}) build with a Claude-Code-inspired TUI,
 packaged for Termux Android (${DPKG_ARCH}, API ${ANDROID_API}+).
 Includes interactive Terminal UI (OpenTUI ${OPENTUI_VERSION}), syntax highlighting WASM parsers,
 and v2 API server. Tuned for limited-RAM devices.
EOF

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
set -e
NODE="/data/data/com.termux/files/usr/bin/node"
if [ -x "$NODE" ] && ! "$NODE" --experimental-ffi -e "" >/dev/null 2>&1; then
  echo "Note: Your Termux Node.js does not support --experimental-ffi yet."
  echo "Run 'pkg update && pkg upgrade nodejs' (Node.js >= 26.4.0) to use the PixCode TUI."
fi
echo "PixCode installed. Run: pixcode"
exit 0
EOF
chmod 755 "$STAGE/DEBIAN/postinst"

mkdir -p "$(dirname "$OUT_DEB")"
dpkg-deb --root-owner-group -Zxz --build "$STAGE" "$OUT_DEB"
echo "[build-termux-deb] OK: $OUT_DEB ($(du -h "$OUT_DEB" | cut -f1))"
