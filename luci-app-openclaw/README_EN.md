<p align="center">
  <img src="./assets/readme/hero-en.svg" width="100%" alt="luci-app-openclaw — OpenWrt LuCI interface for OpenClaw AI Gateway, lightweight remote Gateway by default with optional local Node 24 runtime">
</p>

<div align="center">

[![Release](https://img.shields.io/github/v/release/kenzok8/luci-app-openclaw?style=flat-square&color=ff4d4d)](https://github.com/kenzok8/luci-app-openclaw/releases)
[![Downloads](https://img.shields.io/github/downloads/kenzok8/luci-app-openclaw/total?style=flat-square&color=00bfa5)](https://github.com/kenzok8/luci-app-openclaw/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/kenzok8/luci-app-openclaw/build-ipk.yml?style=flat-square&label=build)](https://github.com/kenzok8/luci-app-openclaw/actions/workflows/build-ipk.yml)
[![Last Commit](https://img.shields.io/github/last-commit/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/commits/main)
[![Stars](https://img.shields.io/github/stars/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/stargazers)
[![Closed Issues](https://img.shields.io/github/issues-closed/kenzok8/luci-app-openclaw?style=flat-square)](https://github.com/kenzok8/luci-app-openclaw/issues?q=is%3Aissue+is%3Aclosed)
[![License](https://img.shields.io/github/license/kenzok8/luci-app-openclaw?style=flat-square&color=blue)](LICENSE)

[简体中文](README.md) | **English**

[Screenshots](#screenshots) · [Deployment Modes](#deployment-modes--features) · [Quick Install](#quick-install) · [Verification](#checksum-verification) · [Configuration](#configuration) · [FAQ](#faq)

</div>

---

## Screenshots

Captured on ImmortalWrt `25.12` (Argon theme). Adapts cleanly to light/dark themes and mobile viewports, with native LuCI English and Simplified Chinese i18n:

<table>
  <tr>
    <td width="50%">
      <img src="./assets/readme/screenshot-overview-en.png" alt="luci-app-openclaw Overview panel showing service status, gateway port, system information, and service controls">
      <p align="center"><sub>Overview (status cards, system info, and service controls)</sub></p>
    </td>
    <td width="50%">
      <img src="./assets/readme/screenshot-settings-en.png" alt="luci-app-openclaw Settings panel showing run mode, remote URL, gateway port, and listen interface">
      <p align="center"><sub>Basic Settings (run mode, remote endpoint, ports, and bind interface)</sub></p>
    </td>
  </tr>
</table>

---

## Deployment Modes & Features

`luci-app-openclaw` brings a clean OpenWrt LuCI dashboard to [OpenClaw AI Gateway](https://openclaw.ai). To protect flash- and RAM-constrained routers, it defaults to **Remote Gateway Mode** and never starts Node.js on the router unless you opt in.

<p align="center">
  <img src="./assets/readme/architecture-en.svg" width="100%" alt="Comparison of Remote Gateway Mode (~200 KB plugin, zero Node.js RAM usage) and Source Local Mode (with disk and RAM pre-checks)">
</p>

- **Two modes for any hardware**: Connect to a remote Gateway on a NAS, PVE LXC/VM, or Linux box with zero overhead, or install Node.js 24 + OpenClaw locally on high-spec x86_64/arm64 soft routers with strict resource guards.
- **Broad OpenWrt compatibility**: Ships both the modern LuCI JS view (OpenWrt `24.10` / `25.12`) and an `18.06` Lua CBI fallback, packaged as both `.ipk` (`opkg`) and `.apk` (`apk`).
- **Native LuCI i18n**: English source strings in LuCI views with compiled `po/zh_Hans/openclaw.po` (`.lmo`) for Simplified Chinese; the Web PTY shell (`index.html` and `web-pty.js`) auto-switches between English and Chinese.
- **Built-in Web Console & Config Terminal**: Open the Gateway Web UI right inside LuCI; local mode adds an embedded `xterm.js` + WebSocket PTY terminal protected by mandatory `pty_token` authentication.
- **OpenWrt-hardened runtime**: Full BusyBox compatibility, npm caches redirected to `/tmp`, dual registry retry (`npmmirror` → `npmjs.org`), and automatic `libstdc++.so.6` fallback from Alpine repositories.

---

## Quick Install

### Option 1: One-line installer (Recommended)

Run on your OpenWrt router — the script automatically detects `apk` (OpenWrt `25.12+`) or `opkg` (OpenWrt `24.10` and earlier), installs the latest release, and clears LuCI caches:

```sh
sh -c "$(wget -qO- https://cdn.jsdelivr.net/gh/kenzok8/luci-app-openclaw@main/scripts/install.sh)"
```

### Option 2: Manual package install

OpenWrt `24.10` and earlier (`opkg`):

```sh
wget -O /tmp/luci-app-openclaw.ipk \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/luci-app-openclaw_2026.12.03_all.ipk
opkg install --force-reinstall /tmp/luci-app-openclaw.ipk
```

OpenWrt `25.12+` (`apk`):

```sh
wget -O /tmp/luci-app-openclaw.apk \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/luci-app-openclaw-2026.12.03.apk
apk add --allow-untrusted /tmp/luci-app-openclaw.apk
```

### Option 3: Build via OpenWrt Feeds

```sh
# Add to feeds.conf.default
src-git openclaw https://github.com/kenzok8/luci-app-openclaw.git

./scripts/feeds update openclaw
./scripts/feeds install luci-app-openclaw
make package/luci-app-openclaw/compile V=s
```

### Supported Platforms

| Dimension | Support |
| --- | --- |
| Firmware | OpenWrt / ImmortalWrt `24.10` (`opkg`), `25.12+` (`apk`), plus legacy `18.06` Lua LuCI |
| Plugin package | `all` / `noarch` (Remote Gateway mode works on any router CPU architecture) |
| Local runtime arch | `x86_64` (primary test target), `aarch64` (Raspberry Pi, R4S, R5S, etc.) |

---

## Checksum Verification

Every GitHub Release includes `SHA256SUMS`. Verify downloaded packages before installing:

```sh
wget -O /tmp/SHA256SUMS \
  https://github.com/kenzok8/luci-app-openclaw/releases/download/v2026.12.03/SHA256SUMS
cd /tmp && sha256sum -c SHA256SUMS --ignore-missing
```

---

## Configuration

### Remote Gateway Mode (Default)

1. Open LuCI → **Services** → **OpenClaw**.
2. Switch to **Settings** and keep **Run Mode** set to **Remote Gateway (Recommended)**.
3. Enter your remote Gateway URL (e.g. `http://192.168.3.10:18789/`) and optional token, then click **Save & Apply**.
4. Open **Web Console** to access your remote OpenClaw instance.

### Source Local Mode (Optional for High-Spec Routers)

Open the gear menu on the Overview tab → **Source Install (Advanced)**. The built-in pre-check enforces:

- Free space on `/opt/openclaw` partition `≥ 2 GB`
- Free space on root filesystem `≥ 300 MB`
- RAM `≥ 768 MB` or swap `≥ 1 GB` (otherwise installation or startup is refused)
- Local service is never auto-enabled after install — enable it manually in **Settings** after confirming resources

> Do not bind-mount `/opt/openclaw` onto `tmpfs`; it consumes RAM and loses all data on reboot.

### Key UCI Options & Environment Variables

| Option | Default | Description |
| --- | --- | --- |
| `openclaw.main.mode` | `remote` | Runtime mode: `remote`, `source`, or `local` (bundled local runtime) |
| `openclaw.main.bind` | `lan` | Config Terminal (PTY, default `:18793`) bind interface: `lan`, `all`, or `loopback` |
| `openclaw.main.pty_token` | Auto-generated | Web PTY auth token; empty token rejects all WebSocket connections |
| `openclaw.main.update_repo` | `kenzok8/luci-app-openclaw` | GitHub repository used for update checks and plugin upgrades |
| `OC_SKIP_VERIFY=1` | Off | Skip Node.js archive sha256 verification during source install (restricted networks only) |

### Node.js musl Binaries

Static musl Node.js builds for Source Local Mode are mirrored at [node-bins Release](https://github.com/kenzok8/luci-app-openclaw/releases/tag/node-bins) and synced weekly via [node-bins.yml](.github/workflows/node-bins.yml):

| Archive | Arch | Notes |
| --- | --- | --- |
| `node-v24.18.0-linux-x64-musl.tar.gz` | `x86_64` | Static musl libc build |
| `node-v24.18.0-linux-arm64-musl.tar.gz` | `aarch64` | Static musl libc build |

---

## FAQ

<details>
<summary><strong>Missing <code>libstdc++.so.6</code> or <code>opkg update</code> format errors during install?</strong></summary>

The plugin includes an automatic fallback that fetches `libstdc++.so.6` from Alpine Linux mirrors when `opkg` is unavailable or incompatible with newer `apk` feeds.

</details>

<details>
<summary><strong>Why does the Gateway stay stopped after Source Install completes?</strong></summary>

By design, local service startup is never triggered automatically. Verify available RAM and storage, then enable the local service under LuCI → **Services** → **OpenClaw** → **Settings**.

</details>

<details>
<summary><strong>How do I use this on a router with limited flash or RAM?</strong></summary>

Keep the default **Remote Gateway Mode** and host OpenClaw on a NAS, Proxmox LXC/VM, or Linux machine. The router only runs the ~200 KB LuCI frontend.

</details>

<details>
<summary><strong><code>ENOSPC</code> errors during <code>npm</code> install?</strong></summary>

`openclaw-env` redirects npm cache and logs to `/tmp`. If you still hit `ENOSPC`, check `df -h` and make sure `/tmp` has `> 300 MB` free and `/opt/openclaw` has `> 2 GB` free.

</details>

<details>
<summary><strong>Cannot type inside the Config Terminal?</strong></summary>

Click inside the terminal area to focus it, then enter a menu number and press Enter. No extra `script` package is required — a compatible `sh` echo fallback is built in.

</details>

---

## Credits & License

- [OpenClaw AI Gateway](https://openclaw.ai) — Upstream AI gateway core and official brand artwork
- [ImmortalWrt](https://immortalwrt.org) / [OpenWrt](https://openwrt.org) — Router firmware and LuCI framework
- [unofficial-builds.nodejs.org](https://unofficial-builds.nodejs.org/) — Node.js musl binary builds

Licensed under [GPL-3.0](LICENSE) © [kenzok8](https://github.com/kenzok8)
