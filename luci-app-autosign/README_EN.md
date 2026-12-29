# luci-app-autosign

[中文](README.md) | **English**

[![Release](https://img.shields.io/github/v/release/shamisen-dev/luci-app-autosign?color=5e72e4)](https://github.com/shamisen-dev/luci-app-autosign/releases)
[![Downloads](https://img.shields.io/github/downloads/shamisen-dev/luci-app-autosign/total?color=15803d)](https://github.com/shamisen-dev/luci-app-autosign/releases)
[![Size](https://img.shields.io/badge/installer-~32KB-blue)](#installation)
[![OpenWrt](https://img.shields.io/badge/OpenWrt-21.02%20~%2025.12%2B-00b5e2)](#installation)
[![License](https://img.shields.io/badge/License-Apache--2.0-orange)](LICENSE)

A lightweight scheduled HTTP & Shell check-in LuCI application for **OpenWrt** and **iStoreOS**. Built purely with POSIX Shell, UCI, and LuCI JS — **no Docker, Python, or Node.js required**. The compressed `.run` installer is only **~32 KB**, with zero-fork POSIX fast paths and 0 KB idle RAM, making it ideal for low-flash and low-RAM routers.

| Comparison | luci-app-autosign | Docker / Qinglong Panel |
| :--- | :--- | :--- |
| **Dependencies** | `curl` only | Docker + Node.js / Python |
| **Disk Footprint** | **~32 KB** (flash-friendly) | Hundreds of MB to GBs |
| **Ease of Setup** | Paste cURL / raw HTTP or use built-in templates | Container setup, repo sync, env vars |
| **Notifications** | 10 channels + fail-only alerts + daily digest | Requires external notify scripts |

## Features

- **Per-Task Scheduling**: Independent daily hour/minute schedules or custom 5-field Cron expressions (validated on both frontend and backend).
- **HTTP, Two-Step & Script Tasks**:
  - Supports `GET / POST / PUT / PATCH / DELETE`, custom headers, cookies, body, multi-keyword (`|` OR) and regex (`grep -E`) verification, and automatic GBK/GB18030 decoding.
  - **Two-Step Pre-Request**: Run an optional `GET` or `POST` pre-request to carry over `Set-Cookie` and extract a dynamic `{{token}}` via regex (e.g. CSRF/formhash/refresh_token).
  - **Auto Cookie Renewal**: Automatically merges updated `Set-Cookie` headers from successful responses back into UCI.
  - **Dynamic Variables**: Supports `{{timestamp}}`, `{{timestamp_ms}}`, `{{date}}`, `{{ymd}}`, `{{rand}}`, and `{{token}}` in URL, headers, cookies, and body.
  - **Proxy Support**: Global HTTP/SOCKS5 proxy with per-task override (`global` / `direct` / `custom`).
  - **Local & Inline Shell Scripts**: Run existing scripts or edit inline Shell scripts directly in LuCI.
- **Quick Import & Backup**:
  - Import from browser DevTools **Copy as cURL** (bash / Windows cmd `^` escapes / PowerShell / `--json`) or raw HTTP requests.
  - Built-in preset templates, one-click task cloning, and JSON import/export (with optional Cookie masking).
- **Reliability & Protection**: Random execution delay (0–3600s), automatic retries (fast 1-shot mode for manual UI testing), and **consecutive-failure auto-pause** circuit breaker.
- **10 Notification Channels + Daily Digest**: PushPlus, ServerChan, Telegram (supports custom reverse proxy & global proxy), Bark (supports self-hosted server), WeCom, DingTalk (with HMAC signing), Feishu, Gotify, Ntfy, and custom JSON template Webhook. Supports fail-only alerts, response snippets, and a scheduled **Daily Summary Digest**.
- **Dashboard & Log Filtering**: Live task health overview, per-task test button, and client-side log filtering (by task, keyword, or errors only) + log download.

## Screenshots

Main dashboard & task list:

![Main Dashboard](docs/main.png)

Import from cURL / raw HTTP:

![Import from cURL](docs/import.png)

Notifications & live log viewer:

![Notifications and Log](docs/log.png)

## Installation

### Method 1: One-Line SSH Install (`.run`)

```sh
wget -O /tmp/luci-app-autosign.run https://github.com/shamisen-dev/luci-app-autosign/releases/download/v1.5.0/luci-app-autosign-1.5.0.run && sh /tmp/luci-app-autosign.run install && rm -f /tmp/luci-app-autosign.run
```

### Method 2: Package Manager (`.ipk` / `.apk`)

Download the `.ipk` (OpenWrt 21.02–24.10) or `.apk` (OpenWrt 25.12+) from [Releases](https://github.com/shamisen-dev/luci-app-autosign/releases):

```sh
# OpenWrt 21.02 ~ 24.10 (opkg)
opkg install luci-app-autosign_1.5.0-1_all.ipk

# OpenWrt 25.12+ (apk)
apk add --allow-untrusted luci-app-autosign-1.5.0-r1.apk
```

### Method 3: iStoreOS Web Upload

1. Download `luci-app-autosign-1.5.0.run` from [Releases](https://github.com/shamisen-dev/luci-app-autosign/releases).
2. Open **iStore** -> **Manual Install**, upload the file, and install.
3. Refresh LuCI and configure under **Services -> AutoSign (定时签到)**.

### Method 4: Build from OpenWrt SDK / Third-Party Feeds

`luci-app-autosign` is included in popular third-party OpenWrt package feeds — if you use them, simply select `LuCI -> Applications -> luci-app-autosign` in `make menuconfig`:
- [`kenzok8/openwrt-packages`](https://github.com/kenzok8/openwrt-packages)
- [`kiddin9/op-packages`](https://github.com/kiddin9/op-packages)

Or clone directly into your OpenWrt source tree:

```sh
git clone https://github.com/shamisen-dev/luci-app-autosign.git package/luci-app-autosign
make menuconfig # LuCI -> Applications -> luci-app-autosign
make package/luci-app-autosign/compile V=s
```

## Uninstall

```sh
# If installed via .run
sh luci-app-autosign-1.5.0.run uninstall

# If installed via opkg / apk
opkg remove luci-app-autosign
apk del luci-app-autosign
```

## Build Packages Locally

Generate `.run`, `.ipk`, and `.apk` under `dist/` (with JS minification, Shell compaction, and `tar.gz` compression):

```sh
python3 build_packages.py
```

## License

[Apache-2.0](LICENSE)
