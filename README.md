youltltltign="center">
  <img src="pix.png" width="120" alt="PixCode logo">
</p>

<h1 align="center">PixCode</h1>

<p align="center">
  OpenCode-based AI coding agent for Termux Android, with a Claude-Code-inspired TUI.
</p>

<p align="center">
  <b>arm32 + arm64</b> · <b>Termux</b> · <b>OpenTUI</b> · <b>GitHub Actions build</b>
</p>

---
### Broken... for now you can use default OpenCode (PixCode broken and needs update. But if you install it, a simple opencode interface will open)
---

## What is this?

**PixCode** is a rebranded build of [OpenCode](https://github.com/anomalyco/opencode) for Termux on Android, focused on:

- a **Claude-Code-inspired** terminal look/feel (welcome screen, Pix spark branding, accent styling)
- native **Termux `.deb`** packages for both **arm32 (`arm`)** and **arm64 (`aarch64`)**
- a GitHub Actions pipeline that builds and releases both architectures

Under the hood it uses the OpenCode CLI/server/TUI stack and [OpenTUI](https://github.com/anomalyco/opentui) for the terminal UI.

> PixCode is an independent project. It is **not** affiliated with or endorsed by Anthropic, OpenAI, OpenCode, or Anomaly.
> "Claude Code" is used only as a visual/UX inspiration reference.

## Targets

| Termux arch | Android ABI | Status |
|---|---|---|
| `arm` (arm32, armeabi-v7a / armv8l) | `arm-linux-androideabi` (API 24+) | Supported |
| `aarch64` (arm64) | `aarch64-linux-android` (API 24+) | Supported |

## Install (Termux)

After a release is published in your GitHub repo:

```bash
curl -fsSL https://raw.githubusercontent.com/ShapePlace/pixcode-termux/main/install.sh | bash
```

Or set the repo explicitly:

```bash
PIXCODE_REPO=<OWNER>/<REPO> curl -fsSL https://raw.githubusercontent.com/<OWNER>/<REPO>/main/install.sh | bash
```

Manual install:

```bash
REPOO update && pkg upgrade -y
pkg install -y nodejs ripgrep ca-certificates git
apt install ./pixcode_<version>-<rev>_<arch>.deb
```

Run:

```bash
pixcode
```

Headless server mode:

```bash
OPENCODE_SERVER_PASSWORD='your-password' pixcode serve --port 4096
```

## Build (GitHub Actions)

This repo is designed to build in GitHub Actions.

- Workflow: `.github/workflows/build-deb.yml`
- Trigger: push to `main`, tag push (`v*`), or manual `workflow_dispatch`
- Output: `pixcode_*_arm.deb` and `pixcode_*_aarch64.deb` (+ sha256)

### Release

Push a tag:

```bash
git tag v2.4.1-x
git push origin v2.4.1-x
```

The workflow will attach both `.deb` files to the GitHub Release.

## Build locally (Linux x86_64 host)

Prerequisites:

- Linux x86_64
- Android NDK r27+ (API 24 sysroot)
- Zig `0.17.1`
- Bun `1.4+`
- `dpkg-deb`, `readelf`, `git`

Build arm32:

```bash
ANDROID_NDK_HOME=~/Android/Sdk/ndk/27.0.12077973 \
ZIG=/path/to/zig \
TERMUX_ARCH=arm \
sh scripts/build-all.sh
```

Build arm64:

```bash
ANDROID_NDK_HOME=~/Android/Sdk/ndk/27.0.12077973 \
ZIG=/path/to/zig \
TERMUX_ARCH=aarch64 \
sh scripts/build-all.sh
```

## What PixCode changes

PixCode applies small source patches on top of upstream OpenCode (pinned commit in `versions.env`):

- `patches/opencode/0001-pixcode-branding.patch` — PixCode branding, welcome screen, logo/accent styling
- `patches/opentui/common/*` — Android/OpenTUI compatibility patches
- `patches/opentui/arm32/*` — 32-bit ARM OpenTUI fixes (atomics / ABI)

The goal is to keep OpenCode compatibility while giving the TUI a PixCode / Claude-Code-inspired look.

## Project layout

```text
.
├── .github/workflows/build-deb.yml   # GitHub Actions (arm32 + arm64)
├── versions.env                      # Pinned upstream versions
├── install.sh                        # Termux installer
├── pix.png                           # PixCode mark
├── patches/
│   ├── opencode/                     # PixCode branding/UI patches
│   └── opentui/                      # OpenTUI Android patches
│       ├── common/
│       └── arm32/
├── scripts/                          # Build/bundle/package scripts
└── termux/
    └── pixcode                       # Termux launcher
```

## Credits

- [OpenCode](https://github.com/anomalyco/opencode) by Anomaly (MIT)
- [OpenTUI](https://github.com/anomalyco/opentui) by Anomaly (MIT)
- [nawa316/opencode-armv7-termux](https://github.com/nawa316/opencode-armv7-termux) — Android arm32 packaging/build foundation
- [Lh29007/opencode-armv7a](https://github.com/Lh29007/opencode-armv7a) — early armv7 Termux packaging work
- Claude Code (Anthropic) — visual/UX inspiration reference only

## License

Build scripts, patches, and launcher in this repository are released under the [MIT License](LICENSE), unless noted otherwise.
Upstream OpenCode/OpenTUI remain under their respective licenses.
